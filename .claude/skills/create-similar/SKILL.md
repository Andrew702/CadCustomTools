---
name: create-similar
description: Technical documentation and debugging reference for the ZWCAD CreateSimilar AutoLISP tool (CS, CREATESIMILAR, CSSETTINGS, CSDEBUG), a Revit-style Create Similar. Use when modifying, troubleshooting, or auditing type-to-command mapping, sysvar preset/restore, post-apply of properties/XDATA to new objects, the COPY fallback, or CreateSimilar JSONL debug logs.
---

# CreateSimilar (ZWCAD AutoLISP Tool)

Revit-style Create Similar: pick a source object, its draw command starts with the source's settings, and each new object is made to match the source. ZWCAD 2024 has no native `ADDSELECTED`.

## Decisions (confirmed by Andrew)

- Copy general props (layer, color incl. true color, linetype, ltscale, lineweight, transparency) + type props.
- XDATA by `CSSETTINGS` mode `None` (default) / `ThirdParty` (skip `ROOMTAG_DATA`, `FFSPRINKLER_DATA`) / `All`, stored with `setenv "CS_XDATA_MODE"`.
- Blocks/text (phase 2): rotation and scale from the source, user picks only the point; text and attribute content start empty.
- Unsupported types → `COPY` of the source. Placement repeats until Esc / a pass that creates nothing.
- One undo group per pass (`ct-undo-begin`/`ct-undo-end`).
- Phases: 1 curves (done), 2 TEXT/MTEXT/INSERT, 3 dimensions/LEADER/MULTILEADER, 4 HATCH/TABLE/WIPEOUT. Planned types use the COPY fallback with `reason` `"planned"` until their phase lands.

## Module Architecture (`CreateSimilar/`, `cs-` namespace)

| File | Responsibility |
| --- | --- |
| `CreateSimilar.lsp` | Loader (`cs-load-modules`, marker `src/cs_map.lsp`), `cs-pick-source` (single pickfirst or `entsel`, clears pickfirst), `cs-unlock-layer`, `cs-run-pass`, `cs-finish-pass`, `cs-cleanup`, `cs-run`, `cs-settings-run`, commands. |
| `src/cs_log.lsp` | Logger wrapper; `RUN_START` env `pickfirst`, `clayer`, `cecolor`, `xdata_mode`. |
| `src/cs_settings.lsp` | `*cs-own-xdata-apps*`, `cs-get-xdata-mode`, `cs-set-xdata-mode`, `cs-settings-prompt`. |
| `src/cs_sysvar.lsp` | `*cs-sysvars*`, `cs-sysvar-save/restore/set`, `cs-cecolor-values` (`RGB:r,g,b` then ACI), `cs-transparency-value` (DXF 440), `cs-general-presets`, `cs-sysvar-apply-presets`. |
| `src/cs_map.lsp` | `cs-map-source` → spec alist (`kind` `command`/`copy`, `label`, `cmd`, `presets`, `props`, `reason`), `*cs-planned-types*`, `cs-xref-insert-p`. |
| `src/cs_apply.lsp` | `cs-new-ents` (entnext from marker, skips VERTEX/SEQEND/ATTRIB), `cs-copy-props` (applied/skipped/failed), `cs-copy-transparency-dxf`, `cs-copy-xdata`, `cs-strip-xdata` (COPY fallback; `None` keeps only `ACAD`), `cs-apply-pass`. |

## Run flow (`cs-run`)

1. Save `*cs-sysvars*`, `CMDECHO` 0, pick source, map it, unlock the source layer if locked.
2. `command` spec: preset general + type sysvars (`CS_PRESET`). `copy` spec: `CS_FALLBACK_COPY`.
3. `CMDECHO` 1; loop: `ct-undo-begin`, marker `entlast`, `vl-catch-all-apply 'cs-run-pass`, then `cs-finish-pass` (post-apply, `ct-undo-end`, `CS_CREATE`, `CS_APPLY`). Stop on cancel/error or a pass with 0 entities.
4. `cs-cleanup`: close undo, restore sysvars, relock layer. `*error*` does the same and finishes an interrupted pass.

## Type map (phase 1)

LINE/ARC/CIRCLE/POINT → same command (THICKNESS, `Thickness`). ELLIPSE, SPLINE, XLINE, RAY → same command. LWPOLYLINE → `PLINE` (PLINEWID from 43, PLINEGEN from 70 bit 128, THICKNESS; props `ConstantWidth Elevation Thickness LinetypeGeneration`). POLYLINE: bit 8 → `3DPOLY`; bits 16/64 (mesh) → COPY; else `PLINE`. Xref INSERT → COPY `xref`. Others → COPY `unsupported`.

## Debug Log Events (`CreateSimilar/logs/createsimilar_YYYYMMDD.jsonl`)

- `MODULE_LOAD`: `root_dir`, `common_dir`, `ok`
- `RUN_START` (`pickfirst`, `clayer`, `cecolor`, `xdata_mode`) / `RUN_END` (`outcome` `done`/`no_objects`/`no_selection`/`cancelled`/`saved`, `kind`, `passes`, `created_count`, `clayer_after`) / `ERROR`
- `CS_SOURCE`: `handle`, `type`, `label`, `kind`, `cmd`, `source`, `layer`, `layer_locked`, `xdata_mode`
- `CS_PRESET` (WARN if any failed): `set`, `failed`
- `CS_FALLBACK_COPY`: `handle`, `label`, `reason` (`planned`/`unsupported`/`xref`/`mesh`)
- `CS_CREATE`: `pass`, `count`, `handles`, `cancelled`, `error`
- `CS_APPLY` (WARN if any failed): `pass`, `kind`, `count`, `applied`, `skipped`, `failed`, `xdata_apps`
- `CS_SETTINGS`: `xdata_mode_before`, `xdata_mode_after`

## Invariants

- `RUN_END.clayer_after == RUN_START.clayer` (sysvars restored).
- Per pass: `CS_APPLY.count == CS_CREATE.count == len(CS_CREATE.handles)`; `CS_APPLY` absent when `count == 0`.
- `RUN_END.created_count == sum(CS_CREATE.count)`; `passes == number of CS_CREATE events`.
- Only the last `CS_CREATE` of a run may have `count == 0` or `cancelled == true`.
- `xdata_mode == "None"` and `kind == "command"` → `xdata_apps` empty. `kind == "copy"`: `xdata_apps` lists removed apps; never `ACAD` under `None`, only own apps under `ThirdParty`, empty under `All`.
- `ThirdParty` never lists `ROOMTAG_DATA` / `FFSPRINKLER_DATA` as copied.
- `Elevation` in `CS_APPLY.skipped` for a polyline: the new object's normal (DXF 210) differs from the source's (drawn in another UCS), so the OCS elevation was not copied. `EntityTransparency(dxf)` in `applied`/`failed`: ZWCAD has no `EntityTransparency` property and the DXF 440 fallback was used.
- CMDACTIVE loops test bit 1 only (`logand 1`), so CS works inside scripts.
- `CS_PRESET.failed` non-empty: that sysvar is unknown to ZWCAD or refused the value (e.g. `CETRANSPARENCY`, `RGB:` CECOLOR); post-apply still fixes the object, check `CS_APPLY.failed`.
