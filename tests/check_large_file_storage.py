"""Static checks for staged originals and bounded model input."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1] / "CoreLLM"
CHAT = (ROOT / "Views/ChatView.swift").read_text()
STORE = (ROOT / "Services/ConversationStore.swift").read_text()

class LargeFileStorageChecks(unittest.TestCase):
    def test_document_cap_does_not_raise_in_memory_limit(self):
        self.assertIn("512 * 1024 * 1024", CHAT)
        self.assertIn("let limit = 32 * 1024 * 1024", CHAT)
        self.assertIn("return .staged(try stageSelectedFile", CHAT)
        self.assertIn("PDFDocument(url: file)", CHAT)
        self.assertIn("read(upToCount: 768 * 1024)", CHAT)

    def test_staging_copies_bounded_chunks_to_disk_and_cleans_up(self):
        self.assertIn("read(upToCount: 256 * 1024)", CHAT)
        self.assertIn("try output.write(contentsOf: chunk)", CHAT)
        self.assertIn("discardStagedFile()", CHAT)
        self.assertIn("files.moveItem(at: staged.url, to: destination)", STORE)
        self.assertIn("files.moveItem(at: destination, to: staged.url)", STORE)

    def test_large_source_is_not_enqueued_as_a_model_payload(self):
        self.assertIn("try app.saveLocalBinaryAttachment(name: name, staged: staged", CHAT)
        self.assertIn("historyMessage", (ROOT / "AppState.swift").read_text())
        self.assertIn("localAttachment", (ROOT / "Models.swift").read_text())

if __name__ == "__main__":
    unittest.main()
