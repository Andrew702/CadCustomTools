# CadCustomTools

ZWCAD AutoLISP tools by Andrew Hany: rooms with area / HVAC / NFPA 13 sprinkler data and tags (`Rooms`, V2.0; it replaced HvacRoom, FireSprinkler and RoomTag), a Revit-style selection filter (`SmartFilter`), selection history (`SelectionHistory`), Xref selection lock (`XrefLock`), a Revit-style Create Similar (`CreateSimilar`), CHW network sizing (`ChwNet`), block distribution along single lines (`SimpleDistribution`), a drawing-to-data translator for the shaft tool (`FloorModel`) and layer / block cleanup to a CSV standard with Claude judging messy layers (`DwgClean`). Setup and how the agent kit is wired: `project-setup` skill. Shared runtime: `common-runtime` skill.

## Decisions go through Andrew
- Don't assume. Anything not settled by the request, the code or this file is asked: dimensions, defaults, hazard class, which elements, scope.
- Confirm design decisions one step at a time before building on them: behaviour, geometry and routing rules, NFPA interpretations, dialog options and defaults, scope, new modules/files.
- Ask in rounds of at most 4 related questions, recommended option first with its reason. Wait for answers before any dependent step.
- Every plan opens with an "Assumptions" list, each item marked confirmed or open. No code while one is open.
- Not asked: what the code or this file already decides (namespaces, loader pattern, logging envelope, existing patterns). Follow it and name it in Assumptions.
- If an answer changes an earlier decision, say what it changes before continuing.

## Delegation (orchestrator / worker)
The agent planning the work is the **orchestrator**. It can hand well-specified pieces to a cheaper **worker** model (which one: `CLAUDE.md` for Claude Code).
- A plan for a new tool or new files has a "Delegation" table right after Assumptions. Optional in other plans. Andrew approves it with the plan.
  ```
  | Task | Owner | Check | Why safe |
  | Loader + log wrapper from SmartFilter | lisp-worker  | hook                     | mechanical copy + rename |
  | <pfx>_calc.lsp area rules             | orchestrator | hook + autolisp-reviewer | geometry decision |
  | README / skill / root README rows     | lisp-worker  | hook                     | no logic; hook checks command lists |
  ```
- Agent coverage: every worker row names an existing worker agent, and every reviewed row an existing reviewer agent. Agents come in pairs per environment, `<env>-worker` / `<env>-reviewer` (AutoLISP/DCL: `lisp-worker` / `autolisp-reviewer`; `lisp-worker` also writes `tools/zwcad_test/cases/*.py`).
- If no agent covers a row's language or runtime, the plan adds an "Agent kit changes" table after Delegation. Andrew approves it with the plan; the agents are created with the `new-agent` skill before anything is delegated to them.
  ```
  | Agent | Kind | Model | Tools | Scope | Automated check |
  | python-worker   | worker   | sonnet  | Read, Grep, Glob, Edit, Write, Bash | <Tool>/**/*.py | hook (py_compile) |
  | python-reviewer | reviewer | session | Read, Grep, Glob, Bash              | read-only      | hook + checklist |
  ```
- "Hook only" rows go only to workers whose file types the edit hook checks. Until the hook covers a new environment's files, all of that worker's output goes through its reviewer.
- Delegate only tasks whose every decision is already confirmed in Assumptions. A worker cannot ask Andrew; it would guess.
- Delegate by risk, not size:
  - **Worker, hook only:** loader block / `<pfx>_log.lsp` copied from SmartFilter with the prefix renamed, other mechanical copies where the brief names every file to read. (Low-token mode: docs, `cad-debug-analyzer` sections and `tools/zwcad_test` suites stay with the orchestrator, because a worker has to re-read the whole tool to write them.)
  - **Worker, then `autolisp-reviewer`:** a `src/` function with a written spec (inputs, outputs, edge cases, locals), a static DCL layout from a sketch.
  - **Orchestrator only:** design, geometry/routing and NFPA logic, anything in `common/`, reactors, `*error*` handlers, wiring modules together, the final diff review.
