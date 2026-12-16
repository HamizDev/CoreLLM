"""Static layout and action wiring; iPhone UI and camera need device QA."""
import unittest
from pathlib import Path

CHAT = (Path(__file__).resolve().parents[1] / "CoreLLM/Views/ChatView.swift").read_text()

class MobileComposerTests(unittest.TestCase):
    def test_existing_attach_routes_live_in_one_menu(self):
        self.assertIn("private var composerToolsMenu", CHAT)
        self.assertIn(".photosPicker(isPresented: $showPhotoPicker", CHAT)
        self.assertIn("showFileImporter = true", CHAT)
        self.assertNotIn("private var attachmentButtons", CHAT)

    def test_primary_action_can_stop_or_send(self):
        self.assertIn("private var composerPrimaryAction", CHAT)
        self.assertIn("let shouldStop = app.chatBusy && !canSendInput", CHAT)
        self.assertIn("if shouldStop { app.stop() } else { sendOrInterject() }", CHAT)

    def test_camera_stages_a_preview_and_does_not_send(self):
        self.assertIn("private func attachCameraPhoto()", CHAT)
        section = CHAT.split("private func attachCameraPhoto()")[1].split("private var composerToolsMenu")[0]
        self.assertIn("capturePhoto()", section)
        self.assertIn("attachedImage = jpeg", section)
        self.assertNotIn("sendOrInterject()", section)
        self.assertNotIn("app.send(", section)

if __name__ == "__main__":
    unittest.main()
