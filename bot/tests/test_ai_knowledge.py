import unittest
from unittest import mock

from services.ai import knowledge


class KnowledgeTests(unittest.TestCase):
    def test_no_address_means_not_published(self):
        with mock.patch.object(knowledge.config, "MINECRAFT_JAVA_ADDRESS", ""), mock.patch.object(knowledge.config, "MINECRAFT_BEDROCK_ADDRESS", ""):
            text = knowledge.build_knowledge()
        self.assertIn("пока НЕ опубликован", text)
        self.assertNotIn("всегда актуальны в боте", text)

    def test_game_commands_are_known(self):
        text = knowledge.build_knowledge()
        for word in ("/bank", "/market", "/story", "/profile", "PRISMA Points"):
            self.assertIn(word, text)

    def test_operator_notes_go_first(self):
        with mock.patch.dict("os.environ", {"AI_PROJECT_NOTES": "сервер ещё не открыт"}):
            self.assertTrue(knowledge.build_knowledge().startswith("АКТУАЛЬНО СЕЙЧАС"))
            self.assertIn("сервер ещё не открыт", knowledge.current_notes())
        with mock.patch.dict("os.environ", {"AI_PROJECT_NOTES": ""}):
            self.assertEqual(knowledge.current_notes(), "")


if __name__ == "__main__":
    unittest.main()
