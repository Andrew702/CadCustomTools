---
name: xref-lock
description: Technical documentation and debugging reference for the ZWCAD XrefLock AutoLISP tool (XREFLOCK, XRL, XREFLOCKON, XREFLOCKOFF, REFLOCK, RFL, REFLOCKON, REFLOCKOFF, XLKDEBUG). Use when modifying, troubleshooting, or auditing Xref pickfirst filtering, the PREVIEWFILTER bit-2 save/restore logic, RefLock (only the REFEDIT working set selectable, REFSET pause), the XREFLOCK_PICKFIRST_REACTOR / XREFLOCK_REFEDIT_REACTOR, or XrefLock JSONL debug logs.
---

# XrefLock (ZWCAD AutoLISP Tool)

A Revit-style "Select Links" toggle. While **LOCKED**, a pickfirst reactor removes every Xref `INSERT` from the gripped selection, and `PREVIEWFILTER` bit 2 suppresses Xref hover highlighting. OSNAP and plotting are unaffected. It starts **LOCKED** on load.

**RefLock** (own toggle, on by default): while `REFEDIT` is open in the drawing, the same pickfirst reactor drops every object outside the working set.

## Module Architecture (`XrefLock/`)

All symbols use the `xlk-` / `*xlk-*` namespace. Shared code comes from `common/` (see `common-runtime`).

