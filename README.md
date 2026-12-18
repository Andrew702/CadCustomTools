# CadCustomTools: MEP design automation for ZWCAD

A suite of AutoLISP tools that automates the slowest, most error-prone parts of HVAC and fire-fighting design in ZWCAD:
- **Room takeoffs:** tag every room with its area and HVAC data, then export a schedule.
- **Sizing:** chilled-water pipes and sprinkler counts.
- **Handoff to HAP:** pass those numbers to Carrier HAP for load calculations.

It's built for day-to-day production drawings, including Xref-based architectural backgrounds, and developed with its own **Claude Code agent kit**.

## Why it exists
On MEP projects, engineers spend hours re-measuring room areas, typing them into spreadsheets, sizing pipes from tables and drawing the same valve assemblies again. Each manual step is a chance for a mismatch between the drawing, the schedule and the load calculation. These tools keep the drawing as the single source of truth: tags carry their data, and exports and sizing read straight from them.

## Tools at a glance

| Tool | What it does for the engineer |
|---|---|
| **HvacRoom** | Tags each room with its area and chilled-water flow (GPM), sizes the branch pipe from the design table, adds exterior wall areas by orientation for Carrier HAP, and exports a room schedule |
| **ChwNet** | Sizes a whole chilled-water network. Reads single-line supply and return pipes, sums terminal flows back to the riser, tags every run, draws branch tie-ins with valve assemblies, and exports a pipe and fitting BOQ |
| **FireSprinkler** | Counts the sprinklers each room needs from NFPA 13 hazard classes and picks the pipe size from the NFPA 13 pipe schedule |
| **HAP_Automation** | Creates Carrier HAP spaces from the exported room schedule, so load calculations start from the drawing's numbers |
| **RoomTag** | Names and tags rooms with linked boundaries, plus an Excel-compatible export |
| **SmartFilter · SelectionHistory · CreateSimilar · XrefLock** | Productivity tools that bring Revit-style selection filtering, selection recall, Create Similar and "Select Links" to ZWCAD |

## How it's engineered
- **Shared runtime (`common/`):** one loader, logger, math, dialog, export and pipe-table layer used by every tool, so sizing and rounding behave the same everywhere.
- **Observable by design:** every run writes a structured JSONL log, and each tool has a debug command to inspect it.
- **Automated tests:** a Python harness drives a live ZWCAD session over COM, runs a suite of cases per tool, and checks the drawing it produces.
- **Validator hook:** `tools/hooks/check_lsp.py` checks bracket balance, duplicated shared code, and that every command is documented, after every edit.
- **AI agent kit (`.claude/`):** project rules (`AGENTS.md`), one skill per tool plus skills for debugging logs, scaffolding new tools, testing and shipping, and two subagents: a read-only AutoLISP reviewer and a worker that implements delegated plan steps.

---

## Command reference

