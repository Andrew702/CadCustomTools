# CadCustomTools — XrefLock (ZWCAD)

Revit-style **Select Links** toggle for ZWCAD. Automatically prevents external references (Xrefs) from being selected via click or crossing window and disables Xref hover highlighting, while keeping **OSNAP** and **plotting** fully intact.

It also has **RefLock**: while you edit a block or Xref in place (`REFEDIT`), only the objects being edited can be selected. ZWCAD itself only fades the other objects (`XFADECTL`) and leaves them selectable.

## Structure

- `XrefLock.lsp` — Entry point, module loader (loads `common/` first), auto-start reactor setup, and commands (`XREFLOCK`, `XRL`, `XREFLOCKON`, `XREFLOCKOFF`, `REFLOCK`, `RFL`, `REFLOCKON`, `REFLOCKOFF`, `XLKDEBUG`)
- `src/xlk_log.lsp` — Thin wrapper over the shared JSONL logger (`common/ct_log.lsp`)
- `src/xlk_core.lsp` — Xref detection (`INSERT` block table flag bit 4), pickfirst selection filtering with re-entrancy guard, and `PREVIEWFILTER` bit 2 synchronization
- `src/xlk_refedit.lsp` — RefLock: REFEDIT detection (start mark + temporary `*-RefEdit#` layer), working-set test, pickfirst filtering, REFSET pause
- `src/xlk_reactor.lsp` — Reload-safe Visual LISP reactors (`vlr-miscellaneous-reactor` on `:vlr-pickfirstModified`, `vlr-command-reactor` for REFEDIT / REFSET / REFCLOSE)

## Setup in ZWCAD

1. Add the `CadCustomTools` root folder to ZWCAD's **Support File Search Path** (`OPTIONS` → **Files** → **Support File Search Path**). Keep the whole repository together: every tool loads shared code from `CadCustomTools/common/`, so a tool folder copied on its own will not load.
2. Run `APPLOAD` and load `XrefLock.lsp` (recommended: add it to your **Startup Suite** so Xref protection starts automatically in every drawing).
   - If you load `XrefLock.lsp` without adding the folder to Support File Search Path, it will prompt once to locate `XrefLock.lsp` so it can load `src/*`.

## Commands

| Command | Description |
| --- | --- |
| `XREFLOCK` / `XRL` | Toggles Xref selection lock between **LOCKED** (unselectable) and **UNLOCKED** (selectable). |
| `XREFLOCKON` | Explicitly enables Xref lock (useful for toolbars, ribbons, or scripts). |
| `XREFLOCKOFF` | Explicitly disables Xref lock so Xrefs can be selected normally. |
| `REFLOCK` / `RFL` | Toggles RefLock: **ON** means that during `REFEDIT` only the objects being edited can be selected. |
| `REFLOCKON` | Turns RefLock on. |
| `REFLOCKOFF` | Turns RefLock off, so every object can be selected during `REFEDIT`. |
| `XLKDEBUG` | Debug logger control `[On/Off/Path/Clear/Status]`. |

## Behavior & Notes

- **Enabled by default on load:** Loading `XrefLock.lsp` installs the background reactor and starts in **LOCKED** mode immediately.
- **Instant pickfirst filtering:** Clicking an Xref or dragging a crossing window over it automatically drops all Attached and Overlay Xrefs from the selection while keeping your own drawing geometry selected.
- **Automatic hover-preview suppression (`PREVIEWFILTER`):** When locked, XrefLock ensures bit `2` (*Exclude objects in xrefs*) is set on `PREVIEWFILTER` so hovering over Xref geometry does not highlight or lag your cursor. When unlocked, it restores bit `2` only if XrefLock turned it on.
- **OSNAP & plotting stay intact:** Unlike non-plotting `DEFPOINTS` workarounds, Xrefs remain on their normal plotting layers and remain fully snappable.
- **Recommended companion settings (optional):**
  - Lock the Xref's layer (e.g., `00-XREF`) so mid-command edits (`MOVE`, `ERASE`, `ROTATE`) also ignore it.
  - Set `SELECTIONCYCLING` to `0` (`Ctrl+W`) to avoid overlap popups when drawing over Xref lines.
  - Set `XDWGFADECTL` (e.g., `60`–`75`) to visually fade Xrefs into the background.
- **Reload-safe:** Re-running `APPLOAD` on `XrefLock.lsp` cleanly replaces the existing tagged reactors without duplicating callbacks.

### RefLock (REFEDIT)

- **On by default**, independent of `XREFLOCK`. It does nothing outside `REFEDIT`.
- **What stays selectable:** the objects of the reference you are editing and anything you draw during the edit (`REFCLOSE` Save adds those to the block). Anything else you click or window is dropped from the selection, with a note on the command line: `RefLock: N object(s) outside the edited reference dropped.`
- **Blocks and Xrefs:** works the same for both.
- **How it knows:** when `REFEDIT` starts it notes the last object in the drawing; `REFEDIT` copies the reference's objects in as new objects, so the working set is everything created after that. The edit counts as open while the temporary layer ZWCAD made for it (`<layer>-RefEdit0`) exists, so closing it any way (Save, Discard, Undo) turns the lock off.
- **`REFSET`:** adding or removing objects changes the working set in a way RefLock can't see, so after a `REFSET` it pauses until the edit closes and says so.
- **Load during an edit:** if `XrefLock.lsp` is loaded while `REFEDIT` is already open, RefLock has no start mark and stays inactive until the next `REFEDIT`.

## Debug Logging

Every command run and every Xref the reactor strips is written to `XrefLock/logs/xreflock_YYYYMMDD.jsonl` (gitignored; falls back to `TEMPPREFIX` if the folder is read-only). Logging is on by default; use `XLKDEBUG` to turn it off, show the path, or clear old files.

- `RUN_START` / `RUN_END`: `mode` (`TOGGLE`/`ON`/`OFF`), `active_before` / `active_after`, `PREVIEWFILTER` before and after, and the saved `PREVIEWFILTER` state.
- `PICKFIRST_FILTERED` (reactor stream, `cmd` = `REACTOR`): written only when Xrefs were removed from a selection.
- `REFLOCK_MARK`, `REFLOCK_MARK_KEPT`, `REFLOCK_FILTERED`, `REFLOCK_PAUSED`, `REFLOCK_CLOSED`, `REFLOCK_NO_MARK` (reactor stream): RefLock's start mark, a second REFEDIT during an open edit (mark kept), dropped objects, REFSET pause, edit closed, and an edit open with no mark.
- `REACTOR_ERROR`: an error inside the pickfirst or command reactor (`callback` names which), which used to be swallowed silently.

## Known CAD / AutoLISP Limitations

- **Mid-command `Select objects:` prompts:** AutoLISP's `:vlr-pickfirstModified` reactor operates on outside-command (pickfirst / grip) selections. If you start a command first (verb-noun) and drag a crossing window at a `Select objects:` prompt, CAD may still highlight the Xref inside that prompt; placing the Xref on a **locked layer** prevents any modification commands from affecting it. The same applies to RefLock: it filters selections made before a command, not the `Select objects:` prompt of a command you started first.
