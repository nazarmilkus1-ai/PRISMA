# PRISMA Points economy

PP is the community currency. One balance is shared by the game, the Telegram bot and the website. Only members with an accepted application take part.

| Part | Rules |
| --- | --- |
| Daily reward | `min(2 + streak, 8)` PP; every third day of a streak also gives cooked beef |
| Weekly reward | 25 PP and experience bottles after 4 claimed days in the week |
| Shop | Sections in the game menu; part of the spending feeds the bank fund |
| Bank | 7 or 30 day deposits, min 10 PP, max 5000 PP open at once, 1% opening fee, 5% early-close penalty; interest is limited by the fund (never more than half of it), so PP cannot be printed |
| Exchange | Price follows a seeded random walk stored in `market_ticks`; 2% fee to the fund; max 100 units per trade, 30 trades per day, position up to 500 units |
| Orders | A player escrows PP for N items; the deliverer gets the price minus 5% (fee to the fund) |
| Bounties | Opt-in only; 10% of a claimed bounty goes to the fund |

## Where it lives
- Database: `pp_*`, `market_*` tables and `mc_*` (game, service role), `participant_*` (website, authenticated), `bot_*` (bot, service role) RPCs. Tables are not readable directly.
- Public aggregate for the website: `get_public_economy()` (read-only, no personal data).
- Game commands: `/pp`, `/daily`, `/bank`, `/market`, `/profile`, `/story`.
- Website: `/app/bank`, `/app/market`, `/app/story`, public page `/economy`.
