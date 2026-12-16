import Foundation
import Observation
import UIKit

enum DownloadStatus: String {
    case idle
    case downloading
    case paused
    case failed
    case completed
}

struct DownloadState: Equatable {
    var status: DownloadStatus = .idle
    var received: Int64 = 0
    var total: Int64 = 0
    var message: String = ""

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(received) / Double(total)))
    }
}

enum DownloadOverrides {
    /// In-memory URL overrides for LAN / self-hosted model installation.
    static var urls: [String: String] = [:]
}

struct DownloadSpec: Hashable {
    let key: String
    let modelID: String
    let url: URL
    let localName: String
    let expectedBytes: Int64
    let isProjector: Bool
    var isApproximate: Bool = false
}

extension LocalModel {
    var modelSpec: DownloadSpec {
        let url = DownloadOverrides.urls[id].flatMap(URL.init(string:)) ?? remoteURL
        return DownloadSpec(key: "model:\(id)",
                            modelID: id,
                            url: url,
                            localName: filename,
                            expectedBytes: expectedSizeBytes,
                            isProjector: false,
                            isApproximate: isApproximateSize)
    }

    var projectorSpec: DownloadSpec? {
        guard let info = projectorInfo else { return nil }
        guard let url = URL(string: "https://modelscope.cn/models/\(repository)/resolve/master/\(info.remoteName)") else { return nil }
        return DownloadSpec(key: "projector:\(repository)",
                            modelID: id,
                            url: url,
                            localName: projectorLocalName,
                            expectedBytes: info.bytes,
                            isProjector: true)
    }
}

@Observable
final class ModelDownloader: NSObject, URLSessionDownloadDelegate {
    static let shared = ModelDownloader()

    private(set) var states: [String: DownloadState] = [:]
    private let sessionIdentifier = "com.hamizdev.CoreLLM.downloads"
    private var session: URLSession!
    private var foregroundSession: URLSession!
    private var taskKey: [Int: String] = [:]
    private var keyTask: [String: URLSessionDownloadTask] = [:]
    private var pausedKeys = Set<String>()
    private var backgroundCompletions: [() -> Void] = []
    private let mapKey = "corellm.download.taskmap.v2"

    var knownSpecs: [String: DownloadSpec] {
        var result: [String: DownloadSpec] = [:]
        for model in ModelCatalog.all {
            result[model.modelSpec.key] = model.modelSpec
            if let projector = model.projectorSpec {
                result[projector.key] = projector
            }
        }
        return result
    }

    func setBackgroundCompletion(_ handler: @escaping () -> Void) {
        backgroundCompletions.append(handler)
    }

    private override init() {
        super.init()
        ModelStore.prepare()
        let config = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.httpMaximumConnectionsPerHost = 1
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 60 * 60 * 24
        config.allowsCellularAccess = true
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "CoreLLM.download"
        session = URLSession(configuration: config, delegate: self, delegateQueue: queue)

        let fgConfig = URLSessionConfiguration.default
        fgConfig.timeoutIntervalForRequest = 120
        fgConfig.timeoutIntervalForResource = 60 * 60 * 4
        let fgQueue = OperationQueue()
        fgQueue.maxConcurrentOperationCount = 1
        fgQueue.name = "CoreLLM.download.foreground"
        foregroundSession = URLSession(configuration: fgConfig, delegate: self, delegateQueue: fgQueue)

        restoreMapping()
    }

    // MARK: - Public state

    func state(for model: LocalModel) -> DownloadState {
        states[model.modelSpec.key] ?? DownloadState(total: model.expectedSizeBytes)
    }

    func projectorState(for model: LocalModel) -> DownloadState {
        guard let spec = model.projectorSpec else { return DownloadState() }
        return states[spec.key] ?? DownloadState(total: spec.expectedBytes)
    }

    func isDownloading(_ spec: DownloadSpec) -> Bool {
        keyTask[spec.key]?.state == .running
    }

    // MARK: - Start / pause / resume / cancel

    func start(_ model: LocalModel) {
        start(spec: model.modelSpec, foreground: false)
    }

    func startForeground(_ model: LocalModel) {
        start(spec: model.modelSpec, foreground: true)
    }

    func startProjector(_ model: LocalModel) {
        guard let spec = model.projectorSpec else { return }
        start(spec: spec, foreground: false)
    }

