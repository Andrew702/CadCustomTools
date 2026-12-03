@AGENTS.md

## Claude Code only
- Skills live in `.claude/skills/` and the subagents in `.claude/agents/` (`lisp-worker`, `autolisp-reviewer`, plus any made with the `new-agent` skill). Edit them there.
- Delegation tiers (AGENTS.md): the orchestrator is the main session model. Workers are the `<env>-worker` subagents, pinned to Sonnet (`lisp-worker` for AutoLISP/DCL). Reviewers are the `<env>-reviewer` subagents, with no `model` line, so they run on the session model (`autolisp-reviewer`). Don't use Haiku for code.
- Permissions and the edit hook live in `.claude/settings.json`. `git push` is denied there (no internet access).
- `ship-tool` has `disable-model-invocation: true`: only Andrew starts it, with `/ship-tool`.
- Before committing tool changes, hand the diff to the reviewer for its environment (`autolisp-reviewer` for `.lsp` / `.dcl`).
- `git add` / `git commit` are not pre-approved, so each commit asks Andrew; workers and reviewers never commit.
