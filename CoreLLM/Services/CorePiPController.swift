import Foundation
import UIKit
import AVKit
import AVFoundation
import CoreGraphics
import CoreText
import CoreMedia
import CoreVideo

/// 画中画（PiP）后台运行控制器。
/// 使用 AVSampleBufferDisplayLayer 实时绘制状态帧：模型运行时显示“正在推理/调用工具”，
/// 本机配对时直接把当前 6 位配对码画进悬浮窗（每 0.5 秒刷新），既保留后台运行，
/// 又让用户在系统设置里也能看到配对码。
@MainActor
final class CorePiPController: NSObject, AVPictureInPictureControllerDelegate, AVPictureInPictureSampleBufferPlaybackDelegate {
    static let shared = CorePiPController()
    private lazy var brandImage = UIImage(named: "PiPBrandIcon")?.cgImage

    enum Mode {
        case model
        case pairing
    }

    static var isSupported: Bool {
        AVPictureInPictureController.isPictureInPictureSupported()
    }

    private(set) var isActive = false
    private(set) var isPiPShowing = false
    private var mode: Mode = .model
    private var controller: AVPictureInPictureController?
    private var displayLayer: AVSampleBufferDisplayLayer?
    private var hostView: UIView?
    private var formatDescription: CMVideoFormatDescription?
    private var timebase: CMTimebase?
    private var timer: Timer?
    private var detailText = ""
    private var pairCode = ""
    private var pairState = "announcing"
    private var pairDetail = ""
    private var startedAt = Date()
    private var wantsPiP = false
    private var startAttempts = 0
    private var lastStartAttempt = Date.distantPast
    private var fallbackTask: UIBackgroundTaskIdentifier = .invalid
    private var retrySetupWorkItem: DispatchWorkItem?
    private var frameCounter: Int64 = 0

    private override init() {
        super.init()
    }

    // MARK: - Public

    func startOrUpdate(detail: String) {
        start(mode: .model, detail: detail)
    }

    /// 本机配对期间使用配对画面；配对码生成后调用 updatePairingCode 实时刷新。
    func startForPairing(detail: String) {
        pairCode = ""
        pairState = "announcing"
        pairDetail = ""
        start(mode: .pairing, detail: detail)
    }

    func updatePairingCode(_ code: String, state: String, detail: String = "") {
        guard isActive, mode == .pairing else { return }
        if pairCode == code && pairState == state && pairDetail == detail { return }
        pairCode = code
        pairState = state
        pairDetail = detail
        enqueueFrame()
    }

    private func start(mode newMode: Mode, detail: String) {
        detailText = detail
        if isActive {
            if mode != newMode {
                stop()
            } else {
                syncBackgroundFallback()
                enqueueFrame()
                return
            }
        }
        mode = newMode
        isActive = true
        wantsPiP = true
        startAttempts = 0
        lastStartAttempt = .distantPast
        isPiPShowing = false
        startedAt = Date()
        frameCounter = 0
        EngineLog.shared.add("PIP 启动请求 · \(detail)")
        configureAudioSession()
        ensureSetup()
        startTimer()
        enqueueFrame()
        attemptStartPiP()
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        wantsPiP = false
        isPiPShowing = false
        timer?.invalidate()
        timer = nil
        retrySetupWorkItem?.cancel()
        retrySetupWorkItem = nil
        endBackgroundFallback()
        if let controller {
            controller.delegate = nil
            if controller.isPictureInPictureActive {
                controller.stopPictureInPicture()
            }
        }
        teardown()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        EngineLog.shared.add("PIP 已停止")
    }

    /// App 进入后台时由 AppState 调用：若任务仍在运行，确保 PiP 活跃并申请后台任务兜底。
    func ensureBackgroundRunning() {
        guard isActive else { return }
        wantsPiP = true
        startAttempts = 0
        configureAudioSession()
        ensureSetup()
        startTimer()
        enqueueFrame()
        attemptStartPiP()
        beginBackgroundFallback()
    }

    func endBackgroundFallback() {
        guard fallbackTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(fallbackTask)
        fallbackTask = .invalid
    }