| File | Responsibility |
| --- | --- |
| `XrefLock/XrefLock.lsp` | Entry point and loader. `xlk-resolve-root-dir`, `xlk-load-common`, `xlk-load-modules` (loads `common/`, then `src/xlk_log.lsp`, `xlk_core.lsp`, `xlk_refedit.lsp`, `xlk_reactor.lsp`). Installs reactors on load, then `xlk-ensure-ready`, `xlk-print-status`, `xlk-run-set` / `xlk-re-print-status`, `xlk-re-run-set` (logged runs), and the commands. |
| `XrefLock/src/xlk_log.lsp` | Wrapper over `common/ct_log.lsp` (registers `"XrefLock"`, prefix `xlk`, stem `xreflock`). `xlk-log-previewfilter` reads `PREVIEWFILTER` safely (nil if the sysvar doesn't exist). |
| `XrefLock/src/xlk_core.lsp` | State init (`*xlk-initialized*`, `*xlk-active*`, `*xlk-filtering*`, `*xlk-saved-pf-state*`). Xref detection `xlk-xref-p`: `INSERT` whose block table record has flag 70 bit 4. `xlk-sync-previewfilter`, `xlk-apply-pickfirst`, `xlk-filter-pickfirst` (re-entrancy guarded), `xlk-set-active`. |
| `XrefLock/src/xlk_refedit.lsp` | RefLock. State init (`*xlk-re-initialized*`, `*xlk-re-active*`, `*xlk-re-mark*`, `*xlk-re-mark-cmd*`, `*xlk-re-layer*`, `*xlk-re-layers-before*`, `*xlk-re-paused*`, `*xlk-re-warned*`). `xlk-re-refedit-layers` (all `*-REFEDIT#*` names, skipping `|` Xref-dependent ones), `xlk-re-edit-open-p` (`tblsearch` of the remembered layer), `xlk-re-close` (logs `REFLOCK_CLOSED`, clears). `xlk-re-layer-open-p` (any such layer exists), `xlk-re-handle-above-p` (hex handle compare: longer is larger, then string `>`), `xlk-re-in-working-set-p`, `xlk-re-lock-applies-p`, `xlk-re-filter-pickfirst`, `xlk-re-on-command-start` / `xlk-re-on-command-end`, `xlk-re-clear`, `xlk-re-set-active`, `xlk-re-state-name`. |
| `XrefLock/src/xlk_reactor.lsp` | Reload-safe reactors: `:vlr-miscellaneous-reactor` tagged `"XREFLOCK_PICKFIRST_REACTOR"` on `:vlr-pickfirstModified`, and `:vlr-command-reactor` tagged `"XREFLOCK_REFEDIT_REACTOR"` (willStart / ended / cancelled / failed). `xlk-on-pickfirst-modified` runs the Xref filter, then the RefLock filter, each under `vl-catch-all-apply`; `xlk-reactor-error` logs `REACTOR_ERROR` and resets `*xlk-filtering*`. |

## Commands

- `XREFLOCK` / `XRL`: toggle. `XREFLOCKON` / `XREFLOCKOFF`: set explicitly. All three go through `xlk-run-set` (`'TOGGLE` / `'ON` / `'OFF`).
- `REFLOCK` / `RFL`: toggle RefLock. `REFLOCKON` / `REFLOCKOFF`: set explicitly. All go through `xlk-re-run-set`.
- `XLKDEBUG`: debug logger control `[On/Off/Path/Clear/Status] <Status>`.

## Key Logic

- **Re-entrancy:** `sssetfirst` inside the filter fires `:vlr-pickfirstModified` again. `*xlk-filtering*` is set around `xlk-apply-pickfirst` so the nested call does nothing. Every error path (`*error*` in `xlk-run-set`, the reactor error branch) resets it to nil. A stuck `T` would silently disable filtering.
- **PREVIEWFILTER bit 2:**
  - When locking, the current state is saved once in `*xlk-saved-pf-state*` (`'HAD_BIT` / `'NO_BIT`) and bit 2 is set.
  - When unlocking, bit 2 is cleared only if the saved state is `'NO_BIT` (XrefLock turned it on). The saved state is then reset to nil.
  - Errors from `getvar`/`setvar` are caught, since some ZWCAD builds lack the sysvar.
- **Reload:** `xlk-install-reactors` removes any reactor carrying either tag before creating new ones, so `APPLOAD` never duplicates callbacks. `*xlk-initialized*` keeps `*xlk-active*` and `*xlk-re-initialized*` keeps `*xlk-re-active*` across reloads.

### RefLock (ZWCAD 2024 REFEDIT, probed 2026-12-15 with `tools/zwcad_test/probe_refedit.py`)
- REFEDIT copies the reference's objects into model space as **new entities** (new handles); the block definition is untouched until REFCLOSE. Objects drawn during the edit are new too, and REFCLOSE Save moves them into the block. ZWCAD itself leaves host objects selectable and editable.
- **Mark:** on `:vlr-commandWillStart` of `REFEDIT` / `-REFEDIT`, `*xlk-re-mark*` = handle of `(entlast)` (`"0"` in an empty drawing). Working set = handle above the mark. `*xlk-re-mark-cmd*` becomes `"DONE"` when the command ends with the edit open; a REFEDIT that ends without opening clears the mark.
- **Open test:** the edited INSERT moves to a temporary layer `<layer>-RefEdit0`, deleted on REFCLOSE. At REFEDIT start the existing `*-REFEDIT#*` layers (not `|` ones) are noted in `*xlk-re-layers-before*`; at REFEDIT end the one that is new becomes `*xlk-re-layer*` and the mark becomes `"DONE"` (no new layer = REFEDIT didn't open: state cleared). Afterwards the edit is open while `(tblsearch "LAYER" *xlk-re-layer*)` succeeds, so a stray layer with a RefEdit-like name can't hold the lock on and command ends cost one `tblsearch`. `REFEDITNAME` is not used: it is cleared by REFCLOSE but shared between open drawings (a new drawing showed another drawing's edit).
- **Second REFEDIT** while an edit is open (refused or cancelled): the mark is kept (`REFLOCK_MARK_KEPT`), so the working set isn't lost.
- **Close:** any command end with a `"DONE"` mark whose layer is gone calls `xlk-re-close` (`REFLOCK_CLOSED`, `cmd` = that command); the filter does the same with `cmd` `"PICKFIRST"` if it sees the layer gone first (only when the selection is non-empty). `REFLOCK_NO_MARK` needs a full layer scan, so it is checked only on command names matching `*REF*,*EDIT*,*BLOCK*,*BLK*`.
- **REFSET / -REFSET** at willStart while open: `*xlk-re-paused*` = T until the edit closes.
- The filter shares `*xlk-filtering*` with the Xref filter and runs whether or not XREFLOCK is on. State is tracked even while RefLock is off, so REFLOCKON mid-edit works.
- `(command "_.REFCLOSE" "_S")` from LISP with CMDDIA 0 / EXPERT 5 closes without a dialog; a typed REFCLOSE over COM `SendCommand` hung in the first probe run.

## Debug Log Events (`XrefLock/logs/xreflock_YYYYMMDD.jsonl`)

- `MODULE_LOAD` (`run_id` `xlk-init-*`): `root_dir`, `common_dir`, `ok`.
- `RUN_START`: `pickfirst`, `active`, `previewfilter`, `mode`. `cmd` is `XREFLOCK` / `XREFLOCKON` / `XREFLOCKOFF`.
- `RUN_END`: `outcome`, `elapsed_ms`, `active_before`, `active_after`, `previewfilter_after`, `saved_pf_state`.
- `ERROR`: from `*error*` in `xlk-run-set`.
- Reactor stream (`cmd` `REACTOR`, `run_id` `xlk-reactor-YYYYMMDD`):
  - `PICKFIRST_FILTERED`: `count_before`, `xrefs_removed`, `count_after`. Written only when Xrefs were removed.
  - `REFLOCK_MARK`: `cmd`, `mark`. `REFLOCK_FILTERED`: `count_before`, `dropped`, `count_after`, `mark` (only when objects were dropped). `REFLOCK_PAUSED`: `cmd`, `mark`. `REFLOCK_MARK_KEPT`: `cmd`, `mark`. `REFLOCK_CLOSED`: `cmd` (command name or `PICKFIRST`), `mark`, `layer`, `paused`. `REFLOCK_NO_MARK` (WARN): `cmd`, `ended`.
  - `REACTOR_ERROR`: `callback`, `message`.
- `RUN_START` / `RUN_END` for `REFLOCK` / `REFLOCKON` / `REFLOCKOFF`: start adds `mode`, `reflock`, `refedit` (`open` / `paused` / `closed`); end has `reflock_before`, `reflock_after`, `refedit`, `mark`.

## Invariants to Check When Debugging

- `mode ON` ⇒ `active_after == true`; `mode OFF` ⇒ `false`; `mode TOGGLE` ⇒ `active_after != active_before`.
- Active with a numeric `previewfilter_after` ⇒ bit 2 is set. Inactive ⇒ `saved_pf_state == null`.
- `PICKFIRST_FILTERED`: `count_after == count_before - xrefs_removed`, `xrefs_removed > 0`, and it only occurs while active.
- Any `REACTOR_ERROR` is a bug; the matching `PICKFIRST_FILTERED` won't be written for that event.
- `REFLOCK_FILTERED`: `count_after == count_before - dropped`, `dropped > 0`, and it lies between a `REFLOCK_MARK` and the next `REFLOCK_CLOSED` with no `REFLOCK_PAUSED` in between.
- `REFLOCK_NO_MARK`: REFEDIT was opened by a command other than `REFEDIT` / `-REFEDIT` (its `cmd` names it) or XrefLock was loaded mid-edit; add that command name to `xlk-re-refedit-cmd-p` if it's a real entry point.
