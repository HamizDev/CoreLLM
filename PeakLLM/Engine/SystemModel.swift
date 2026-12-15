import Foundation
import FoundationModels

@available(iOS 26.0, *)
final class SystemModelEngine {
    private var session: LanguageModelSession?
    private var instructions: String = ""
    private var transcriptVersion = 0

    var isAvailable: Bool {
        SystemLanguageModel.default.isAvailable
    }

    var availabilityText: String {
        switch SystemLanguageModel.default.availability {
        case .available:
            return "可用 · 系统调度 ANE/GPU"
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "此设备不支持 Apple Intelligence"
            case .appleIntelligenceNotEnabled: return "尚未开启 Apple Intelligence"
            case .modelNotReady: return "系统模型尚未下载完成"
            @unknown default: return "不可用"
            }
        @unknown default:
            return "不可用"
        }
    }

    func reset(systemPrompt: String) {
        instructions = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        session = LanguageModelSession(instructions: instructions.isEmpty ? nil : instructions)
        transcriptVersion += 1
        EngineLog.shared.add("系统模型会话已重置（ANE）")
    }

    func respond(prompt: String,
                 onToken: @escaping (String) -> Void) async throws -> String {
        if session == nil {
            session = LanguageModelSession(instructions: instructions.isEmpty ? nil : instructions)
        }
        guard let session else { throw LlamaError.loadFailed("系统模型会话不可用") }
        let stream = session.streamResponse(to: prompt)
        var previous = ""
        var finalText = ""
        for try await snapshot in stream {
            try Task.checkCancellation()
            let text = snapshot.content
            if text.hasPrefix(previous) {
                let delta = String(text.dropFirst(previous.count))
                if !delta.isEmpty { onToken(delta) }
            } else if !text.isEmpty {
                onToken(text)
            }
            previous = text
            finalText = text
        }
        return finalText
    }
}
