---
name: xref-lock
description: Technical documentation and debugging reference for the ZWCAD XrefLock AutoLISP tool (XREFLOCK, XRL, XREFLOCKON, XREFLOCKOFF, XLKDEBUG). Use when modifying, troubleshooting, or auditing Xref pickfirst filtering, the PREVIEWFILTER bit-2 save/restore logic, the XREFLOCK_PICKFIRST_REACTOR, or XrefLock JSONL debug logs.
---

# XrefLock (ZWCAD AutoLISP Tool)

A Revit-style "Select Links" toggle. While **LOCKED**, a pickfirst reactor removes every Xref `INSERT` from the gripped selection, and `PREVIEWFILTER` bit 2 suppresses Xref hover highlighting. OSNAP and plotting are unaffected. It starts **LOCKED** on load.

## Module Architecture (`XrefLock/`)

All symbols use the `xlk-` / `*xlk-*` namespace. Shared code comes from `common/` (see `common-runtime`).

| File | Responsibility |
| --- | --- |
| `XrefLock/XrefLock.lsp` | Entry point and loader. `xlk-resolve-root-dir`, `xlk-load-common`, `xlk-load-modules` (loads `common/`, then `src/xlk_log.lsp`, `xlk_core.lsp`, `xlk_reactor.lsp`). Installs reactors on load, then `xlk-ensure-ready`, `xlk-print-status`, `xlk-run-set` (logged runs), and the commands. |
| `XrefLock/src/xlk_log.lsp` | Wrapper over `common/ct_log.lsp` (registers `"XrefLock"`, prefix `xlk`, stem `xreflock`). `xlk-log-previewfilter` reads `PREVIEWFILTER` safely (nil if the sysvar doesn't exist). |
| `XrefLock/src/xlk_core.lsp` | State init (`*xlk-initialized*`, `*xlk-active*`, `*xlk-filtering*`, `*xlk-saved-pf-state*`). Xref detection `xlk-xref-p`: `INSERT` whose block table record has flag 70 bit 4. `xlk-sync-previewfilter`, `xlk-apply-pickfirst`, `xlk-filter-pickfirst` (re-entrancy guarded), `xlk-set-active`. |
| `XrefLock/src/xlk_reactor.lsp` | Reload-safe `:vlr-miscellaneous-reactor` tagged `"XREFLOCK_PICKFIRST_REACTOR"` on `:vlr-pickfirstModified`. The callback `xlk-on-pickfirst-modified` runs the filter under `vl-catch-all-apply` and logs `REACTOR_ERROR` on failure. |

## Commands

- `XREFLOCK` / `XRL`: toggle. `XREFLOCKON` / `XREFLOCKOFF`: set explicitly. All three go through `xlk-run-set` (`'TOGGLE` / `'ON` / `'OFF`).
- `XLKDEBUG`: debug logger control `[On/Off/Path/Clear/Status] <Status>`.

## Key Logic

- **Re-entrancy:** `sssetfirst` inside the filter fires `:vlr-pickfirstModified` again. `*xlk-filtering*` is set around `xlk-apply-pickfirst` so the nested call does nothing. Every error path (`*error*` in `xlk-run-set`, the reactor error branch) resets it to nil. A stuck `T` would silently disable filtering.
- **PREVIEWFILTER bit 2:**
  - When locking, the current state is saved once in `*xlk-saved-pf-state*` (`'HAD_BIT` / `'NO_BIT`) and bit 2 is set.
  - When unlocking, bit 2 is cleared only if the saved state is `'NO_BIT` (XrefLock turned it on). The saved state is then reset to nil.
  - Errors from `getvar`/`setvar` are caught, since some ZWCAD builds lack the sysvar.
- **Reload:** `xlk-install-reactors` removes any reactor carrying the tag before creating a new one, so `APPLOAD` never duplicates callbacks. `*xlk-initialized*` keeps `*xlk-active*` across reloads.

## Debug Log Events (`XrefLock/logs/xreflock_YYYYMMDD.jsonl`)

- `MODULE_LOAD` (`run_id` `xlk-init-*`): `root_dir`, `common_dir`, `ok`.
- `RUN_START`: `pickfirst`, `active`, `previewfilter`, `mode`. `cmd` is `XREFLOCK` / `XREFLOCKON` / `XREFLOCKOFF`.
- `RUN_END`: `outcome`, `elapsed_ms`, `active_before`, `active_after`, `previewfilter_after`, `saved_pf_state`.
- `ERROR`: from `*error*` in `xlk-run-set`.
- Reactor stream (`cmd` `REACTOR`, `run_id` `xlk-reactor-YYYYMMDD`):
  - `PICKFIRST_FILTERED`: `count_before`, `xrefs_removed`, `count_after`. Written only when Xrefs were removed.
  - `REACTOR_ERROR`: `callback`, `message`.

## Invariants to Check When Debugging

- `mode ON` ⇒ `active_after == true`; `mode OFF` ⇒ `false`; `mode TOGGLE` ⇒ `active_after != active_before`.
- Active with a numeric `previewfilter_after` ⇒ bit 2 is set. Inactive ⇒ `saved_pf_state == null`.
- `PICKFIRST_FILTERED`: `count_after == count_before - xrefs_removed`, `xrefs_removed > 0`, and it only occurs while active.
- Any `REACTOR_ERROR` is a bug; the matching `PICKFIRST_FILTERED` won't be written for that event.
