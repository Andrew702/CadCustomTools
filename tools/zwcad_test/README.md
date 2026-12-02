# ZWCAD test harness

Automated tests that drive the **running ZWCAD 2024** over COM (CPython 3 + `pywin32`, Windows).

```
python tools/zwcad_test/zwtest.py createsimilar            # run a suite
python tools/zwcad_test/zwtest.py createsimilar --list     # list its cases
python tools/zwcad_test/zwtest.py createsimilar --case line_general --case bylayer
```

## What a run does

1. Attaches to the running ZWCAD and opens a **new blank drawing**. Your open drawings are not touched.
2. Loads `zwt.lsp` (test helpers, `zwt-` namespace) and the tool's entry `.lsp` into that drawing.
3. For each case:
   1. Empties the drawing and builds the fixture (the source object).
   2. Types the case's input at the command line.
   3. Dumps the source, the new objects, the sysvars before and after, and the layer locks to JSON.
   4. Compares them to the case's `expect`.
   5. Checks the tool's JSONL log for the case's run.
4. Restores any `getenv` settings the suite changed (for example `CS_XDATA_MODE`).
5. Closes the test drawing **without saving** and switches back to the drawing that was active.

Don't type in ZWCAD while a run is going. ZWCAD is busy for about a minute.

`SendCommand` blocks while a command waits for input, so it runs on a worker thread. The driver waits for a done-file. If a case runs over its timeout (default 30 s), the driver presses ESC through its own COM connection and marks the case ERROR.

Output: a `PASS` / `FAIL` / `ERROR` line per case, and `out/<suite>-<timestamp>.json` (gitignored) holding every dump and failure. The exit code is 1 if any case didn't pass.

## Files

| File | Contents |
| --- | --- |
| `zwtest.py` | Driver: COM session, worker-thread `SendCommand`, comparison, log tail, report |
| `zwt.lsp` | ZWCAD-side helpers: `zwt-reset`, `zwt-layer`, `zwt-ltype-dash`, `zwt-set`, `zwt-src-last`, `zwt-snap`, `zwt-mark`, `zwt-dump`, `zwt-env-write` |
| `cases/<suite>.py` | One suite per tool |

## Writing a suite

A suite module defines:
- `TOOL_DIR`, `ENTRY`, `ROOT_VAR` (the tool's `*pfx-root-dir*`, preset so the loader never asks for a path);
- `LOG_STEM`, `ENV_KEYS` / `ENV_DEFAULTS`, `COMMON_SETUP` (LISP lines run before every case);
- `CASES`, a list of `{id, doc, setup, input, expect, log?, timeout?}`;
- optional `check_log(case, events)`, which returns a list of failure strings;
- optional `check_dump(case, dump)`, for checks the `expect` keys can't express (for example the text of each new object); it also returns failure strings.

Rules for cases:
- The last entity the setup makes is the source.
- `input` is typed at the command line, with `\n` for Enter and `\x1b` for ESC. Avoid spaces outside LISP expressions, because ZWCAD treats a space as Enter.
- Pick objects with a typed point that lies on them. The view is zoomed to extents before `input` runs.

`expect` keys:

| Key | Checks |
| --- | --- |
| `new_count` | number of new objects |
| `new_type` | type of every new object |
| `same_as_source` | DXF groups that must equal the source's |
| `new_groups` | `{group: allowed values}`; `None` means the group is absent |
| `xdata_apps` | XDATA app names on every new object |
| `layers_locked` | `{layer: bool}` |
| `sysvars_restored` | default `True` |
