# CadCustomTools

Collection of custom ZWCAD AutoLISP tools organized by tool subfolder, sharing one runtime in `common/`.

## Tools

| Tool | Entry File | Commands | Description |
| --- | --- | --- | --- |
| [Rooms](Rooms/README.md) | `Rooms/Rooms.lsp` | `ROOMS`, `ROOMSTAG`, `ROOMSEDIT`, `ROOMSREFRESH`, `ROOMSCHECK`, `ROOMSDELETE`, `ROOMSEXPORT`, `RMDEBUG` | V2.0, replacing HvacRoom / FireSprinkler / RoomTag (those stay for now): one room object per closed boundary (`ROOM_DATA`: name, type, area, optional HVAC and FF sections) shown through AREA / HVAC / FF tags rebuilt from the room (`ROOMS` dialog and pick loop with in-place UPdate and undo, `ROOMSTAG`, whole-room edit `ROOMSEDIT`), drawing-wide area settings, numbering read from the drawing, CHW flow and pipe sizing, HAP wall areas, NFPA 13 sprinkler counts, refresh / check / delete commands and one Excel CSV with a row per room |
| [HvacRoom](HvacRoom/README.md) | `HvacRoom/HvacRoom.lsp` | `HVACROOM`, `HVACAPPEND`, `HVACEDIT`, `HVACROOMEXPORT`, `RTDEBUG`; `TAGMIGRATE` (old-drawing tag -> boundary links, load `HvacRoom/TagMigrate.lsp` separately) | Xref-compatible room area tagger with scaling, bias, rounding, Chilled Water Flow (GPM), pipe diameter sizing (`EDRC-STD-H-PD-001`), exterior wall areas by orientation for Carrier HAP, in-place update of existing tags, manual tag editing (`HVACEDIT`), HVAC tags above FireSprinkler room tags (batch append), layer selection, and Excel CSV export |
| [RoomTag](RoomTag/README.md) | `RoomTag/RoomTag.lsp` | `ROOMTAG`, `ROOMTAGEDIT`, `ROOMTAGEXPORT`, `RGDEBUG` | HvacRoom without the HVAC calculations: names rooms and places a name + area tag (area line optional, **Show Area in Label**), links each tag to its room boundary polyline, scaling, bias, rounding, in-place update, manual tag editing (`ROOMTAGEDIT`), layer selection and Excel CSV export. Own XDATA `ROOMAREA_DATA`, so HVAC, FireSprinkler and ChwNet tools ignore its tags |
| [FloorModel](FloorModel/README.md) | `FloorModel/FloorModel.lsp` | `FMLAYERS`, `FMCONFIG`, `FMROLE`, `FMCHECK`, `FMEXPORT`, `FMDEBUG` | Drawing-to-data translator for the planned shaft-placement optimizer: maps xref / drawing layers to roles (`FMLAYERS`), defines each floor outline and data (`FMCONFIG`), adds role shapes for core / no-shaft zones (`FMROLE`), checks the floor for errors and warnings (`FMCHECK`) and writes `<dwg>_<level>.floor_model.json` with the spaces from linked room tags, the elements and the floor data (`FMEXPORT`) |
| [FireSprinkler](FireSprinkler/README.md) | `FireSprinkler/FireSprinkler.lsp` | `FFSPRINKLER`, `FFAPPEND`, `FFEDIT`, `FFEXPORT`, `FFDEBUG`; `FFUNAPPEND` (old-drawing cleanup, load `FireSprinkler/FFUnappend.lsp` separately) | Xref-compatible room area tagger with NFPA 13 hazard presets (`Light`, `Ordinary`, `Extra`, `Custom`), rounded-up sprinkler count, NFPA 13 pipe-schedule pipe size, separate sprinkler tags under HVAC room tags (batch append), layer selection, and Excel CSV export |
| [SmartFilter](SmartFilter/README.md) | `SmartFilter/SmartFilter.lsp` | `SF`, `SMARTFILTER`, `SFDEBUG` | Revit-style interactive selection filter with live object-type & per-layer checkboxes, counts, Check All / Check None / Invert, and pickfirst grip support |
| [SelectionHistory](SelectionHistory/README.md) | `SelectionHistory/SelectionHistory.lsp` | `SH`, `SELHIST`, `SH1`–`SH5`, `(sh 1)`–`(sh 5)`, `SHDEBUG` | Automatic 5-slot selection history tracking selections both outside and inside commands via reactors, with quick commands, DCL picker, and transparent mid-command recall |
| [CreateSimilar](CreateSimilar/README.md) | `CreateSimilar/CreateSimilar.lsp` | `CS`, `CREATESIMILAR`, `CSSETTINGS`, `CSDEBUG` | Revit-style Create Similar: pick an object and its draw command starts with the source's layer, color, linetype, lineweight, transparency and type settings, repeating until Esc; configurable XDATA copy; COPY fallback for types without a draw command |
| [ChwNet](ChwNet/README.md) | `ChwNet/ChwNet.lsp` | `CHWNET`, `CHWNETEXPORT`, `CNDEBUG` | CHW branch tie-ins (CHWNET's **Branches...**: supply/return branches dropped onto picked headers with flow arrows, gate valve, BTU meter and balancing valve from a block library, labels in line and an optional valve box) and network sizing: reads single-line supply/return pipes (tees and broken-pipe gaps handled), takes terminal flows from HvacRoom room tags, sums flows to the riser, sizes each run with `EDRC-STD-H-PD-001` and places `ϕ50mm - 35 gpm` tags on the supply or the return; `CHWNETEXPORT` writes the pipe length per size and fitting count BOQ to CSV |
| [XrefLock](XrefLock/README.md) | `XrefLock/XrefLock.lsp` | `XREFLOCK`, `XRL`, `XREFLOCKON`, `XREFLOCKOFF`, `XLKDEBUG` | Revit-style "Select Links" toggle that automatically strips Xrefs from pickfirst selections and disables Xref hover preview while preserving OSNAP and plotting |

## Repository Layout

| Path | Contents |
| --- | --- |
| `common/` | Shared runtime (`ct-` prefix) loaded by every tool: `ct_boot.lsp` (loader), `ct_log.lsp` (JSONL logger), `ct_math.lsp`, `ct_state.lsp`, `ct_cad.lsp`, `ct_dialog.lsp`, `ct_export.lsp`, `ct_pipe.lsp` (EDRC CHW pipe table), `ct_rtypes.lsp` (room-type list read from `room_types.csv`), `ct_bndry.lsp` (tag <-> boundary links), `ct_room.lsp` (Rooms V2 room data and tag views) |
| `common/room_types.csv` | Room-type list (`Type,Category`, 34 rows) used by the Room Type popup of the HVACROOM, ROOMTAG and FFSPRINKLER dialogs and the HVACEDIT / ROOMTAGEDIT dialogs. Edit it in Excel; it is read every time a dialog opens |
| `<Tool>/<Tool>.lsp` | Entry point: finds the repo root, loads `common/`, then the tool's `src/` modules, and defines the commands |
| `<Tool>/src/` | Tool-only modules (`<prefix>_*.lsp`, `.dcl`) |
| `<Tool>/logs/` | JSONL debug logs (gitignored) |
| `tools/zwcad_test/` | ZWCAD test harness (needs `pywin32`): drives the running ZWCAD over COM in a blank drawing, runs per-tool case suites (`python tools/zwcad_test/zwtest.py <suite>`) |
| `tools/hooks/check_lsp.py` | Validator (stdlib only) for `.lsp` / `.dcl` (bracket balance, header command lists, copies of `common/` code), `.py` syntax, and each tool's commands across the entry header, tool README, root README and tool skill. Run `python tools/hooks/check_lsp.py .` |
| `AGENTS.md`, `CLAUDE.md`, `.claude/` | AI agent rules, skills, subagents, and Claude Code settings |

## Debug Logging

Every tool logs through the shared JSONL logger (`common/ct_log.lsp`, enabled by default). Each run is recorded to `<Tool>/logs/<tool>_YYYYMMDD.jsonl` (gitignored, with automatic fallback to `TEMPPREFIX` if the folder is read-only):

- `RMDEBUG` (`Rooms`), `RTDEBUG` (`HvacRoom`), `RGDEBUG` (`RoomTag`), `FFDEBUG` (`FireSprinkler`), `SFDEBUG` (`SmartFilter`), `SHDEBUG` (`SelectionHistory`), `XLKDEBUG` (`XrefLock`), `CSDEBUG` (`CreateSimilar`), `CNDEBUG` (`ChwNet`), `FMDEBUG` (`FloorModel`): each supports `[On/Off/Path/Clear/Status]`.

## AI Agent Kit

Project rules are in [AGENTS.md](AGENTS.md); [CLAUDE.md](CLAUDE.md) imports them for Claude Code. Skills live in `.claude/skills/`:

- Tool references: [rooms](.claude/skills/rooms/SKILL.md), [hvac-room](.claude/skills/hvac-room/SKILL.md), [room-tag](.claude/skills/room-tag/SKILL.md), [fire-sprinkler](.claude/skills/fire-sprinkler/SKILL.md), [smart-filter](.claude/skills/smart-filter/SKILL.md), [selection-history](.claude/skills/selection-history/SKILL.md), [xref-lock](.claude/skills/xref-lock/SKILL.md), [create-similar](.claude/skills/create-similar/SKILL.md), [chwnet](.claude/skills/chwnet/SKILL.md), [floor-model](.claude/skills/floor-model/SKILL.md)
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
2. Run `APPLOAD` and load the desired tool's entry `.lsp` file (e.g., `HvacRoom/HvacRoom.lsp`).
