"""Static wiring checks; device test still covers Files and iCloud selection."""
import unittest
from pathlib import Path

CHAT = (Path(__file__).resolve().parents[1] / "CoreLLM/Views/ChatView.swift").read_text()


class FileAttachmentTests(unittest.TestCase):
    def test_picker_does_not_depend_on_provider_declared_text_type(self):
        self.assertIn("allowedContentTypes: [.item]", CHAT)
        self.assertNotIn("allowedContentTypes: Self.fileTypes", CHAT)

    def test_read_errors_are_shown_in_composer_without_removing_attachment(self):
        self.assertIn("if let fileImportError", CHAT)
        self.assertIn("FileImportError.unsupported", CHAT)
        self.assertIn("case .failure(let error)", CHAT)
        self.assertIn("guard !isReadingFile else { return }", CHAT)

    def test_explicit_read_has_scope_size_and_decoding_guards(self):
        self.assertIn("startAccessingSecurityScopedResource()", CHAT)
        self.assertIn("stopAccessingSecurityScopedResource()", CHAT)
        self.assertIn("FileImportError.tooLarge", CHAT)
        self.assertIn("NSFileCoordinator", CHAT)
        self.assertIn("encoding: .utf16", CHAT)
        self.assertIn("PDFDocument(data: data)", CHAT)


if __name__ == "__main__":
    unittest.main()
