"""Check inert attachment, history, persistence, and export boundaries."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1] / "CoreLLM"
CHAT = (ROOT / "Views/ChatView.swift").read_text()
APP = (ROOT / "AppState.swift").read_text()
STORE = (ROOT / "Services/ConversationStore.swift").read_text()

class BinaryAttachmentChecks(unittest.TestCase):
    def test_binary_types_bypass_the_text_decoder(self):
        self.assertIn('["deb", "dylib", "zip"]', CHAT)
        self.assertIn("return .binary(data)", CHAT)
        self.assertIn("case .binary(let data)", CHAT)

    def test_attach_does_not_send_or_execute_binary(self):
        self.assertIn("try app.saveLocalBinaryAttachment", CHAT)
        method = APP.split("func saveLocalBinaryAttachment", 1)[-1].split("func send(", 1)[0]
        self.assertIn("try ConversationStore.shared.saveWithAttachment", method)
        for unwanted in ("generate", "interject(", "workspace.", "cloudEngine", "send("):
            self.assertNotIn(unwanted, method)
        self.assertIn("copy.localAttachment = nil", APP)

    def test_persist_atomically_and_remove_with_conversation(self):
        self.assertIn("try bytes.write(to:", STORE)
        self.assertIn("try writeConversation(conversation)", STORE)
        self.assertIn("removeItem(at: attachmentRoot(for:", STORE)
        self.assertIn("ShareLink(item: url)", CHAT)

if __name__ == "__main__":
    unittest.main()