    private func start(spec: DownloadSpec, foreground: Bool = false) {
        if isInstalled(spec) {
            states[spec.key] = DownloadState(status: .completed, received: spec.expectedBytes, total: spec.expectedBytes)
            return
        }
        if let existing = keyTask[spec.key], existing.state == .running { return }
        pausedKeys.remove(spec.key)

        var request = URLRequest(url: spec.url)
        request.setValue("CoreLLM/1.0 (iPhone; iOS 27)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        let activeSession = foreground ? foregroundSession! : session!
        let task = activeSession.downloadTask(with: request)
        taskKey[task.taskIdentifier] = spec.key
        keyTask[spec.key] = task
        persistMapping()
        states[spec.key] = DownloadState(status: .downloading, total: spec.expectedBytes)
        if foreground {
            DispatchQueue.main.async { UIApplication.shared.isIdleTimerDisabled = true }
        }
        task.resume()
        EngineLog.shared.add("开始下载 \(spec.localName)\(foreground ? "（前台）" : "")")
    }

    func pause(_ model: LocalModel) {
        pause(spec: model.modelSpec)
    }

    func pauseProjector(_ model: LocalModel) {
        guard let spec = model.projectorSpec else { return }
        pause(spec: spec)
    }

    private func pause(spec: DownloadSpec) {
        guard let task = keyTask[spec.key] else { return }
        pausedKeys.insert(spec.key)
        task.cancel(byProducingResumeData: { [weak self] data in
            guard let self else { return }
            if let data {
                try? data.write(to: self.resumeURL(for: spec.key), options: .atomic)
            }
            DispatchQueue.main.async {
                var state = self.states[spec.key] ?? DownloadState()
                state.status = .paused
                state.message = "已暂停"
                state.total = max(state.total, spec.expectedBytes)
                self.states[spec.key] = state
            }
        })
    }

    func resume(_ model: LocalModel) {
        resume(spec: model.modelSpec)
    }

    func resumeProjector(_ model: LocalModel) {
        guard let spec = model.projectorSpec else { return }
        resume(spec: spec)
    }

    private func resume(spec: DownloadSpec) {
        if let data = try? Data(contentsOf: resumeURL(for: spec.key)) {
            let task = session.downloadTask(withResumeData: data)
            attach(task, key: spec.key)
            states[spec.key] = DownloadState(status: .downloading,
                                             received: states[spec.key]?.received ?? 0,
                                             total: spec.expectedBytes)
            task.resume()
            try? FileManager.default.removeItem(at: resumeURL(for: spec.key))
        } else {
            start(spec: spec)
        }
    }

    func cancel(_ model: LocalModel) {
        cancel(spec: model.modelSpec)
    }

    func cancelProjector(_ model: LocalModel) {
        guard let spec = model.projectorSpec else { return }
        cancel(spec: spec)
    }

    private func cancel(spec: DownloadSpec) {
        if let task = keyTask[spec.key] {
            taskKey[task.taskIdentifier] = nil
            task.cancel()
        }
        keyTask[spec.key] = nil
        pausedKeys.remove(spec.key)
        try? FileManager.default.removeItem(at: resumeURL(for: spec.key))
        states[spec.key] = DownloadState(status: .idle, total: spec.expectedBytes)
        persistMapping()
    }

    // MARK: - URLSession

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let key = key(for: downloadTask) else { return }
        DispatchQueue.main.async {
            var state = self.states[key] ?? DownloadState()
            state.status = .downloading
            state.received = totalBytesWritten
            if totalBytesExpectedToWrite > 0 { state.total = totalBytesExpectedToWrite }
            self.states[key] = state
        }
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let key = key(for: downloadTask),
              let spec = knownSpecs[key] else { return }
        let destination = ModelStore.modelsDirectory.appendingPathComponent(spec.localName)
        let fm = FileManager.default
        do {
            ModelStore.prepare()
            if fm.fileExists(atPath: destination.path) {
                try fm.removeItem(at: destination)
            }
            try fm.moveItem(at: location, to: destination)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var dest = destination
            try? dest.setResourceValues(values)

            let actual = (try? fm.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value ?? 0
            if spec.expectedBytes > 0 {
                let tolerance = spec.isApproximate
                    ? max(5_000_000, spec.expectedBytes / 10)
                    : 1_048_576
                if abs(actual - spec.expectedBytes) > tolerance {
                    throw NSError(domain: "CoreLLM.download", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "文件大小校验失败（\(actual) / 约 \(spec.expectedBytes)）"])
                }
            }

            DispatchQueue.main.async {
                self.states[key] = DownloadState(status: .completed, received: actual, total: actual)
                self.keyTask[key] = nil
                self.pausedKeys.remove(key)
                self.persistMapping()
                UIApplication.shared.isIdleTimerDisabled = false
                EngineLog.shared.add("下载完成 \(spec.localName) · \(ByteCountFormatter.string(fromByteCount: actual, countStyle: .file))")
                if spec.isProjector {
                    NotificationCenter.default.post(name: .projectorDidFinishDownload, object: spec.key)
                } else {
                    NotificationCenter.default.post(name: .modelDidFinishDownload, object: spec.modelID)
                }
            }
        } catch {
            try? fm.removeItem(at: destination)
            DispatchQueue.main.async {
                self.states[key] = DownloadState(status: .failed, received: 0, total: spec.expectedBytes, message: error.localizedDescription)
                self.keyTask[key] = nil
                self.persistMapping()
            }
        }
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        guard let error else { return }
        guard let key = key(for: task), let spec = knownSpecs[key] else { return }
        let nsError = error as NSError
        DispatchQueue.main.async {
            self.keyTask[key] = nil
            self.taskKey[task.taskIdentifier] = nil
            UIApplication.shared.isIdleTimerDisabled = false
            if self.pausedKeys.contains(key) || nsError.code == NSURLErrorCancelled {
                var state = self.states[key] ?? DownloadState()
                state.status = .paused
                state.message = "已暂停"
                state.total = max(state.total, spec.expectedBytes)
                self.states[key] = state
            } else {
                self.states[key] = DownloadState(status: .failed,
                                                 received: self.states[key]?.received ?? 0,
                                                 total: spec.expectedBytes,
                                                 message: nsError.localizedDescription)
                EngineLog.shared.add("下载失败 \(spec.localName)：\(nsError.localizedDescription)")
            }
            self.persistMapping()
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            let handlers = self.backgroundCompletions
            self.backgroundCompletions.removeAll()
            handlers.forEach { $0() }
        }
    }

