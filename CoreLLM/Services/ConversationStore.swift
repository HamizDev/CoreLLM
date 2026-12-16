import Foundation

/// An application-owned draft file, never a URL granted directly by a provider.
struct StagedChatAttachment: Sendable {
    let url: URL
    let byteCount: Int

    func discard() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}

final class ConversationStore {
    static let shared = ConversationStore()

    private let directory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("CoreLLM/Conversations", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func all() -> [Conversation] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory,
                                                                      includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles]) else {
            return []
        }
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { url -> Conversation? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(Conversation.self, from: data)
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func save(_ conversation: Conversation) {
        do {
            try writeConversation(conversation)
        } catch {
            NSLog("ConversationStore save failed: %@", error.localizedDescription)
        }
    }

    func saveWithAttachment(_ conversation: Conversation,
                            attachment: LocalChatAttachment, bytes: Data) throws {
        guard bytes.count == attachment.byteCount else { throw CocoaError(.fileWriteUnknown) }
        try commitAttachment(conversation, attachment: attachment) { destination in
            try bytes.write(to: destination, options: [.atomic, .completeFileProtection])
        }
    }

    func saveWithAttachment(_ conversation: Conversation, attachment: LocalChatAttachment,
                            staged: StagedChatAttachment) throws {
        let values = try staged.url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, values.fileSize == staged.byteCount,
              staged.byteCount == attachment.byteCount else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let files = FileManager.default
        try commitAttachment(conversation, attachment: attachment, rollback: { destination in
            if !files.fileExists(atPath: staged.url.path), files.fileExists(atPath: destination.path) {
                try files.moveItem(at: destination, to: staged.url)
            }
        }) { destination in
            try files.moveItem(at: staged.url, to: destination)
        }
    }

    private func commitAttachment(_ conversation: Conversation, attachment: LocalChatAttachment,
                                  rollback: (URL) throws -> Void = { _ in },
                                  write: (URL) throws -> Void) throws {
        guard let destination = attachmentURL(attachment, conversationID: conversation.id, mustExist: false) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let parent = destination.deletingLastPathComponent()
        let files = FileManager.default
        do {
            try files.createDirectory(at: parent, withIntermediateDirectories: true)
            var root = attachmentRoot(for: conversation.id)
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try root.setResourceValues(properties)
            try write(destination)
            try writeConversation(conversation)
        } catch {
            try rollback(destination)
            try? files.removeItem(at: parent)
            throw error
        }
    }

    func attachmentURL(_ attachment: LocalChatAttachment, conversationID: UUID,
                       mustExist: Bool = true) -> URL? {
        let name = attachment.name
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\0") else { return nil }
        let url = attachmentRoot(for: conversationID)
            .appendingPathComponent(attachment.id.uuidString, isDirectory: true)
            .appendingPathComponent(name, isDirectory: false)
        return !mustExist || FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func delete(_ id: UUID) {
        let files = FileManager.default
        let record = url(for: id)
        if files.fileExists(atPath: record.path) {
            do { try files.removeItem(at: record) } catch { return }
        }
        try? files.removeItem(at: attachmentRoot(for: id))
    }

    private func attachmentRoot(for id: UUID) -> URL {
        directory.appendingPathComponent(".Attachments", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func writeConversation(_ conversation: Conversation) throws {
        let data = try encoder.encode(conversation)
        try data.write(to: url(for: conversation.id), options: .atomic)
    }

    func rename(_ id: UUID, title: String) {
        guard var conversation = load(id) else { return }
        conversation.title = title
        conversation.updatedAt = Date()
        save(conversation)
    }

    func load(_ id: UUID) -> Conversation? {
        guard let data = try? Data(contentsOf: url(for: id)) else { return nil }
        return try? decoder.decode(Conversation.self, from: data)
    }

    private func url(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).json")
    }
}
