import Foundation
import UIKit
import CoreLocation
import Contacts
import EventKit
import Photos
import CoreMotion
import AVFoundation
import AVKit
import WebKit
import LocalAuthentication
import CoreBluetooth
import Speech
import MediaPlayer
import UserNotifications

enum SystemToolError: LocalizedError {
    case unavailable(String)
    case denied(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): return message
        case .denied(let message): return message
        case .failed(let message): return message
        }
    }
}

@MainActor
final class SystemTools {
    static let shared = SystemTools()

    private var player: AVPlayer?
    private var playerController: AVPlayerViewController?
    private var activeProbes: [AnyObject] = []
    private var activeWebViews: [WKWebView] = []

    private init() {}

    // MARK: - Presentation

    func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let window = scene?.windows.first(where: { $0.isKeyWindow }) ?? scene?.windows.first else {
            return nil
        }
        var top = window.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    // MARK: - Location

    func location() async throws -> String {
        let probe = LocationProbe()
        activeProbes.append(probe)
        defer { activeProbes.removeAll { $0 === probe } }
        let location = try await probe.request()
        var lines = [
            "纬度 \(String(format: "%.6f", location.coordinate.latitude))",
            "经度 \(String(format: "%.6f", location.coordinate.longitude))",
            "精度 ±\(String(format: "%.0f", location.horizontalAccuracy)) m",
            "海拔 \(String(format: "%.1f", location.altitude)) m",
            "速度 \(String(format: "%.1f", max(0, location.speed))) m/s",
            "时间 \(location.timestamp.formatted(date: .numeric, time: .standard))"
        ]
        if let placemark = try? await reverseGeocode(location) {
            let parts = [placemark.name, placemark.locality, placemark.administrativeArea, placemark.country]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            if !parts.isEmpty { lines.append("地址 " + parts.joined(separator: " · ")) }
        }
        return lines.joined(separator: "\n")
    }

    private func reverseGeocode(_ location: CLLocation) async throws -> CLPlacemark {
        try await withCheckedThrowingContinuation { continuation in
            CLGeocoder().reverseGeocodeLocation(location) { placemarks, error in
                if let placemark = placemarks?.first {
                    continuation.resume(returning: placemark)
                } else {
                    continuation.resume(throwing: error ?? SystemToolError.failed("反地理编码失败"))
                }
            }
        }
    }

    // MARK: - WebKit