    // MARK: - Setup

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [])
        try? session.setActive(true)
    }

    private static func keyWindow() -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
            ?? scenes.flatMap { $0.windows }.first
    }

    private func ensureSetup() {
        if controller != nil, hostView?.window != nil { return }
        guard Self.isSupported else {
            EngineLog.shared.add("PIP 当前设备/系统不支持画中画")
            wantsPiP = false
            return
        }
        guard let window = Self.keyWindow() else {
            retrySetupWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isActive else { return }
                self.ensureSetup()
                self.attemptStartPiP()
            }
            retrySetupWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: item)
            return
        }
        teardownViewsOnly()

        let layer = AVSampleBufferDisplayLayer()
        layer.frame = CGRect(x: 0, y: 0, width: 160, height: 90)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        // 为渲染器提供真实的 CMTimebase（宿主时钟 + rate=1）并让每帧 PTS 取自该
        // timebase，配合 DisplayImmediately；部分 iOS 版本在 controlTimebase 为 nil
        // 时不向 PiP 悬浮窗输出内容，表现为黑屏。
        var tb: CMTimebase?
        if CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
                                           sourceClock: CMClockGetHostTimeClock(),
                                           timebaseOut: &tb) == noErr, let tb {
            CMTimebaseSetTime(tb, time: .zero)
            CMTimebaseSetRate(tb, rate: 1.0)
            layer.controlTimebase = tb
            timebase = tb
        } else {
            layer.controlTimebase = nil
            timebase = nil
        }

        // 内联视频源放在窗口最底层、被 App 不透明背景完全遮住，不影响界面也不拦截触摸；
        // 不能降低 alpha（alpha 过低会让 PiP 镜像内容变黑）。
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
        host.backgroundColor = .clear
        host.alpha = 1.0
        host.isUserInteractionEnabled = false
        host.isAccessibilityElement = false
        host.layer.addSublayer(layer)
        window.insertSubview(host, at: 0)

        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer,
                                                                playbackDelegate: self)
        let pip = AVPictureInPictureController(contentSource: source)
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = true
        pip.requiresLinearPlayback = true

        displayLayer = layer
        hostView = host
        controller = pip
        formatDescription = nil
        enqueueFrame()
    }

    private func teardownViewsOnly() {
        displayLayer?.flushAndRemoveImage()
        displayLayer?.removeFromSuperlayer()
        hostView?.removeFromSuperview()
        displayLayer = nil
        hostView = nil
        controller = nil
        formatDescription = nil
        timebase = nil
    }

    private func teardown() {
        teardownViewsOnly()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.5, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func attemptStartPiP() {
        guard wantsPiP, isActive, let controller else { return }
        if controller.isPictureInPictureActive { return }
        if controller.isPictureInPicturePossible {
            guard Date().timeIntervalSince(lastStartAttempt) >= 0.5 else { return }
            lastStartAttempt = Date()
            startAttempts += 1
            controller.startPictureInPicture()
        }
    }

    @objc private func tick() {
        guard isActive else { return }
        if hostView?.window == nil {
            ensureSetup()
        }
        if wantsPiP {
            attemptStartPiP()
        }
        enqueueFrame()
    }

    // MARK: - Frame rendering

    private func cgColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a])!
    }

    private func makeFrame(time: Double) -> CVPixelBuffer? {
        let width = 640
        let height = 360
        var pixelBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                  attrs as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let ctx = CGContext(data: base, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: rowBytes, space: cs, bitmapInfo: info.rawValue) else { return nil }
        // 以左上角为原点的绘制坐标
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        let pulse = CGFloat(0.5 + 0.5 * sin(time * 2 * .pi))

        // 背景渐变
        let bgColors: CFArray = [cgColor(0.024, 0.043, 0.055), cgColor(0.043, 0.094, 0.11)] as CFArray
        if let gradient = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: CGFloat(height)), options: [])
        }
        let glowColors: CFArray = [cgColor(0.24, 0.86, 0.78, 0.20 + 0.08 * pulse), cgColor(0.24, 0.86, 0.78, 0)] as CFArray
        if let glow = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0, 1]) {
            ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 110, y: 95), startRadius: 0,
                                   endCenter: CGPoint(x: 110, y: 95), endRadius: 240, options: [])
        }
        ctx.setFillColor(cgColor(1, 1, 1, 0.06))
        ctx.fill(CGRect(x: 44, y: 30, width: 552, height: 1))

        // Logo
        let logoRect = CGRect(x: 44, y: 66, width: 84, height: 84)
        let logoPath = CGPath(roundedRect: logoRect, cornerWidth: 22, cornerHeight: 22, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24, color: cgColor(0.24, 0.90, 0.80, 0.35 + 0.35 * pulse))
        ctx.addPath(logoPath)
        ctx.clip()
        let logoColors: CFArray = [cgColor(0.24, 0.92, 0.83), cgColor(0.20, 0.62, 0.98)] as CFArray
        if let logoGradient = CGGradient(colorsSpace: cs, colors: logoColors, locations: [0, 1]) {
            ctx.drawLinearGradient(logoGradient, start: CGPoint(x: 44, y: 66), end: CGPoint(x: 128, y: 150), options: [])
        }
        if let brandImage {
            ctx.saveGState()
            // Draw the CGImage right-side-up inside the top-left frame coordinates.
            ctx.translateBy(x: logoRect.minX, y: logoRect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(brandImage, in: CGRect(origin: .zero, size: logoRect.size))
            ctx.restoreGState()
        }
        ctx.restoreGState()

        func drawText(_ text: String, fontName: String, size: CGFloat, color: CGColor, x: CGFloat, top: CGFloat, centered: Bool = false, compress: Bool = false) {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            let font = CTFontCreateWithName(fontName as CFString, size, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            var drawX = centered ? x - bounds.width / 2 : x
            if compress, bounds.width > 0 {
                // 控制单行宽度（用于提示文字），通过平移保持居中
                if bounds.width > 500 {
                    let scale = 500 / bounds.width
                    ctx.translateBy(x: drawX, y: CGFloat(height) - top)
                    ctx.scaleBy(x: scale, y: scale)
                    ctx.textMatrix = .identity
                    ctx.textPosition = CGPoint(x: 0, y: 0)
                    CTLineDraw(line, ctx)
                    ctx.restoreGState()
                    return
                }
                drawX = centered ? x - bounds.width / 2 : x
            }
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: drawX, y: CGFloat(height) - top)
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }

        if mode == .pairing {
            drawText(L10n.t("CoreLLM 配对"), fontName: "PingFangSC-Semibold", size: 40, color: cgColor(0.92, 0.96, 0.97),
                     x: 152, top: 102)
            drawText(L10n.t("本机配对中 · 后台保持运行"), fontName: "PingFangSC-Medium", size: 22,
                     color: cgColor(0.62, 0.74, 0.77), x: 154, top: 142)
            drawText("PAIRING MODE", fontName: "HelveticaNeue-Medium", size: 13,
                     color: cgColor(0.36, 0.92, 0.83, 0.75), x: 548, top: 58, centered: true)

            ctx.setFillColor(cgColor(1, 1, 1, 0.07))
            ctx.fill(CGRect(x: 44, y: 180, width: 552, height: 1))

            let cardRect = CGRect(x: 44, y: 198, width: 552, height: 128)
            let cardPath = CGPath(roundedRect: cardRect, cornerWidth: 20, cornerHeight: 20, transform: nil)
            ctx.addPath(cardPath)
            ctx.setFillColor(cgColor(1, 1, 1, 0.055))
            ctx.fillPath()
            ctx.addPath(cardPath)
            ctx.setStrokeColor(cgColor(1, 1, 1, 0.10))
            ctx.setLineWidth(1.5)
            ctx.strokePath()

            if !pairCode.isEmpty {
                drawText(L10n.t("配对码 · 请在设备上输入"), fontName: "PingFangSC-Medium", size: 18,
                         color: cgColor(0.36, 0.92, 0.83), x: 320, top: 232, centered: true)
                let spaced = pairCode.map(String.init).joined(separator: " ")
                drawText(spaced, fontName: "Menlo-Bold", size: 58, color: cgColor(0.94, 0.98, 0.98),
                         x: 320, top: 304, centered: true)
                drawText(L10n.t("设置 → 隐私与安全性 → 开发者模式"), fontName: "PingFangSC-Regular", size: 15,
                         color: cgColor(0.62, 0.72, 0.76), x: 320, top: 344, centered: true)
            } else {
                let dotCenter = CGPoint(x: 82, y: 262)
                let dotColor = pairState == "wrong" ? cgColor(0.98, 0.72, 0.32) : cgColor(0.36, 0.94, 0.85)
                ctx.setFillColor(cgColor(0.36, 0.92, 0.83, pairState == "wrong" ? 0.12 : (0.18 + 0.25 * (1 - pulse))))
                let radius = 16 + 8 * pulse
                ctx.fillEllipse(in: CGRect(x: dotCenter.x - radius, y: dotCenter.y - radius, width: radius * 2, height: radius * 2))
                ctx.setFillColor(dotColor)
                ctx.fillEllipse(in: CGRect(x: dotCenter.x - 7, y: dotCenter.y - 7, width: 14, height: 14))

                let title: String
                let subtitle: String
                switch pairState {
                case "connected":
                    title = L10n.t("设备已连接，正在交换配对数据…")
                    subtitle = L10n.t("配对码生成后会立即显示在这里")
                case "wrong":
                    title = L10n.t("配对码错误，请在设备上重新点按")
                    subtitle = L10n.t("下一次连接会生成新的 6 位配对码")
                case "starting":
                    title = L10n.t("正在准备本机配对…")
                    subtitle = L10n.t("请打开 设置 → 隐私与安全性 → 开发者模式")
                default:
                    title = L10n.t("等待设备连接…")
                    subtitle = L10n.t("请打开 设置 → 隐私与安全性 → 开发者模式")
                }
                drawText(title, fontName: "PingFangSC-Semibold", size: 23,
                         color: cgColor(0.92, 0.96, 0.97), x: 112, top: 258, compress: true)
                drawText(subtitle, fontName: "PingFangSC-Regular", size: 17,
                         color: cgColor(0.58, 0.68, 0.72), x: 112, top: 292, compress: true)
                let dots = String(repeating: "·", count: max(1, Int(time * 2) % 4))
                drawText(L10n.t("正在广播「与 CoreLLM 配对」") + " \(dots)", fontName: "PingFangSC-Regular", size: 15,
                         color: cgColor(0.36, 0.86, 0.80, 0.85), x: 112, top: 316, compress: true)
            }

            // 底部进度线
            let track = CGRect(x: 44, y: 344, width: 552, height: 3)
            ctx.setFillColor(cgColor(1, 1, 1, 0.07))
            ctx.fill(track)
            let barWidth: CGFloat = max(56, 552 * (0.18 + 0.12 * pulse))
            let progress: CGFloat = CGFloat((Int(time * 24) % 72)) / 72
            let xOffset: CGFloat = 44 + (552 - barWidth) * progress
            let bar = CGRect(x: xOffset, y: 344, width: barWidth, height: 3)
            ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            ctx.setFillColor(cgColor(0.36, 0.94, 0.85, 0.9))
            ctx.fillPath()
        } else {
            drawText("CoreLLM", fontName: "HelveticaNeue-Bold", size: 46, color: cgColor(0.92, 0.96, 0.97),
                     x: 152, top: 106)
            drawText(L10n.t("模型运行中 · 后台执行"), fontName: "PingFangSC-Medium", size: 24,
                     color: cgColor(0.62, 0.74, 0.77), x: 154, top: 148)
            drawText("PICTURE IN PICTURE", fontName: "HelveticaNeue-Medium", size: 13,
                     color: cgColor(0.36, 0.92, 0.83, 0.75), x: 548, top: 58, centered: true)

            ctx.setFillColor(cgColor(1, 1, 1, 0.07))
            ctx.fill(CGRect(x: 44, y: 196, width: 552, height: 1))

            let card = CGRect(x: 44, y: 224, width: 552, height: 88)
            let cardPath = CGPath(roundedRect: card, cornerWidth: 20, cornerHeight: 20, transform: nil)
            ctx.addPath(cardPath)
            ctx.setFillColor(cgColor(1, 1, 1, 0.05))
            ctx.fillPath()
            ctx.addPath(cardPath)
            ctx.setStrokeColor(cgColor(1, 1, 1, 0.09))
            ctx.setLineWidth(1.5)
            ctx.strokePath()

            let dotCenter = CGPoint(x: 82, y: 268)
            ctx.setFillColor(cgColor(0.24, 0.92, 0.83, 0.18 + 0.25 * (1 - pulse)))
            let radius = 16 + 8 * pulse
            ctx.fillEllipse(in: CGRect(x: dotCenter.x - radius, y: dotCenter.y - radius, width: radius * 2, height: radius * 2))
            ctx.setFillColor(cgColor(0.36, 0.94, 0.85))
            ctx.fillEllipse(in: CGRect(x: dotCenter.x - 7, y: dotCenter.y - 7, width: 14, height: 14))

            drawText(L10n.t("正在推理 / 调用工具"), fontName: "PingFangSC-Semibold", size: 25,
                     color: cgColor(0.92, 0.96, 0.97), x: 112, top: 271, compress: true)
            let dots = String(repeating: "·", count: max(1, Int(time * 2) % 4))
            let sub = detailText.isEmpty ? L10n.t("任务结束时悬浮窗会自动关闭") + " \(dots)" : "\(L10n.t(detailText)) \(dots)"
            drawText(sub, fontName: "PingFangSC-Regular", size: 17,
                     color: cgColor(0.55, 0.65, 0.68), x: 112, top: 296, compress: true)

            let track = CGRect(x: 44, y: 330, width: 552, height: 4)
            ctx.setFillColor(cgColor(1, 1, 1, 0.07))
            ctx.fill(track)
            let barWidth: CGFloat = max(40, 552 * (0.18 + 0.12 * pulse))
            let progress: CGFloat = CGFloat((Int(time * 24) % 72)) / 72
            let xOffset: CGFloat = 44 + (552 - barWidth) * progress
            let bar = CGRect(x: xOffset, y: 330, width: barWidth, height: 4)
            ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 2, cornerHeight: 2, transform: nil))
            ctx.setFillColor(cgColor(0.36, 0.94, 0.85, 0.9))
            ctx.fillPath()
        }
        return buffer
    }

    private func enqueueFrame() {
        guard let layer = displayLayer else { return }
        let elapsed = Date().timeIntervalSince(startedAt)
        guard let buffer = makeFrame(time: elapsed) else { return }
        if formatDescription == nil {
            var desc: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                         imageBuffer: buffer,
                                                         formatDescriptionOut: &desc)
            formatDescription = desc
        }
        guard let format = formatDescription else { return }
        let pts = timebase.map { CMTimebaseGetTime($0) } ?? CMClockGetTime(CMClockGetHostTimeClock())
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                        presentationTimeStamp: pts,
                                        decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                              imageBuffer: buffer,
                                                              formatDescription: format,
                                                              sampleTiming: &timing,
                                                              sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sample = sampleBuffer else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        if #available(iOS 17.0, *) {
            let renderer = layer.sampleBufferRenderer
            if renderer.status == .failed {
                EngineLog.shared.add("PIP 渲染器失败，重置：\(renderer.error?.localizedDescription ?? "unknown")")
                renderer.flush()
            }
            renderer.enqueue(sample)
            if frameCounter == 0 {
                EngineLog.shared.add("PIP 首帧已入队 \(CVPixelBufferGetWidth(buffer))x\(CVPixelBufferGetHeight(buffer)) · renderer=\(renderer.status.rawValue) · ready=\(renderer.isReadyForMoreMediaData) · timebase=\(timebase != nil)")
            }
        } else {
            if layer.status == .failed { layer.flush() }
            layer.enqueue(sample)
        }
        frameCounter += 1
    }

    // MARK: - Background fallback

    private func syncBackgroundFallback() {
        if UIApplication.shared.applicationState == .background {
            beginBackgroundFallback()
        }
    }

    private func beginBackgroundFallback() {
        guard fallbackTask == .invalid, isActive else { return }
        fallbackTask = UIApplication.shared.beginBackgroundTask(withName: "CoreLLM.BackgroundRun") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundFallback()
            }
        }
    }

    // MARK: - AVPictureInPictureControllerDelegate

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPShowing = true
            self.endBackgroundFallback()
            self.enqueueFrame()
            EngineLog.shared.add("PIP 悬浮窗已启动 · \(self.mode == .pairing ? "配对模式" : "运行模式")")
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPShowing = false
            EngineLog.shared.add("PIP 悬浮窗已关闭")
            if self.isActive {
                self.wantsPiP = false
            }
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.startAttempts += 1
            EngineLog.shared.add("PIP 启动失败 #\(self.startAttempts): \(error.localizedDescription)")
            if self.startAttempts >= 6 {
                self.wantsPiP = false
                EngineLog.shared.add("PIP 多次启动失败，停止重试")
            }
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }

    // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in
            if playing { self.enqueueFrame() }
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                skipByInterval skipInterval: CMTime,
                                                completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                                didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
    }
}
