"""Static guardrails for DOCX text, PDF OCR, and bounded file imports."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "CoreLLM"
CHAT = (ROOT / "Views/ChatView.swift").read_text()
ZIP = (ROOT / "Workspace/ViewerSupport.swift").read_text()
APP = (ROOT / "AppState.swift").read_text()

class DocumentAttachmentTests(unittest.TestCase):
    def test_import_cap_applies_to_metadata_and_streamed_bytes(self):
        self.assertIn("let limit = 32 * 1024 * 1024", CHAT)
        self.assertIn("fileLength <= UInt64(maxFileBytes)", CHAT)
        self.assertIn("data.count + chunk.count <= limit", CHAT)

    def test_docx_reads_only_bounded_wordprocessingml_body(self):
        self.assertIn('file.pathExtension.lowercased() == "docx"', CHAT)
        self.assertIn('$0.name == "word/document.xml"', CHAT)
        self.assertIn("expandedByteLimit: 4 * 1024 * 1024", CHAT)
        self.assertIn("parser.shouldResolveExternalEntities = false", CHAT)
        self.assertIn('range(of: "<!DOCTYPE"', CHAT)
        self.assertIn("!entry.isSymlink", CHAT)
        self.assertIn("guard output.count == entry.uncompressedSize", ZIP)

    def test_pdf_uses_native_text_before_bounded_on_device_ocr(self):
        self.assertIn("page.string", CHAT)
        self.assertIn("let maxScannedPages = 12", CHAT)
        self.assertIn("VNRecognizeTextRequest()", CHAT)
        self.assertIn("page.getDrawingTransform", CHAT)
        self.assertIn("min(document.pageCount, maxPDFPages)", CHAT)

    def test_apple_system_model_gets_bounded_extracted_text_not_images(self):
        self.assertIn("historyMessage(user, fileLimit: 2_000).content", APP)
        self.assertIn("if useAppleModel && imageJPEG != nil", APP)
        self.assertNotIn("Apple 系统模型模式暂不支持图片/文件附件", APP)

if __name__ == "__main__":
    unittest.main()
