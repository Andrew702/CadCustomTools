@AGENTS.md

## Claude Code only
- Skills live in `.claude/skills/` and the subagents in `.claude/agents/` (`lisp-worker`, `autolisp-reviewer`, plus any made with the `new-agent` skill). Edit them there.
- Permissions and the edit hook live in `.claude/settings.json`. `git push` is denied there (no internet access).
- `ship-tool` has `disable-model-invocation: true`: only Andrew starts it, with `/ship-tool`.
- `git add` / `git commit` are not pre-approved, so each commit asks Andrew; workers and reviewers never commit.

## Minimal workflow (off, Andrew 2026-12-08)
While on, delegation is optional, not required: it relaxes AGENTS.md "Delegation (orchestrator / worker)" and the rules below.
- The main session does the work by default, like a plain Claude Code session. Use `lisp-worker`, `autolisp-reviewer` or built-in helpers only when you judge it worth it (e.g. a large mechanical copy, or a review of a risky diff).
- A Delegation table is needed only in plans that actually delegate. The reviewer pass before commits is your call, not mandatory.
- When you do delegate, follow the rules in "Delegation" below and AGENTS.md (confirmed decisions only, narrow briefs, one writer per file).
- Still in force: "Decisions go through Andrew" (Assumptions list, asking in rounds), the edit hook, and asking before each commit.
- To switch the mode off, change "on" to "off" in this heading.

## Delegation
- Delegation tiers (AGENTS.md): the orchestrator is the main session model. Workers are the `<env>-worker` subagents, pinned to Sonnet (`lisp-worker` for AutoLISP/DCL). Reviewers are the `<env>-reviewer` subagents, with no `model` line, so they run on the session model (`autolisp-reviewer`). Don't use Haiku for code.
- `lisp-worker` only gets narrow briefs that name the exact files to read and write (copies, renames, spec'd functions, static DCL). Docs, `cad-debug-analyzer` sections, test suites and anything that needs reading a tool to understand it are written by the orchestrator. Don't run several workers in parallel unless each brief is narrow.
- Before committing tool changes, hand the diff to the reviewer for its environment (`autolisp-reviewer` for `.lsp` / `.dcl`).
