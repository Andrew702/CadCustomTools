@AGENTS.md

## Claude Code only
- Skills live in `.claude/skills/` and the `autolisp-reviewer` and `lisp-worker` subagents in `.claude/agents/`. Edit them there.
- Delegation tiers (AGENTS.md): the orchestrator is the main session model; the worker is the `lisp-worker` subagent (pinned to Sonnet). Don't use Haiku for AutoLISP code.
- Permissions and the edit hook live in `.claude/settings.json`. `git push` is denied there (no internet access).
- `ship-tool` has `disable-model-invocation: true`: only Andrew starts it, with `/ship-tool`.
- Before committing tool changes, hand the diff to `autolisp-reviewer`.
