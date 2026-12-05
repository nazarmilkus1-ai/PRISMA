# PRISMA 2.1.0 — Release Status

**Status: integration candidate. Not a stable release declaration.**

The inspected integration snapshot reports VERSION=2.1.0. Component package manifests and the Minecraft command catalog are aligned to 2.1.0. The Paper plugin build targets Paper API 26.3.build.195-stable and Java 25.

## Scope of the release

PRISMA 2.1.0 ships for a plain survival server. Maze Runner and the Escape-From/wipe ideas are out of scope and were removed. The first market draft was dropped; a new PP exchange replaced it (see docs/ECONOMY.md). Added since the first candidate: daily and weekly rewards, shop sections, the PP bank, the order board and opt-in bounties, story chapters/contracts/seasons, the PP exchange with a 24h chart (`/market`), the player profile card (`/profile`), the cabinet pages Story/Market/Bank, the public Economy page, panel quest management, an AI assistant that can look up public player facts, and: PRISMA Points (`/pp`, game menu shop and selling, event entry fees and prize payout), Minecraft encyclopedia in the Wiki, panel Wiki editor through the `staff_manage_wiki` gateway, `/menu` chest GUI (Java and Bedrock), personal fog-of-war `/worldmap`, Bedrock gamertags with spaces, one extra account per player on the other platform (never online at the same time), graves that last 15 minutes, and the weekly inactivity warning (off until `ACTIVITY_WARN=1`): under 60 min in Minecraft or under 50 messages in the Telegram chat per 7 days = 1 warning (30 days, 5 active warnings = ban). Bans last 30 days; when the term ends the player stays banned until an admin presses «Вернуть» (the bot then unbans him in the chat and sends an invite link) or «Оставить бан»; `/bans` lists those waiting.

## Verification state

- Production branch: PRISMA. Every change since 2026-11-14 went through a pull request with passing GitHub Actions (architecture, bot, site, panel, minecraft-plugin). The plugin job is a compile check only; the release JAR is published to the `plugin-latest` release after the merge build.
- Production migrations are applied through `prisma_public_economy` (2026-12-05), including the Minecraft encyclopedia seeds, the PP economy, the story, profile and AI lookup migrations.
- Supabase advisors (2026-12-05): no errors. Security warnings are by design (public `get_public_*` RPCs and permission-checked participant/staff RPCs); the one real item is leaked-password protection, which is an Auth dashboard toggle that is still off. Performance advisor findings were indexed in `prisma_fk_indexes`.
- AI: the bot uses OpenRouter free models; the account-wide free daily allowance (`free-models-per-day`) is the limiting factor. 10 credits on the account lift it to 1000 requests per day.
- Secrets: render.env, vercel.env and plugin config.yml were briefly tracked (ba7e7d8) and remain in git history of a public repository; every key in them must be rotated before release.
- Live Paper 26.3 runtime validation (menu, map, multi-account block, graves, Floodgate `replace-spaces`) was not confirmed yet.

These are point-in-time observations. Re-check the exact commit before making a release statement.

## Release gate

Do not mark 2.1.0 stable until all of the following have been completed against the exact release candidate:

1. Run release, architecture, RPC-contract, and module-registry checks.
2. Run Python compilation and website/dashboard typecheck and build checks.
3. Build the plugin using Java 25 and the checked-in Gradle 9.4.0 wrapper.
4. Verify JAR contents and plugin metadata.
5. Apply and validate migrations on an isolated test database.
6. Test Java and Bedrock identity flows on an isolated Paper 26.3 environment with the intended Geyser/Floodgate setup.
7. Test persistence and recovery for homes, spawns, journeys/checkpoints, graves, and chat-bridge queues across restarts and failure cases.
8. Test permission boundaries, moderation actions, and audit records for staff roles below, equal to, and above a target role.
9. Complete a Telegram application → staff approval → backend eligibility → Minecraft join/authentication flow.
10. Verify health checks, deployment configuration, backups, and rollback procedures.

Update this page when verification state changes. Remove candidate warnings only after the corresponding checks have passed.
