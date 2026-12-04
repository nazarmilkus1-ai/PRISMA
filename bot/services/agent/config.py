"""Settings of the autonomous agent. Everything is overridable by environment variables."""
import os


def _env(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


def _int(name: str, default: int) -> int:
    try:
        return int(_env(name) or default)
    except ValueError:
        return default


def _flag(name: str, default: str = "0") -> bool:
    return _env(name, default).lower() in {"1", "true", "on", "yes"}


def _ids(name: str) -> set[int]:
    out: set[int] = set()
    for part in _env(name).replace(";", ",").split(","):
        part = part.strip()
        if part.lstrip("-").isdigit():
            out.add(int(part))
    return out


# The agent exists only here: https://t.me/c/4365081749/1469
CHAT_ID = _int("AGENT_CHAT_ID", -1004365081749)
THREAD_ID = _int("AGENT_THREAD_ID", 1469)

# Code access. Off (the default, owner's decision): the agent is an assistant of the admins. It reads code, logs and deploy states,
# answers their questions and reports real problems on production, but never writes to the repository (no commit, PR, merge).
CODE_ACCESS = _flag("AGENT_CODE_ACCESS")
ASSISTANT_CYCLE_SECONDS = max(300, _int("AGENT_ASSISTANT_CYCLE_SECONDS", 1800))
ASSISTANT_CHECK_SECONDS = max(900, _int("AGENT_ASSISTANT_CHECK_SECONDS", 21600))  # how often it looks at production on its own
ASSISTANT_STEPS = max(4, _int("AGENT_ASSISTANT_STEPS", 8))

# On-request mode (default): the developer agent works only on tasks people give it (and fixes its own PRs); it invents no goals.
ON_REQUEST_ONLY = _flag("AGENT_ON_REQUEST_ONLY", "1")

ENABLED = _env("AGENT_ENABLED", "1").lower() not in {"0", "false", "off", "no"}
CYCLE_SECONDS = max(120, _int("AGENT_CYCLE_SECONDS", 600))
REPORT_SECONDS = max(600, _int("AGENT_REPORT_SECONDS", 3600))
MAX_STEPS = _int("AGENT_MAX_STEPS", 32)
MAX_CALLS_PER_DAY = _int("AGENT_MAX_CALLS_PER_DAY", 12000)
MAX_COMMITS_PER_DAY = _int("AGENT_MAX_COMMITS_PER_DAY", 600)  # every edit is one small commit
MAX_SAYS_PER_CYCLE = 3
MAX_GOAL_CYCLES = _int("AGENT_MAX_GOAL_CYCLES", 8)  # cycles in a row on one self-chosen goal before it is closed (no endless polishing of one line)
# Autonomous mode: the agent merges its own PRs once every automatic check is green and the reviewer does not say BLOCK.
# PRs touching the agent's own code or database migrations are never merged by it; those wait for a human.
AUTO_MERGE = _env("AGENT_AUTO_MERGE", "1").lower() not in {"0", "false", "off", "no"}
MAX_AUTO_MERGES_PER_DAY = _int("AGENT_MAX_AUTO_MERGES_PER_DAY", 60)  # runaway guard, not a working limit
# While there is work (an active goal, a task, a PR to merge) cycles follow each other quickly instead of every 10 minutes.
BUSY_CYCLE_SECONDS = max(60, _int("AGENT_BUSY_CYCLE_SECONDS", 150))
# More finished changes than this waiting for a human: the agent stops opening new PRs but keeps working (fixes + ideas).
MAX_WAITING = _int("AGENT_MAX_WAITING", 20)
MAX_FILES_PER_COMMIT = 8
MAX_FILE_CHARS = 80_000
TOOL_RESULT_CHARS = 7000

BASE_BRANCH = _env("GITHUB_BASE_BRANCH") or "PRISMA"
BRANCH_PREFIX = "agent/"

# Only the owner (all permissions) and these extra Telegram ids may press the merge button.
MERGE_ADMIN_IDS = _ids("AGENT_MERGE_ADMIN_IDS")

# Paths the agent can never write, whatever it decides: CI, secrets and env templates.
WRITE_BLOCKED_PREFIXES = (".github/", "node_modules/", ".git/")
WRITE_BLOCKED_NAMES = ("render.env", "vercel.env")
# A PR touching these needs a human with database access, so the merge button refuses it.
MERGE_REFUSED_PREFIXES = ("supabase/migrations/",)
# Merging these is allowed but the card warns loudly.
SELF_PREFIXES = ("bot/services/agent/", "bot/handlers/agent_topic.py")
# The agent never merges these by itself (a person decides): infrastructure and dependencies, and the code that punishes, bans or lifts bans.
SENSITIVE_PREFIXES = (".github/", "scripts/", "bot/main.py", "bot/config", "bot/handlers/ban_review.py", "bot/services/ban_review.py",
                      "bot/handlers/moderation.py", "bot/handlers/admin_actions.py", "bot/handlers/automod.py")
SENSITIVE_NAMES = ("requirements.txt", "package.json", "package-lock.json", "Dockerfile", "render.yaml", "vercel.json", "pom.xml", "build.gradle", ".env")
# A change that mostly deletes working code is almost always a model that lost part of a file: it is rebuilt, never merged.
DESTRUCTIVE_MIN_DELETED = 150  # lines deleted in the whole PR (and more than twice what was added)
DESTRUCTIVE_FILE_DELETED = 80  # lines deleted in one file (and more than twice what was added there, plus 20)
SHRINK_MIN_LINES = 40  # a committed file shorter than 70% of what is on the base branch is refused (files under this size are exempt)

# Read-only documentation sites the agent may fetch (https, no redirects off this list).
WEB_ALLOWLIST = (
    "docs.papermc.io", "jd.papermc.io", "docs.python.org", "docs.aiogram.dev", "nextjs.org", "react.dev",
    "supabase.com", "developer.mozilla.org", "docs.github.com", "docs.render.com", "vercel.com",
    "typescriptlang.org", "wiki.vg", "minecraft.wiki", "docs.advntr.dev", "geysermc.org",
)


def auto_merge_on(state: dict) -> bool:
    """Autonomous mode switch: the admin's /agent_auto choice (stored in state) wins over the AGENT_AUTO_MERGE default."""
    value = state.get("auto_merge")
    return AUTO_MERGE if value is None else bool(value)