- "Without revision" means the orchestrator doesn't re-read it. The edit hook still checks every file type it covers, and before commit the environment's reviewer (`autolisp-reviewer` for AutoLISP/DCL) reviews the whole diff.
- One file, one writer: two workers never edit the same file at once.
- The brief is the contract: files to touch, the file to copy from, names/prefix, and what done means (e.g. hook reports 0 problems). Nothing else is assumed known.
- If a worker reports a question or an ambiguity, the orchestrator takes it to Andrew; it does not let the worker pick.

## Git
- Always work on `main`. Don't create branches.
- Commit only when Andrew asks. Stage specific paths, never `git add -A` blindly.
- Never push and never create pull requests: the shell has no internet access. Stop at a local commit.

## Runtime
- ZWCAD AutoLISP / Visual LISP (`vl-load-com`), DCL dialogs. No external dependencies.
- `tools/` is CPython 3 dev tooling; it never runs in ZWCAD: the edit hook (stdlib only) and the `zwcad_test` harness (needs `pywin32`).
- The edit hook (`tools/hooks/check_lsp.py`) checks every edited `.lsp` / `.dcl` (bracket balance, closed strings/comments, entry-file `Commands:` header, copies of `common/` functions) and `.py` (syntax). After an edit to a tool's `.lsp`, its README, its skill or the root README, it also checks that every command is named in all four places. Fix what it reports. Run it over the repo with `python tools/hooks/check_lsp.py .`

## Layout
- `common/ct_*.lsp`: shared runtime (`ct-` prefix) loaded by every tool: JSONL logger, number/area math, layer/area/preview CAD helpers, CSV/sort, counters, dialog list helpers. See the `common-runtime` skill.
- `<Tool>/<Tool>.lsp`: entry point. Holds the inline bootstrap (finds the repo root, loads `common/` then `src/`), the commands, and a header whose `Commands:` line lists every `(defun c:...)`.
- `<Tool>/src/<pfx>_*.lsp|.dcl`: tool-only modules. `<pfx>_log.lsp` is a thin wrapper over `ct-log-*`.
- `<Tool>/logs/`: JSONL debug logs (gitignored).
- `<Tool>/README.md`: user docs. `.claude/skills/<tool>/SKILL.md`: agent docs.

## Conventions
- Every tool owns a prefix namespace for functions and globals: `rm-` Rooms, `sf-` SmartFilter, `sh-` SelectionHistory, `xlk-` XrefLock, `cs-` CreateSimilar, `cn-` ChwNet, `fm-` FloorModel, `sd-` SimpleDistribution, `dcl-` DwgClean, `ct-` common. Globals are `*pfx-name*`.
- Code used by two or more tools goes in `common/`, never copied into a tool. `common/` functions take tool state as arguments; they never read a tool's `*pfx-*` globals.
- Declare every local in the `defun` `/ ...` list. Every command has an `*error*` handler that restores sysvars and closes its log run.
- New or renamed commands are updated in four places: the entry-file header, the tool README, the root README table and the tool skill.
- New log events follow the JSONL envelope in the `cad-debug-analyzer` skill; add their invariants there.

## Testing
Andrew tests in ZWCAD:
- The `CadCustomTools` root folder is on the Support File Search Path; Andrew `APPLOAD`s `<Tool>/<Tool>.lsp`. After any edit he reloads that file (and every other loaded tool after a `common/` change).
- Automated tests: `tools/zwcad_test/` drives the running ZWCAD over COM in a new blank drawing (`zwcad-test` skill). Ask Andrew before each run.
- Every change that adds or changes tool behaviour writes or extends `tools/zwcad_test/cases/<suite>.py` (and the `zwcad-test` skill's Suites row) as a normal plan step, never "optional": each plan's Delegation/Changes list has a "Test cases" row. If a path can't be driven (dialog first, inline loop), the plan says so and tests the nearest function instead.
- Every tool writes JSONL logs to `<Tool>/logs/` (debug commands `RMDEBUG`, `SFDEBUG`, `SHDEBUG`, `XLKDEBUG`, `CSDEBUG`, `CNDEBUG`, `FMDEBUG`, `SDDEBUG`, `DCLDEBUG`). Read the newest log yourself with the `cad-debug-analyzer` skill instead of asking Andrew to paste it.
