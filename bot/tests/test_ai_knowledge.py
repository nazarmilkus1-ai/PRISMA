import os
import sys
import unittest
from unittest import mock

for _k, _v in (("SUPABASE_URL", "http://localhost"), ("SUPABASE_KEY", "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.x"), ("BOT_TOKEN", "123456:TEST")):
    os.environ.setdefault(_k, _v)
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from services.ai import knowledge  # noqa: E402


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


class KeyRotationTests(unittest.TestCase):
    def test_keys_rotate_and_skip_paused(self):
        from services.ai import client
        with mock.patch.dict("os.environ", {"AI_API_KEY_USER": "k1, k2 ,k3"}):
            client._key_paused.clear()
            client._rotation.clear()
            self.assertEqual(client.keys_for("user"), ["k1", "k2", "k3"])
            self.assertEqual([client.pick_key("user") for _ in range(4)], ["k1", "k2", "k3", "k1"])
            client._pause_key("k2", 60)
            picks = {client.pick_key("user") for _ in range(6)}
            self.assertNotIn("k2", picks)
            client._key_paused.clear()


class LookupToolTests(unittest.TestCase):
    def test_lookup_tools_are_available_in_group_chat(self):
        from services.ai import member_tools
        names = {t["function"]["name"] for t in member_tools.TOOLS}
        for tool in ("player_lookup", "project_stats", "ask_developer"):
            self.assertIn(tool, names)
            self.assertIn(tool, member_tools._GROUP_TOOLS)
