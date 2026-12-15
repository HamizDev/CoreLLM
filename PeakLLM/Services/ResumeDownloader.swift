import Foundation
import UIKit

final class ResumeDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = ResumeDownloader()

    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var handle: FileHandle?
    private var model: LocalModel?
    private var received: Int64 = 0
    private var expected: Int64 = 0
    private var progressHandler: ((Int64, Int64) -> Void)?
    private var completionHandler: ((Result<Int64, Error>) -> Void)?
    private var active = false
    private let lock = NSLock()

    private func main(_ block: @escaping () -> Void) {
        DispatchQueue.main.async(execute: block)
    }

    func resume(model: LocalModel,
                url: URL,
                progress: @escaping (Int64, Int64) -> Void,
                completion: @escaping (Result<Int64, Error>) -> Void) {
        lock.lock()
        if active {
            lock.unlock()
            completion(.failure(NSError(domain: "PeakLLM.resume", code: 1,
                                        userInfo: [NSLocalizedDescriptionKey: "已有续传任务"])))
            return
        }
        active = true
        lock.unlock()

        let destination = ModelStore.url(for: model)
        guard FileManager.default.fileExists(atPath: destination.path) else {
            active = false
            completion(.failure(NSError(domain: "PeakLLM.resume", code: 2,
                                        userInfo: [NSLocalizedDescriptionKey: "本地分片不存在"])))
            return
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value ?? 0
        if size >= model.bytes - 1_048_576 {
            active = false
            completion(.success(size))
            return
        }

        do {
            let handle = try FileHandle(forWritingTo: destination)
            handle.seekToEndOfFile()
            self.handle = handle
            self.model = model
            self.received = size
            self.expected = model.bytes
            self.progressHandler = progress
            self.completionHandler = completion

            var request = URLRequest(url: url)
            request.setValue("bytes=\(size)-", forHTTPHeaderField: "Range")
            request.setValue("PeakLLM/1.0 (iPhone; iOS 27)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 120
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 60 * 60
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            queue.name = "PeakLLM.resume"
            let session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
            self.session = session
            let task = session.dataTask(with: request)
            self.task = task
            self.main { UIApplication.shared.isIdleTimerDisabled = true }
            progress(size, model.bytes)
            task.resume()
            EngineLog.shared.add("续传请求 \(model.filename) from \(size) / \(model.bytes)")
        } catch {
            active = false
            completion(.failure(error))
        }
    }

    func urlSession(_ session: URLSession,
                    dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 200 {
                completionHandler(.cancel)
                finish(.failure(NSError(domain: "PeakLLM.resume", code: 3,
                                        userInfo: [NSLocalizedDescriptionKey: "服务器不支持 Range（返回 200）"])))
                return
            }
            guard http.statusCode == 206 else {
                completionHandler(.cancel)
                finish(.failure(NSError(domain: "PeakLLM.resume", code: http.statusCode,
                                        userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"])))
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let handle else { return }
        do {
            try handle.write(contentsOf: data)
            received += Int64(data.count)
            if let progressHandler {
                main { progressHandler(self.received, self.expected) }
            }
        } catch {
            dataTask.cancel()
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
            return
        }
        finish(.success(received))
    }

    private func finish(_ result: Result<Int64, Error>) {
        lock.lock()
        guard active else {
            lock.unlock()
            return
        }
        active = false
        lock.unlock()

        try? handle?.synchronize()
        try? handle?.close()
        handle = nil
        session?.invalidateAndCancel()
        session = nil
        task = nil
        main { UIApplication.shared.isIdleTimerDisabled = false }

        switch result {
        case .success(let size):
            if let model, size < model.bytes - 1_048_576 {
                completionHandler?(.failure(NSError(domain: "PeakLLM.resume", code: 4,
                                                    userInfo: [NSLocalizedDescriptionKey: "续传后大小不完整：\(size) / \(model.bytes)"])))
            } else {
                completionHandler?(.success(size))
            }
        case .failure(let error):
            completionHandler?(.failure(error))
        }
        completionHandler = nil
        progressHandler = nil
    }
}
