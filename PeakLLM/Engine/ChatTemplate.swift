import Foundation

enum ChatTemplate {
    /// Qwen3.5 / Qwen3 use ChatML plus a literal <think> block.
    /// The template's own `enable_thinking=false` branch pre-fills an empty
    /// think block, which is reproduced here so the model answers directly.
    static func qwen(messages: [ChatMessage], system: String, thinking: Bool, imageCount: Int = 0) -> String {
        var out = ""
        let sys = clean(system).trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty {
            out += "<|im_start|>system\n\(sys)<|im_end|>\n"
        }
        let lastUserIndex = messages.lastIndex(where: { $0.role == .user })
        for (index, message) in messages.enumerated() {
            switch message.role {
            case .system:
                continue
            case .user:
                var text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                if index == lastUserIndex && imageCount > 0 {
                    let markers = String(repeating: "<__media__>\n", count: imageCount)
                    if text.isEmpty { text = "请描述这张图片。" }
                    out += "<|im_start|>user\n\(markers)\(text)<|im_end|>\n"
                } else {
                    guard !text.isEmpty else { continue }
                    out += "<|im_start|>user\n\(text)<|im_end|>\n"
                }
            case .assistant:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>assistant\n\(text)<|im_end|>\n"
            }
        }
        out += "<|im_start|>assistant\n"
        if thinking {
            out += "<think>\n"
        } else {
            out += "<think>\n\n</think>\n\n"
        }
        return out
    }

    static func chatml(messages: [ChatMessage], system: String) -> String {
        var out = ""
        let sys = clean(system).trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty { out += "<|im_start|>system\n\(sys)<|im_end|>\n" }
        for message in messages {
            switch message.role {
            case .system: continue
            case .user:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>user\n\(text)<|im_end|>\n"
            case .assistant:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>assistant\n\(text)<|im_end|>\n"
            }
        }
        out += "<|im_start|>assistant\n"
        return out
    }

    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(of: "<|im_start|>", with: "")
            .replacingOccurrences(of: "<|im_end|>", with: "")
            .replacingOccurrences(of: "<|endoftext|>", with: "")
            .replacingOccurrences(of: "</think>", with: "")
    }
}