    // MARK: - Mapping / resume

    private func key(for task: URLSessionTask) -> String? {
        if let key = taskKey[task.taskIdentifier] { return key }
        guard let url = task.originalRequest?.url else { return nil }
        if let match = knownSpecs.values.first(where: { $0.url == url }) {
            taskKey[task.taskIdentifier] = match.key
            return match.key
        }
        return nil
    }

    private func attach(_ task: URLSessionDownloadTask, key: String) {
        taskKey[task.taskIdentifier] = key
        keyTask[key] = task
        persistMapping()
    }

    private func isInstalled(_ spec: DownloadSpec) -> Bool {
        let path = ModelStore.modelsDirectory.appendingPathComponent(spec.localName).path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else { return false }
        guard spec.expectedBytes > 0 else { return size > 1_048_576 }
        if spec.isApproximate {
            return size >= Int64(Double(spec.expectedBytes) * 0.90)
        }
        return size >= spec.expectedBytes - 1_048_576
    }

    private func persistMapping() {
        let map = taskKey.reduce(into: [String: String]()) { $0[String($1.key)] = $1.value }
        UserDefaults.standard.set(map, forKey: mapKey)
    }

    private func restoreMapping() {
        if let stored = UserDefaults.standard.dictionary(forKey: mapKey) as? [String: String] {
            for (key, value) in stored {
                if let id = Int(key), knownSpecs[value] != nil {
                    taskKey[id] = value
                }
            }
        }
        session.getAllTasks { [weak self] tasks in
            guard let self else { return }
            for task in tasks {
                guard let download = task as? URLSessionDownloadTask else { continue }
                if let key = self.taskKey[task.taskIdentifier] ?? self.knownSpecs.values.first(where: { $0.url == download.originalRequest?.url })?.key {
                    DispatchQueue.main.async {
                        self.taskKey[task.taskIdentifier] = key
                        self.keyTask[key] = download
                        self.states[key] = DownloadState(status: .downloading, total: self.knownSpecs[key]?.expectedBytes ?? 0)
                    }
                }
            }
        }
        for (key, spec) in knownSpecs {
            if FileManager.default.fileExists(atPath: resumeURL(for: key).path) {
                states[key] = DownloadState(status: .paused, total: spec.expectedBytes, message: "已暂停")
            }
        }
    }

    private func resumeURL(for key: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let safe = key.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("resume-\(safe).data")
    }
}
