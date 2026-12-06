---
name: project-setup
description: Machine/clone setup for CadCustomTools (ZWCAD support path, APPLOAD / Startup Suite, Python for the edit hook) and how the agent kit is wired for Claude Code (AGENTS.md, CLAUDE.md, .claude/skills, .claude/agents, settings and hook). Use when setting up, when a tool or the hook isn't loading, or before changing skills, agents, settings or hooks.
---

# CadCustomTools setup

The tools need no third-party software beyond ZWCAD.

## Run the tools in ZWCAD (required)
1. Add the **`CadCustomTools` root folder** to ZWCAD's Support File Search Path (`OPTIONS` → **Files** → **Support File Search Path**). Tools load shared code from `common/`, so a single tool folder on its own won't work.
2. `APPLOAD` → load `<Tool>/<Tool>.lsp`. Optionally add it to the **Startup Suite**: SelectionHistory and XrefLock track and filter from load time, so they belong there.
3. Without step 1, the loader asks once for `<Tool>.lsp` (`getfiled`) and then looks for `../common/`. If it reports "Could not locate CadCustomTools common/ folder", the repository isn't intact or the root isn't on the path.
4. Logs go to `<Tool>/logs/` (gitignored). If that folder is read-only, they fall back to ZWCAD's `TEMPPREFIX`; `<PFX>DEBUG` → `Path` shows the actual file.

## Agent harness (required for agent work)
5. **Python 3** on PATH as `python`. The edit hook runs `python tools/hooks/check_lsp.py` after every agent edit (stdlib only). The `zwcad_test` harness also needs `pywin32` (`python -m pip install pywin32`).
6. Nothing to register: Claude Code reads `.claude/settings.json`, `.claude/skills/` and `.claude/agents/` directly from the repo. Per-user overrides go in `.claude/settings.local.json` (gitignored).

## How the agent kit is wired
- `AGENTS.md` holds the project rules for any agent. `CLAUDE.md` imports it (`@AGENTS.md`) and adds the Claude-only notes.
- `.claude/skills/<name>/SKILL.md`: one folder per skill. Edit them here only.
  - Tool references: `hvac-room`, `fire-sprinkler`, `smart-filter`, `selection-history`, `xref-lock`, `create-similar`, `chwnet`, `room-tag`, `floor-model`.
  - `common-runtime`, `cad-debug-analyzer`, `new-cad-tool`, `new-agent`, `zwcad-test`, `ship-tool`, `project-setup`.
- `ship-tool` has `disable-model-invocation: true`: only `/ship-tool` (typed by Andrew) starts it.
- `.claude/agents/autolisp-reviewer.md`: the read-only AutoLISP/DCL reviewer, run on every tool diff before a commit (`ship-tool`, CLAUDE.md) and on the reviewed rows of a Delegation table.
- `.claude/agents/lisp-worker.md`: the worker (pinned to Sonnet) that takes the worker rows of a plan's Delegation table (AGENTS.md "Delegation"). It edits only the files its brief names and never commits.
- New worker/reviewer pairs for other environments (`<env>-worker` / `<env>-reviewer`) are created with the `new-agent` skill, from a plan's approved "Agent kit changes" table, and listed here.
- `.claude/settings.json`: allows the read-only git commands and `python tools/`; `git add`/`git commit` are not pre-approved, so every commit asks Andrew (workers and reviewers can't commit unnoticed); **denies `git push`** (no internet access; work stops at a local commit). It also wires the `PostToolUse` hook on `Edit|Write|MultiEdit` to `tools/hooks/check_lsp.py`.
- The hook logic lives only in `tools/hooks/check_lsp.py` (`.lsp` / `.dcl` / `.py` checks, plus the four-place command lists after an edit to a tool file, tool skill or root README), which also runs standalone: `python tools/hooks/check_lsp.py .`. Exit code 2 plus stderr is fed back to the agent.
- `.gitattributes` pins LF line endings for every clone, whatever `core.autocrlf` says.
