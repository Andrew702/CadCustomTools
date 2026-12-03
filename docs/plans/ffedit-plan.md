# FFEDIT — edit a sprinkler tag (plan)

Status: built 2026-12-03; pre-commit autolisp-reviewer findings fixed 2026-12-03 (extra-text fallback, hand-typed count opens with Recompute off, raw text in the rename); not tested in ZWCAD.

## Assumptions
1. **Confirmed:** new command `FFEDIT` in FireSprinkler, modelled on `HVACEDIT`. It loops "Select sprinkler tag to edit <Done>", opens one dialog per tag, and rewrites the tag in place. Each tag's edit is one undo mark, so `U` reverts the last edit.
2. **Confirmed:** the dialog shows the linked boundary. `ct-bndry-edit-begin` highlights it while the dialog is open, and a status line reads "Boundary: linked (highlighted, area … m2)" or "Boundary: none - run TAGMIGRATE or re-tag the room".
3. **Confirmed:** editable room fields are the name, the type (popup from `common/room_types.csv`, off-list types shown as `<type> (not on list)`) and the area in m2.
4. **Confirmed:** hazard works as in FFSPRINKLER. Light / Ordinary / Extra set coverage to 18.6 / 12.1 / 9.3 m2 and lock it; Custom unlocks the coverage box and the pipe-schedule popup.
5. **Confirmed:** a "Recompute count from area / coverage" toggle, on by default (it remembers its last state). Changed 2026-12-03 with Andrew: a tag whose stored count isn't ceil(area / coverage) opens with it off, without changing the remembered state.
   - On: count = `ff-calc-sprinklers`.
   - Off: the count box is editable (integer ≥ 1).
   - In both cases the pipe size follows the count on the schedule (`ff-calc-pipe-size`) and can still be picked by hand. The unit is mm or inch, as stored on the tag.
6. **Confirmed:** after OK, if the name changed and the room's boundary has an HVAC (`ROOMTAG_DATA`) or RoomTag (`ROOMAREA_DATA`) tag, FFEDIT asks "Rename the HVAC / room tag of this room too? [Yes/No]".
7. **Confirmed (2026-12-03):** how that rename is done: a new `common/ct_bndry.lsp` function `ct-bndry-rename-tag (tag appName oldName newName)`. It rewrites the first `1000` item of the app (the room name in all three apps) and replaces the leading `oldName` in the MTEXT text. It doesn't touch the other tool's counter or its other values. If the text doesn't start with `oldName`, only the XDATA changes and a warning is printed.
8. **Follows the code (not asked):**
   - Prefix `ff-`; new modules `FireSprinkler/src/ff_edit.lsp` and `ff_edit.dcl`, loaded by the entry file's module list.
   - Label from `ff-format-label`, kept with its stored Multi-line form.
   - XDATA from `ff-build-xdata-app`; rewrite with `ct-update-tag` and the rollback pattern from `rt-update-room-tag`.
   - Logging: event `TAG_EDITED` (fields as for HVACEDIT, plus `hazard`, `cov_area`, `sprinklers`, `recompute`, `renamed_sibling`), with invariants added to `cad-debug-analyzer`.
   - `*error*` unloads the dialog, unhighlights the boundary, closes the undo mark and closes the log run.
   - Command named in four places: the entry header, FireSprinkler/README.md, the root README and the fire-sprinkler skill.
9. **Coordination:** another session is editing `common/ct_bndry.lsp`, `common/ct_cad.lsp` and `HvacRoom/TagMigrate.lsp` (TAGMIGRATE merge and the 2% outline match). Item 7 touches `ct_bndry.lsp`, so it waits until that work is committed.

## Delegation
| Task | Owner | Check | Why safe |
|---|---|---|---|
| `ff_edit.dcl` layout from `rt_edit.dcl` (fields above) | lisp-worker | hook + autolisp-reviewer | static layout from a sketch |
| `ff_edit.lsp` dialog read/sync/accept, `ff-edit-tag`, rollback | orchestrator | hook + autolisp-reviewer | recompute and override logic, rollback |
| `c:FFEDIT` + `*error*` in FireSprinkler.lsp | orchestrator | hook + autolisp-reviewer | `*error*` handler |
| `ct-bndry-rename-tag` in common/ (after item 7 is confirmed) | orchestrator | hook + autolisp-reviewer | common/ |
| README, skill, root README, analyzer invariants | lisp-worker | hook | no logic; hook checks command lists |

## Test
Andrew in ZWCAD:
- edit a tag at each hazard;
- try a Custom coverage, a fixed count and a hand-picked pipe;
- rename with the HVAC rename offer;
- try `U`, Esc in the dialog, and a tag with no boundary.

Then I read the FireSprinkler log.
