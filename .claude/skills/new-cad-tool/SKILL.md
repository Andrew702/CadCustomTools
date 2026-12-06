---
name: new-cad-tool
description: Scaffold a new ZWCAD AutoLISP tool in CadCustomTools (tool folder, entry .lsp with the common/ bootstrap, src/ modules, log wrapper, debug command, README, skill, root README row). Use when Andrew wants a new CAD tool or command set.
---

# New CAD tool

1. **Gather** (ask only for what is missing, in rounds of at most 4 questions, per AGENTS.md):
   - what the tool does, and its commands;
   - folder name (`PascalCase`, e.g. `DuctSizer`) and a 2–3 letter prefix that isn't taken (taken: `rt ff sf sh xlk cs cn rg tgm fm ct`);
   - whether it needs a dialog (static `.dcl` like HvacRoom, or generated like SmartFilter), selection, reactors, XDATA (which app name), or CSV export.
2. **Plan with delegation.** Open the plan with Assumptions, then the Delegation table (AGENTS.md "Delegation"). Typical worker rows: loader block + `<pfx>_log.lsp` from SmartFilter, `<PFX>DEBUG`, README / skill / root README / `cad-debug-analyzer` rows (step 5), test-case boilerplate (step 7). Typical orchestrator rows: the tool's own logic, dialogs with behaviour, `*error*` handlers, anything in `common/`. If part of the tool is in a language or runtime no agent covers (e.g. Python), add the "Agent kit changes" table too. Get Andrew's OK on all of it before creating files, create any new agents with the `new-agent` skill, then brief each worker row's agent.
3. **Reuse first.** Read the `common-runtime` skill. Area, rounding, layers, boundary, preview, CSV, counters and DCL helpers already exist as `ct-` functions. Don't write tool copies; the edit hook flags them. If the new tool needs something another tool already has but `common/` doesn't, move it into `common/` (and switch the other tool over) instead of copying it.
4. **Create the files.** Use `SmartFilter/` as the model for a small tool and `HvacRoom/` for a dialog + export tool:
   - `<Tool>/<Tool>.lsp`:
     - header `;;; Commands: ...` listing every `c:` command, including `<PFX>DEBUG`;
     - `(vl-load-com)`;
     - copy the loader block (`<pfx>-ensure-trailing-slash`, `<pfx>-resolve-root-dir`, `<pfx>-resolve-common-dir`, `<pfx>-load-common`, `<pfx>-load-modules` with `(foreach m (if ok modules nil) ...)` and the `MODULE_LOAD` event) from `SmartFilter/SmartFilter.lsp`, renaming the prefix and the marker file;
     - then the commands. Each command gets an `*error*` handler that restores the sysvars it changes and calls `<pfx>-log-error` / `<pfx>-log-end "cancelled"`. Each run starts with `<pfx>-log-begin "<CMD>"` and ends with `<pfx>-log-end "<outcome>"`.
   - `<Tool>/src/<pfx>_log.lsp`: copy `SmartFilter/src/sf_log.lsp`. Change the `ct-log-register` arguments (`"<Tool>" "<pfx>" "<lowercase stem>" "<DEFAULT CMD>" *<pfx>-root-dir*`) and the environment fields in `<pfx>-log-begin`.
   - `<Tool>/src/<pfx>_*.lsp`: tool-only logic. Put every local in the `/ ...` list. Globals are `*<pfx>-name*`, initialized with `(if (not (boundp '*<pfx>-x*)) ...)` so reloads keep state.
   - `(defun c:<PFX>DEBUG () (<pfx>-log-debug-cmd) (princ))`.
5. **Docs**, mirroring the existing tools:
   - `<Tool>/README.md`: structure, setup (root folder on the support path), commands, debug logging.
   - `.claude/skills/<tool-kebab>/SKILL.md`: frontmatter `name` and `description` (with commands and "Use when..."), module table, commands, globals, formulas, log events, invariants.
   - Root `README.md`: a row in the Tools table, the debug command in Debug Logging, and the skill link.
   - `cad-debug-analyzer`: the log glob row plus a section with the new tool's invariants.
6. **Check:** `python tools/hooks/check_lsp.py <Tool> common` must report 0 problems.
7. **Test:** add `tools/zwcad_test/cases/<tool>.py` (`zwcad-test` skill) and, with Andrew's OK, run it. Then ask Andrew to `APPLOAD` `<Tool>/<Tool>.lsp` and run each command. Then read the newest `<Tool>/logs/*.jsonl` yourself (`cad-debug-analyzer` skill) instead of asking for a paste.
8. **Summarise:** list the files created and anything Andrew still has to do by hand (Startup Suite, toolbar/ribbon buttons). Don't commit unless he asks.