    func web(url: URL,
             action: String,
             script: String?,
             destination: URL) async throws -> String {
        if action == "open" {
            try presentWeb(url)
            return "已用内置 WebKit 打开 \(url.absoluteString)"
        }

        let probe = WebProbe(url: url, action: action, script: script)
        activeProbes.append(probe)
        defer {
            activeProbes.removeAll { $0 === probe }
            if let view = probe.webView {
                view.removeFromSuperview()
            }
        }
        let result = try await probe.run()
        if let data = result.data {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: destination)
            return "\(result.text)\n截图已保存 \(destination.path)"
        }
        return result.text
    }

    private func presentWeb(_ url: URL) throws {
        guard let top = topViewController() else { throw SystemToolError.unavailable("找不到活动窗口") }
        let controller = WebSheetController(url: url)
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .fullScreen
        top.present(navigation, animated: true)
    }

    // MARK: - Media

    func media(action: String,
               source: String?,
               path: URL?,
               loop: Bool) async throws -> String {
        switch action.lowercased() {
        case "stop", "close":
            player?.pause()
            player = nil
            playerController?.dismiss(animated: true)
            playerController = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            return "已停止播放"
        case "pause":
            player?.pause()
            return "已暂停"
        case "resume":
            player?.play()
            return "继续播放"
        default:
            guard let url = path ?? source.flatMap({ URL(string: $0) }) else {
                throw SystemToolError.failed("缺少 source/path")
            }
            if url.isFileURL, !FileManager.default.fileExists(atPath: url.path) {
                throw SystemToolError.failed("媒体文件不存在：\(url.path)")
            }
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            let player = AVPlayer(url: url)
            let controller = AVPlayerViewController()
            controller.player = player
            controller.showsPlaybackControls = true
            controller.modalPresentationStyle = .fullScreen
            guard let top = topViewController() else { throw SystemToolError.unavailable("找不到活动窗口") }
            top.present(controller, animated: true)
            if loop { player.actionAtItemEnd = .none }
            player.play()
            self.player = player
            self.playerController = controller
            return "正在播放 \(url.lastPathComponent.isEmpty ? url.absoluteString : url.lastPathComponent)"
        }
    }

    // MARK: - Camera

    func capturePhoto() async throws -> Data {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            guard granted else { throw SystemToolError.denied("相机权限被拒绝，请在系统设置中开启") }
        } else if status != .authorized {
            throw SystemToolError.denied("相机权限未开启，请在系统设置中允许 PeakLLM 使用相机")
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            throw SystemToolError.unavailable("当前设备没有可用相机")
        }
        let probe = CameraProbe()
        activeProbes.append(probe)
        defer { activeProbes.removeAll { $0 === probe } }
        return try await probe.capture()
    }

    // MARK: - Photos

    func photos(action: String,
                limit: Int,
                destination: URL,
                sourcePath: URL?) async throws -> String {
        let granted = await requestPhotoAccess()
        guard granted else {
            throw SystemToolError.denied("相册权限被拒绝，请在系统设置中允许 PeakLLM 访问照片")
        }
        switch action.lowercased() {
        case "save", "import":
            guard let sourcePath else { throw SystemToolError.failed("缺少 path") }
            guard let data = try? Data(contentsOf: sourcePath),
                  let image = UIImage(data: data) else {
                throw SystemToolError.failed("不是可识别的图片：\(sourcePath.path)")
            }
            try await performPhotoChanges(image: image)
            return "已保存到系统相册：\(sourcePath.lastPathComponent)"

        case "export":
            let assets = recentAssets(limit: max(1, min(limit, 20)))
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            var lines: [String] = []
            for (index, asset) in assets.enumerated() {
                if let data = try? await imageData(for: asset) {
                    let file = destination.appendingPathComponent(
                        "photo-\(Self.timestamp())-\(index + 1).jpg")
                    try data.write(to: file)
                    lines.append(file.path)
                }
            }
            return lines.isEmpty ? "没有可导出的照片" : "已导出 \(lines.count) 张：\n" + lines.joined(separator: "\n")

        default:
            let assets = recentAssets(limit: max(1, min(limit, 50)))
            var lines: [String] = []
            for asset in assets {
                let resources = PHAssetResource.assetResources(for: asset)
                let name = resources.first?.originalFilename ?? asset.localIdentifier
                let date = asset.creationDate?.formatted(date: .numeric, time: .shortened) ?? "-"
                let type = asset.mediaType == .video ? "video" : "image"
                lines.append("\(type) · \(name) · \(date) · \(asset.pixelWidth)x\(asset.pixelHeight)")
            }
            return lines.isEmpty ? "相册为空" : "最近 \(lines.count) 项：\n" + lines.joined(separator: "\n")
        }
    }

    private func requestPhotoAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                continuation.resume(returning: status == .authorized || status == .limited)
            }
        }
    }

    private func recentAssets(limit: Int) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = limit
        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, stop in
            assets.append(asset)
            if assets.count >= limit { stop.pointee = true }
        }
        return assets
    }

    private func imageData(for asset: PHAsset) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            PHImageManager.default().requestImageDataAndOrientation(for: asset,
                                                                    options: options) { data, _, _, info in
                if let data {
                    continuation.resume(returning: data)
                } else if let error = info?[PHImageErrorKey] as? Error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(throwing: SystemToolError.failed("无法读取照片数据"))
                }
            }
        }
    }

    private func performPhotoChanges(image: UIImage) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { success, error in
                if success { continuation.resume() }
                else { continuation.resume(throwing: error ?? SystemToolError.failed("保存相册失败")) }
            }
        }
    }

    // MARK: - Contacts

    func contacts(query: String?, limit: Int) async throws -> String {
        let store = CNContactStore()
        let granted = await withCheckedContinuation { continuation in
            store.requestAccess(for: .contacts) { granted, _ in continuation.resume(returning: granted) }
        }
        guard granted else { throw SystemToolError.denied("通讯录权限被拒绝") }
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .givenName
        let needle = query?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        var lines: [String] = []
        try store.enumerateContacts(with: request) { contact, stop in
            let name = [contact.givenName, contact.familyName]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            let display = name.isEmpty ? contact.organizationName : name
            let phones = contact.phoneNumbers.map { $0.value.stringValue }.joined(separator: ", ")
            let emails = contact.emailAddresses.map { $0.value as String }.joined(separator: ", ")
            let haystack = "\(display) \(phones) \(emails)".lowercased()
            guard needle.isEmpty || haystack.contains(needle) else { return }
            lines.append([display, phones, emails].filter { !$0.isEmpty }.joined(separator: " | "))
            if lines.count >= max(1, min(limit, 100)) { stop.pointee = true }
        }
        return lines.isEmpty ? "没有匹配的联系人" : lines.joined(separator: "\n")
    }

    // MARK: - Calendar / Reminders

    func calendar(days: Int) async throws -> String {
        let store = EKEventStore()
        let granted = try await requestEventAccess(store: store, entity: .event)
        guard granted else { throw SystemToolError.denied("日历权限被拒绝") }
        let start = Date()
        let end = Calendar.current.date(byAdding: .day, value: max(1, min(days, 60)), to: start) ?? start
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        guard !events.isEmpty else { return "未来 \(days) 天没有日程" }
        return events.prefix(200).map { event in
            let time = "\(event.startDate.formatted(date: .numeric, time: .shortened)) - \(event.endDate.formatted(date: .omitted, time: .shortened))"
            return [time, event.title ?? "未命名", event.location ?? "", event.calendar.title]
                .filter { !$0.isEmpty }
                .joined(separator: " | ")
        }.joined(separator: "\n")
    }

    func reminders() async throws -> String {
        let store = EKEventStore()
        let granted = try await requestEventAccess(store: store, entity: .reminder)
        guard granted else { throw SystemToolError.denied("提醒事项权限被拒绝") }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                             ending: nil,
                                                             calendars: nil)
        let reminders: [EKReminder] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { items in
                continuation.resume(returning: items ?? [])
            }
        }
        guard !reminders.isEmpty else { return "没有未完成的提醒事项" }
        return reminders.prefix(200).map { reminder in
            let due = reminder.dueDateComponents?.date?.formatted(date: .numeric, time: .shortened) ?? "无日期"
            return [reminder.title ?? "未命名", due, reminder.calendar.title].joined(separator: " | ")
        }.joined(separator: "\n")
    }

    private func requestEventAccess(store: EKEventStore, entity: EKEntityType) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            if entity == .event {
                store.requestFullAccessToEvents { granted, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: granted) }
                }
            } else {
                store.requestFullAccessToReminders { granted, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: granted) }
                }
            }
        }
    }

    // MARK: - Motion

    func motion() async throws -> String {
        let manager = CMMotionManager()
        guard manager.isDeviceMotionAvailable else {
            throw SystemToolError.unavailable("设备不支持运动传感器")
        }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates()
        try? await Task.sleep(nanoseconds: 650_000_000)
        let motion = manager.deviceMotion
        manager.stopDeviceMotionUpdates()

        var lines: [String] = []
        if let motion {
            let a = motion.userAcceleration
            let g = motion.gravity
            let r = motion.rotationRate
            lines.append("加速度 x=\(fmt(a.x)) y=\(fmt(a.y)) z=\(fmt(a.z)) g")
            lines.append("重力 x=\(fmt(g.x)) y=\(fmt(g.y)) z=\(fmt(g.z)) g")
            lines.append("旋转 x=\(fmt(r.x)) y=\(fmt(r.y)) z=\(fmt(r.z)) rad/s")
            lines.append("姿态 roll=\(fmt(motion.attitude.roll)) pitch=\(fmt(motion.attitude.pitch)) yaw=\(fmt(motion.attitude.yaw))")
        } else {
            lines.append("未读到 device motion")
        }

        if CMPedometer.isStepCountingAvailable() {
            let pedometer = CMPedometer()
            let start = Calendar.current.startOfDay(for: Date())
            let data: CMPedometerData? = await withCheckedContinuation { continuation in
                pedometer.queryPedometerData(from: start, to: Date()) { data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data {
                lines.append("今日步数 \(data.numberOfSteps.intValue)")
                if let distance = data.distance { lines.append("今日距离 \(String(format: "%.0f", distance.doubleValue)) m") }
            }
        }
        return lines.joined(separator: "\n")
    }

    private func fmt(_ value: Double) -> String { String(format: "%.3f", value) }

    // MARK: - Audio recording / speech

    func recordAudio(seconds: Int, url: URL) async throws -> String {
        let granted = await requestMicrophoneAccess()
        guard granted else { throw SystemToolError.denied("麦克风权限被拒绝") }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        guard recorder.record() else { throw SystemToolError.failed("无法开始录音") }
        try? await Task.sleep(nanoseconds: UInt64(max(1, min(seconds, 60))) * 1_000_000_000)
        recorder.stop()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else { throw SystemToolError.failed("录音文件为空") }
        return "录音完成：\(url.path)（\(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))）"
    }

    func transcribe(url: URL, language: String?) async throws -> String {
        let granted = await requestSpeechAccess()
        guard granted else { throw SystemToolError.denied("语音识别权限被拒绝") }
        let locale = Locale(identifier: language ?? (L10n.isChinese ? "zh-CN" : "en-US"))
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw SystemToolError.unavailable("当前语言的语音识别不可用")
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.requiresOnDeviceRecognition = false

        var task: SFSpeechRecognitionTask?
        let result: SFSpeechRecognitionResult = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            task = recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    continuation.resume(returning: result)
                } else if let error {
                    resumed = true
                    continuation.resume(throwing: error)
                }
            }
        }
        _ = task
        return "识别结果（\(locale.identifier)）：\n" + result.bestTranscription.formattedString
    }

    private func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    private func requestSpeechAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    // MARK: - Authentication

    func authenticate(reason: String) async throws -> String {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw SystemToolError.unavailable(error?.localizedDescription ?? "设备未设置生物识别或密码")
        }
        let success: Bool = try await withCheckedThrowingContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication,
                                   localizedReason: reason) { success, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: success) }
            }
        }
        return success ? "身份验证成功" : "身份验证未通过"
    }

    // MARK: - Hardware

    func torch(on: Bool) async throws -> String {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
        guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else {
            throw SystemToolError.unavailable("设备没有手电筒")
        }
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        if on {
            try device.setTorchModeOn(level: min(1, AVCaptureDevice.maxAvailableTorchLevel))
            return "手电筒已打开"
        } else {
            device.torchMode = .off
            return "手电筒已关闭"
        }
    }

    func brightness(value: Double?) -> String {
        if let value {
            UIScreen.main.brightness = CGFloat(max(0, min(1, value)))
        }
        return "屏幕亮度 \(String(format: "%.0f%%", UIScreen.main.brightness * 100))"
    }

    func volume(value: Double?) -> String {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        if let value {
            let view = MPVolumeView(frame: CGRect(x: -1_000, y: -1_000, width: 120, height: 40))
            topViewController()?.view.addSubview(view)
            let slider = Self.findSlider(in: view)
            slider?.setValue(Float(max(0, min(1, value))), animated: false)
            slider?.sendActions(for: .valueChanged)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { view.removeFromSuperview() }
        }
        return "系统音量约 \(String(format: "%.0f%%", session.outputVolume * 100))"
    }

    private static func findSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        for child in view.subviews {
            if let slider = findSlider(in: child) { return slider }
        }
        return nil
    }

    func battery() -> String {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel < 0 ? nil : device.batteryLevel
        let state: String
        switch device.batteryState {
        case .charging: state = "充电中"
        case .full: state = "已充满"
        case .unplugged: state = "未充电"
        default: state = "未知"
        }
        return "电量 \(level.map { String(format: "%.0f%%", $0 * 100) } ?? "未知") · \(state)"
    }

    // MARK: - Bluetooth

    func bluetooth(seconds: Int) async throws -> String {
        let probe = BluetoothProbe(seconds: max(2, min(seconds, 15)))
        activeProbes.append(probe)
        defer { activeProbes.removeAll { $0 === probe } }
        return try await probe.scan()
    }

    // MARK: - Permissions

    func permissions() async -> String {
        let notifications = await UNUserNotificationCenter.current().notificationSettings()
        let location = CLLocationManager().authorizationStatus
        let photos = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        let camera = AVCaptureDevice.authorizationStatus(for: .video)
        let microphone = AVAudioApplication.shared.recordPermission
        let contacts = CNContactStore.authorizationStatus(for: .contacts)
        let calendars = EKEventStore.authorizationStatus(for: .event)
        let reminders = EKEventStore.authorizationStatus(for: .reminder)
        let motion = CMMotionActivityManager.authorizationStatus()
        let speech = SFSpeechRecognizer.authorizationStatus()
        let bluetooth = CBCentralManager.authorization

        return [
            "定位：\(Self.describe(location))",
            "相册：\(Self.describe(photos))",
            "相机：\(Self.describe(camera))",
            "麦克风：\(Self.describe(microphone))",
            "通讯录：\(Self.describe(contacts))",
            "日历：\(Self.describe(calendars))",
            "提醒事项：\(Self.describe(reminders))",
            "运动与健身：\(Self.describe(motion))",
            "语音识别：\(Self.describe(speech))",
            "蓝牙：\(Self.describe(bluetooth))",
            "通知：\(Self.describe(notifications.authorizationStatus))"
        ].joined(separator: "\n")
    }

    private static func describe(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "始终允许"
        case .authorizedWhenInUse: return "使用期间允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: PHAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .limited: return " limited"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: AVAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: AVAudioApplication.recordPermission) -> String {
        switch status {
        case .granted: return "允许"
        case .denied: return "已拒绝"
        case .undetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: CNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: EKAuthorizationStatus) -> String {
        switch status {
        case .authorized, .fullAccess: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        case .writeOnly: return "仅写入"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: CMAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: SFSpeechRecognizerAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: CBManagerAuthorization) -> String {
        switch status {
        case .allowedAlways: return "允许"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "允许"
        case .denied: return "已拒绝"
        case .provisional: return "临时允许"
        case .ephemeral: return "临时"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}

// MARK: - Location probe

@MainActor
private final class LocationProbe: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func request() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            switch manager.authorizationStatus {
            case .notDetermined:
                manager.requestWhenInUseAuthorization()
            case .authorizedAlways, .authorizedWhenInUse:
                manager.requestLocation()
            case .denied, .restricted:
                finish(.failure(SystemToolError.denied("定位权限未开启，请在系统设置中允许 PeakLLM 使用定位")))
            @unknown default:
                finish(.failure(SystemToolError.failed("未知定位权限状态")))
            }
            timeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 12_000_000_000)
                if !Task.isCancelled {
                    self.finish(.failure(SystemToolError.failed("定位超时")))
                }
            }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard continuation != nil else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            finish(.failure(SystemToolError.denied("定位权限被拒绝")))
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        finish(.success(location))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        timeout?.cancel()
        timeout = nil
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

// MARK: - Web probe

@MainActor
private final class WebProbe: NSObject, WKNavigationDelegate {
    private(set) var webView: WKWebView?
    private let url: URL
    private let action: String
    private let script: String?
    private var continuation: CheckedContinuation<(text: String, data: Data?), Error>?
    private var finished = false
    private var timeout: Task<Void, Never>?

    init(url: URL, action: String, script: String?) {
        self.url = url
        self.action = action
        self.script = script
        super.init()
    }

    func run() async throws -> (text: String, data: Data?) {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let configuration = WKWebViewConfiguration()
            configuration.allowsInlineMediaPlayback = true
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844),
                                 configuration: configuration)
            view.navigationDelegate = self
            view.isOpaque = false
            self.webView = view
            if action == "screenshot" {
                if let top = SystemTools.shared.topViewController() {
                    view.alpha = 0.01
                    view.frame = top.view.bounds
                    top.view.addSubview(view)
                }
            }
            view.load(URLRequest(url: url, timeoutInterval: 20))
            timeout = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                if !Task.isCancelled { self.fail(SystemToolError.failed("网页加载超时")) }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        gather()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    private func gather() {
        guard let webView else { return }
        let action = action
        let script = script
        if action == "screenshot" {
            webView.evaluateJavaScript("document.title || location.href") { value, _ in
                let title = (value as? String) ?? self.url.absoluteString
                let configuration = WKSnapshotConfiguration()
                webView.takeSnapshot(with: configuration) { image, error in
                    if let data = image?.pngData() {
                        self.succeed("\(title)\n\(webView.url?.absoluteString ?? self.url.absoluteString)", data)
                    } else {
                        self.fail(error ?? SystemToolError.failed("网页截图失败"))
                    }
                }
            }
            return
        }

        let js: String
        switch action {
        case "html": js = "document.documentElement.outerHTML"
        case "script": js = script ?? "document.body.innerText"
        default: js = "document.body.innerText || document.documentElement.innerText"
        }
        webView.evaluateJavaScript(js) { value, error in
            if let error {
                self.fail(error)
                return
            }
            var text = (value as? String) ?? ""
            if text.isEmpty { text = "（页面没有可读取文本）" }
            self.succeed("\(webView.title ?? "")\n\(webView.url?.absoluteString ?? self.url.absoluteString)\n\n\(String(text.prefix(30_000)))", nil)
        }
    }

    private func succeed(_ text: String, _ data: Data?) {
        guard !finished else { return }
        finished = true
        timeout?.cancel()
        timeout = nil
        continuation?.resume(returning: (text, data))
        continuation = nil
    }

    private func fail(_ error: Error) {
        guard !finished else { return }
        finished = true
        timeout?.cancel()
        timeout = nil
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

// MARK: - Simple WebKit sheet

private final class WebSheetController: UIViewController, WKNavigationDelegate {
    private let webView = WKWebView()
    private let url: URL

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = url.host ?? "WebKit"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done,
                                                            target: self,
                                                            action: #selector(close))
        webView.navigationDelegate = self
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        webView.load(URLRequest(url: url))
    }

    @objc private func close() { dismiss(animated: true) }
}

// MARK: - Camera probe

@MainActor
private final class CameraProbe: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private var continuation: CheckedContinuation<Data, Error>?

    func capture() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            guard let top = SystemTools.shared.topViewController() else {
                fail(SystemToolError.unavailable("找不到活动窗口"))
                return
            }
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
            picker.delegate = self
            picker.modalPresentationStyle = .fullScreen
            top.present(picker, animated: true)
        }
    }

    func imagePickerController(_ picker: UIImagePickerController,
                               didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard let image = info[.originalImage] as? UIImage,
              let data = image.jpegData(compressionQuality: 0.9) else {
            fail(SystemToolError.failed("没有拿到照片数据"))
            return
        }
        continuation?.resume(returning: data)
        continuation = nil
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        fail(SystemToolError.failed("用户取消了拍照"))
    }

    private func fail(_ error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

// MARK: - Bluetooth probe

@MainActor
private final class BluetoothProbe: NSObject, CBCentralManagerDelegate {
    private let seconds: Int
    private var manager: CBCentralManager?
    private var continuation: CheckedContinuation<String, Error>?
    private var found: [String: Int] = [:]
    private var finished = false

    init(seconds: Int) {
        self.seconds = seconds
        super.init()
    }

    func scan() async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            manager = CBCentralManager(delegate: self,
                                       queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: true])
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
                self.finish()
            }
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        case .unauthorized:
            fail(SystemToolError.denied("蓝牙权限被拒绝"))
        case .poweredOff:
            fail(SystemToolError.unavailable("蓝牙未开启"))
        case .unsupported:
            fail(SystemToolError.unavailable("设备不支持蓝牙"))
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = peripheral.name
            ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? "未命名"
        found[name] = RSSI.intValue
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        manager?.stopScan()
        manager = nil
        let lines = found.sorted { $0.value > $1.value }.map { "\($0.key) · RSSI \($0.value)" }
        continuation?.resume(returning: lines.isEmpty ? "没有发现蓝牙设备" : lines.joined(separator: "\n"))
        continuation = nil
    }

    private func fail(_ error: Error) {
        guard !finished else { return }
        finished = true
        manager?.stopScan()
        manager = nil
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