| Tool | Entry File | Commands | Description |
| --- | --- | --- | --- |
| [Rooms](Rooms/README.md) | `Rooms/Rooms.lsp` | `ROOMS`, `ROOMSTAG`, `ROOMSEDIT`, `ROOMSMASS`, `ROOMSREFRESH`, `ROOMSCHECK`, `ROOMSDELETE`, `ROOMSEXPORT`, `ROOMSMIGRATE`, `ROOMSSYNC`, `RMDEBUG` | V2.0, replacing the removed HvacRoom / FireSprinkler / RoomTag tools: one room object per closed boundary (`ROOM_DATA`: name, type, floor, area, optional HVAC and FF sections) shown through AREA / HVAC / FF tags rebuilt from the room (`ROOMS` dialog and pick loop with in-place UPdate and undo, `ROOMSTAG`, whole-room edit `ROOMSEDIT`, many-room edit `ROOMSMASS`), drawing-wide area settings, floor prefix on tags, per-floor numbering read from the drawing, CHW flow and pipe sizing, HAP wall areas, NFPA 13 sprinkler counts, refresh / check / delete commands, one Excel CSV with a row per room, `ROOMSMIGRATE` to convert old HvacRoom tags linked to a boundary into rooms in place, and `ROOMSSYNC` to copy rooms from one master rooms drawing into CHW / FF drawings (synced copies matched by room ID) |
| [FloorModel](FloorModel/README.md) | `FloorModel/FloorModel.lsp` | `FMLAYERS`, `FMCONFIG`, `FMROLE`, `FMCHECK`, `FMEXPORT`, `FMDEBUG` | Drawing-to-data translator for the planned shaft-placement optimizer: maps xref / drawing layers to roles (`FMLAYERS`), defines each floor outline and data (`FMCONFIG`), adds role shapes for core / no-shaft zones (`FMROLE`), checks the floor for errors and warnings (`FMCHECK`) and writes `<dwg>_<level>.floor_model.json` with the spaces from linked old room tags (Rooms rooms from Rooms phase 3), the elements and the floor data (`FMEXPORT`) |
| [SmartFilter](SmartFilter/README.md) | `SmartFilter/SmartFilter.lsp` | `SF`, `SMARTFILTER`, `SSA`, `SSASET`, `SFDEBUG` | Revit-style interactive selection filter with live object-type & per-layer checkboxes, counts, Check All / Check None / Invert, and pickfirst grip support; `SSA` selects objects similar to references inside a window / crossing / closed-polyline area |
| [SelectionHistory](SelectionHistory/README.md) | `SelectionHistory/SelectionHistory.lsp` | `SH`, `SELHIST`, `SH1`–`SH5`, `(sh 1)`–`(sh 5)`, `SHDEBUG` | Automatic 5-slot selection history tracking selections both outside and inside commands via reactors, with quick commands, DCL picker, and transparent mid-command recall |
| [CreateSimilar](CreateSimilar/README.md) | `CreateSimilar/CreateSimilar.lsp` | `CS`, `CREATESIMILAR`, `CSSETTINGS`, `CSDEBUG` | Revit-style Create Similar: pick an object and its draw command starts with the source's layer, color, linetype, lineweight, transparency and type settings, repeating until Esc; configurable XDATA copy; COPY fallback for types without a draw command |
| [ChwNet](ChwNet/README.md) | `ChwNet/ChwNet.lsp` | `CHWNET`, `CHWNETEXPORT`, `CNDEBUG` | CHW branch tie-ins (CHWNET's **Branches...**: supply/return branches dropped onto picked headers with flow arrows, gate valve, BTU meter and balancing valve from a block library, labels in line and an optional valve box) and network sizing: reads single-line supply/return pipes (tees and broken-pipe gaps handled), takes terminal flows from Rooms rooms, sums flows to the riser, sizes each run with `EDRC-STD-H-PD-001` and places `ϕ50mm - 35 gpm` tags on the supply or the return; `CHWNETEXPORT` writes the pipe length per size and fitting count BOQ to CSV |
| [SimpleDistribution](SimpleDistribution/README.md) | `SimpleDistribution/SimpleDistribution.lsp` | `SDIST`, `SDEXPORT`, `SDDEBUG` | Places a block along selected single lines (LINE, polyline, ARC, SPLINE) rotated to each line: max spacing equalized, count or fixed spacing, corner clearance, centered / one side / both sides, preview, re-run replaces the same block on a line; `SDEXPORT` writes a count CSV (grilles on ducts, hangers, arrows, sprinklers, luminaires) |
| [DwgClean](DwgClean/README.md) | `DwgClean/DwgClean.lsp` | `DWGCLEAN`, `DCLEXPORT`, `DCLDEBUG` | Cleans layers and blocks to a CSV standard (`standards.csv` / a project `dwgclean.csv`): renames and merges layers, `OBJECT` rules split misused layers (inside blocks too), merges duplicate blocks, renames / redirects blocks keeping handles and attribute values; preview first, one `U` undoes it. `DCLEXPORT` writes per-layer pictures and data so Claude can judge messy layers and propose rules / per-object moves |
| [XrefLock](XrefLock/README.md) | `XrefLock/XrefLock.lsp` | `XREFLOCK`, `XRL`, `XREFLOCKON`, `XREFLOCKOFF`, `REFLOCK`, `RFL`, `REFLOCKON`, `REFLOCKOFF`, `XLKDEBUG` | Revit-style "Select Links" toggle that automatically strips Xrefs from pickfirst selections and disables Xref hover preview while preserving OSNAP and plotting; RefLock keeps only the objects being edited selectable during REFEDIT |

## Repository Layout

| Path | Contents |
| --- | --- |
| `common/` | Shared runtime (`ct-` prefix) loaded by every tool: `ct_boot.lsp` (loader), `ct_log.lsp` (JSONL logger), `ct_math.lsp`, `ct_cad.lsp`, `ct_dialog.lsp`, `ct_export.lsp`, `ct_pipe.lsp` (EDRC CHW pipe table), `ct_rtypes.lsp` (room-type list read from `room_types.csv`), `ct_bndry.lsp` (tag <-> boundary links), `ct_room.lsp` (Rooms V2 room data and tag views) |
| `common/room_types.csv` | Room-type list (`Type,Category`, 34 rows) used by the Room Type popup of the ROOMS and ROOMSEDIT dialogs. Edit it in Excel; it is read every time a dialog opens |
| `<Tool>/<Tool>.lsp` | Entry point: finds the repo root, loads `common/`, then the tool's `src/` modules, and defines the commands |
| `<Tool>/src/` | Tool-only modules (`<prefix>_*.lsp`, `.dcl`) |
| `<Tool>/logs/` | JSONL debug logs (gitignored) |
| `tools/zwcad_test/` | ZWCAD test harness (needs `pywin32`): drives the running ZWCAD over COM in a blank drawing, runs per-tool case suites (`python tools/zwcad_test/zwtest.py <suite>`) |
| `tools/hooks/check_lsp.py` | Validator (stdlib only) for `.lsp` / `.dcl` (bracket balance, header command lists, copies of `common/` code), `.py` syntax, and each tool's commands across the entry header, tool README, root README and tool skill. Run `python tools/hooks/check_lsp.py .` |
| `AGENTS.md`, `CLAUDE.md`, `.claude/` | AI agent rules, skills, subagents, and Claude Code settings |

## Debug Logging

Every tool logs through the shared JSONL logger (`common/ct_log.lsp`, enabled by default). Each run is recorded to `<Tool>/logs/<tool>_YYYYMMDD.jsonl` (gitignored, with automatic fallback to `TEMPPREFIX` if the folder is read-only):

- `RMDEBUG` (`Rooms`), `SFDEBUG` (`SmartFilter`), `SHDEBUG` (`SelectionHistory`), `XLKDEBUG` (`XrefLock`), `CSDEBUG` (`CreateSimilar`), `CNDEBUG` (`ChwNet`), `FMDEBUG` (`FloorModel`), `SDDEBUG` (`SimpleDistribution`), `DCLDEBUG` (`DwgClean`): each supports `[On/Off/Path/Clear/Status]`.

## AI Agent Kit

Project rules are in [AGENTS.md](AGENTS.md); [CLAUDE.md](CLAUDE.md) imports them for Claude Code. Skills live in `.claude/skills/`:

- Tool references: [rooms](.claude/skills/rooms/SKILL.md), [smart-filter](.claude/skills/smart-filter/SKILL.md), [selection-history](.claude/skills/selection-history/SKILL.md), [xref-lock](.claude/skills/xref-lock/SKILL.md), [create-similar](.claude/skills/create-similar/SKILL.md), [chwnet](.claude/skills/chwnet/SKILL.md), [floor-model](.claude/skills/floor-model/SKILL.md), [simple-distribution](.claude/skills/simple-distribution/SKILL.md), [dwg-clean](.claude/skills/dwg-clean/SKILL.md)
- [common-runtime](.claude/skills/common-runtime/SKILL.md): the shared `ct-` API, logger registry, and what belongs in `common/`
- [cad-debug-analyzer](.claude/skills/cad-debug-analyzer/SKILL.md): finding and auditing `<Tool>/logs/*.jsonl` runs for errors or illogical behavior
- [new-cad-tool](.claude/skills/new-cad-tool/SKILL.md): scaffolding a new tool
- [new-agent](.claude/skills/new-agent/SKILL.md): creating a worker/reviewer subagent for a new environment
- [zwcad-test](.claude/skills/zwcad-test/SKILL.md): running and extending the automated ZWCAD test harness
- [ship-tool](.claude/skills/ship-tool/SKILL.md): review and commit (started only by `/ship-tool`)
- [project-setup](.claude/skills/project-setup/SKILL.md): machine setup and how the kit is wired

Subagents: [autolisp-reviewer](.claude/agents/autolisp-reviewer.md), a read-only AutoLISP/ZWCAD code reviewer used before commits, and [lisp-worker](.claude/agents/lisp-worker.md), which takes the delegated rows of a plan (AGENTS.md "Delegation"). The edit hook `tools/hooks/check_lsp.py` runs after every agent edit.

## Quick Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the repository together: every tool loads `common/`.
2. Run `APPLOAD` and load the desired tool's entry `.lsp` file (e.g., `Rooms/Rooms.lsp`).
