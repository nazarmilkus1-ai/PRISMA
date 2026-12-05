import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
os.environ.setdefault("BOT_TOKEN", "123456:TEST")

from services import points  # noqa: E402


class PpHubTests(unittest.TestCase):
    def test_hub_text_covers_rewards_bank_and_exchange(self):
        text = points.render_hub({
            "balance": 120,
            "daily": {"available": True, "reward": 3, "streak": 0, "week_days": 2, "weekly_needed": 4, "weekly_available": False, "weekly_reward": 25},
            "bank": {"open_total": 200, "deposits": 1, "matured": 1},
            "market": {"price": 10.5, "change_pct": 7.69, "units": 4, "value": 42},
        })
        for part in ("120 PP", "/daily", "2 из 4", "200 PP во вкладах", "готово к выдаче: 1", "10.5 PP", "+7.69%", "4 ед."):
            self.assertIn(part, text)

    def test_hub_without_deposits_shows_plans(self):
        text = points.render_hub({"balance": 0, "daily": {"available": False, "streak": 2}, "bank": {"deposits": 0}, "market": {"price": 10, "change_pct": -1.5, "units": 0}})
        self.assertIn("вкладов нет", text)
        self.assertIn("-1.5%", text)
        self.assertIn("серия: 2", text)


if __name__ == "__main__":
    unittest.main()
