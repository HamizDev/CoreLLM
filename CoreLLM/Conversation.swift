import Foundation

struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String = "新对话"
    var messages: [ChatMessage] = []
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var modelID: String? = nil
    var modelName: String? = nil

    var preview: String {
        for message in messages.reversed() {
            let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text.replacingOccurrences(of: "\n", with: " ") }
            if let file = message.fileName { return "[文件] \(file)" }
            if message.imageJPEG != nil { return "[图片]" }
        }
        return "空对话"
    }

    var messageCountText: String {
        let count = messages.filter { $0.role != .system }.count
        return "\(count) 条消息"
    }
}
