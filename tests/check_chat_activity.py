"""Release-source checks for bundled branding and chat presentation wiring."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHAT = (ROOT / "CoreLLM/Views/ChatView.swift").read_text()
PIP = (ROOT / "CoreLLM/Services/CorePiPController.swift").read_text()
APP = (ROOT / "CoreLLM/AppState.swift").read_text()


class ChatActivitySourceChecks(unittest.TestCase):
    def test_only_one_model_settings_surface(self):
        self.assertIn("private var chatControlsSheet", CHAT)
        self.assertIn("sectionReasoning", CHAT)
        self.assertIn("sectionServiceTier", CHAT)
        self.assertNotIn('Text(fastOn ? "Fast 开"', CHAT)

    def test_activity_does_not_force_expansion_and_can_reveal_nested_output(self):
        self.assertIn("@State private var activityExpanded = false", CHAT)
        self.assertIn("detailExpanded", CHAT)
        self.assertIn("Text(verbatim: detail)", CHAT)
        self.assertIn("if let result = entry.result", CHAT)
        self.assertIn("pendingByTool", CHAT)
        self.assertNotIn("if !userToggledTools { toolsExpanded = true }", CHAT)

    def test_live_metrics_distinguish_visible_text_from_usage(self):
        self.assertIn("visibleCharactersPerSecond", CHAT)
        self.assertIn("answerRateIsUnverified: true", APP)
        self.assertIn("accessibilityReduceMotion", CHAT)

    def test_pip_runtime_icon_matches_the_app_icon(self):
        assets = ROOT / "CoreLLM/Assets.xcassets"
        self.assertNotIn('drawText("P"', PIP)
        self.assertIn('UIImage(named: "PiPBrandIcon")', PIP)
        entry = json.loads((assets / "PiPBrandIcon.imageset/Contents.json").read_text())
        runtime = assets / "PiPBrandIcon.imageset" / entry["images"][0]["filename"]
        app_icon = assets / "AppIcon.appiconset/AppIcon.png"
        self.assertEqual(runtime.read_bytes(), app_icon.read_bytes())


if __name__ == "__main__":
    unittest.main()
