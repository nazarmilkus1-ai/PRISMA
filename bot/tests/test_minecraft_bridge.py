import unittest
import sys
import os
sys.path.insert(0, os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..')))
from bot.services.minecraft_bridge import _clean_text, _format_bridge_text, _looks_like_group_command

class TestMinecraftBridge(unittest.TestCase):
    def test_clean_text_basic(self):
        self.assertEqual(_clean_text("  Hello   world  "), "Hello world")
        self.assertEqual(_clean_text("\t\n  foo bar  "), "foo bar")
        self.assertEqual(_clean_text(""), "")

    def test_clean_text_max_length(self):
        long_text = "a" * 600
        self.assertEqual(_clean_text(long_text), "")
        self.assertEqual(_clean_text("a" * 501), "")

    def test_looks_like_group_command_group_commands(self):
        self.assertTrue(_looks_like_group_command("warn"))
        self.assertTrue(_looks_like_group_command("WARN"))
        self.assertTrue(_looks_like_group_command("  warn  "))
        self.assertTrue(_looks_like_group_command("warn:"))
        self.assertTrue(_looks_like_group_command("/warn"))

    def test_looks_like_group_command_non_group(self):
        self.assertFalse(_looks_like_group_command("hello"))
        self.assertFalse(_looks_like_group_command("player"))

    def test_looks_like_group_command_start_symbols(self):
        self.assertTrue(_looks_like_group_command("/"))
        self.assertTrue(_looks_like_group_command("+"))
        self.assertTrue(_looks_like_group_command("-"))
        self.assertTrue(_looks_like_group_command(" /"))
        self.assertTrue(_looks_like_group_command("+foo"))

    def test_looks_like_group_command_empty(self):
        self.assertTrue(_looks_like_group_command(""))


class BridgeTextTests(unittest.TestCase):
    def test_short_prefix_without_world(self):
        self.assertEqual(_format_bridge_text("xN4ZARx", "привіт"), "<b>[MC] xN4ZARx</b>\nпривіт")

    def test_html_is_escaped(self):
        self.assertEqual(_format_bridge_text("a<b>", "1 < 2 & 3"), "<b>[MC] a&lt;b&gt;</b>\n1 &lt; 2 &amp; 3")
