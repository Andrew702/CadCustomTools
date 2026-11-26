@AGENTS.md

## Claude Code only
- Skills live in `.claude/skills/` and the `autolisp-reviewer` subagent in `.claude/agents/`. Edit them there.
- Permissions and the edit hook live in `.claude/settings.json`. `git push` is denied there (no internet access).
- `ship-tool` has `disable-model-invocation: true`: only Andrew starts it, with `/ship-tool`.
- Before committing tool changes, hand the diff to `autolisp-reviewer`.
