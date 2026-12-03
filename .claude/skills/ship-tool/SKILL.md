---
name: ship-tool
description: Finalize CadCustomTools changes - AutoLISP/ZWCAD review, hook check, command-list and docs consistency checks, then a local git commit. Use when Andrew says the tool is done, or asks to commit/ship.
disable-model-invocation: true
---

# Ship tool

1. Run `git status` and `git diff` to see what changed.
2. Run `python tools/hooks/check_lsp.py .` and fix everything it reports.
3. Hand the diff to the reviewer for each environment it touches: **autolisp-reviewer** for `.lsp` / `.dcl`, and any `<env>-reviewer` in `.claude/agents/` for its files (in a harness without subagents, apply the reviewer's checklist yourself). Fix the real issues it finds, and ask Andrew about anything that's a judgement call.
4. For each tool that changed, check:
   - every `(defun c:...)` appears in the entry-file `Commands:` header (the hook checks this), the tool README, the root README Tools table and the tool skill;
   - new `src/` modules are in that tool's loader `modules` list, and new `common/` modules are in `*ct-modules*` in `common/ct_boot.lsp`;
   - new log events are documented in the tool skill, with their invariants in `cad-debug-analyzer`;
   - code that changed in `common/` was checked against every tool that calls it.
5. Commit on `main` with a message like `Add <Tool>: <what it does>`, `Fix <Tool>: <bug>` or `Refactor common: <what>`. Stage specific paths, never `git add -A` blindly. **Never push**: the shell has no internet access, and `git push` is denied in settings.
6. Report the commit hash and anything Andrew still has to do by hand: re-`APPLOAD` the changed tools (all loaded tools after a `common/` change) and click-test.
