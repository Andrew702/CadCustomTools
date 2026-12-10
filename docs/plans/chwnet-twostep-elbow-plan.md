# ChwNet Branches: "Twostep" (choose the header line) and tie-ins at header elbows

## Context
When drawing branches with CHWNET > Branches..., the supply pipe always drops to the *nearest*
header line, and a unit outside a 90-degree elbow of a polyline header is handled badly:
it's treated as "past the header end", and with a bent return header the return lands on the
wrong segment or the plan is refused (`no_box` / "return header isn't parallel").
Andrew wants:
1. a sticky **Twostep** mode: pick the unit point, then click the header line to connect to;
   the branch goes at 90 degrees to that line;
2. branches taken **from an elbow**: the header leg is extended through the elbow, the way a
   unit past the header end works today.

## Findings
- **Headers are never edited.** An "extension" is just the first legs of the new branch polyline,
  which ends exactly on the header's end/vertex point; the network joins them by endpoint
  clustering (cn_graph.lsp step 1). A branch ending on an elbow vertex makes that vertex a 3-way
  node. So the header being a polyline is no problem.
- **Pick loop:** `cn-branch-loop` (ChwNet/ChwNet.lsp:400-561).
  - Main prompt: `Terminal point (supply connection)[ (guide on)] [Header/Guide/Cmd/Undo/Done]`.
  - Preview prompt: `[Accept/Flip/Skip]`, then the flow pick.
- **Geometry** (ChwNet/src/cn_branch.lsp):
  - `cn-header-foot` (:201) takes the nearest clamped foot over all segments; on a tie the first
    segment wins.
  - `cn-branch-plan` (:615) gives a straight drop, or hands a clamped foot to `cn-end-plan`
    (:508-609).
  - `cn-end-plan` finds the return end with `cn-header-foot` of a point 1e6 out along `e`
    (:522). That is wrong for a bent return header.
  - Segments come from `cn-ent-segs` (cn_graph.lsp:37).

## Assumptions
- [confirmed] Twostep = pick 1 the unit point, pick 2 a click on the supply header line. The branch
  drops at 90 degrees onto that line, even when another line is nearer.
- [confirmed] If the 90-degree foot falls past that line's end or elbow, the line is extrapolated:
  same routes as the header-end tie-in (ext / ext_legs / ext_guide / ll_guide).
- [confirmed] Return: paired automatically, using the return line parallel to and nearest the
  chosen supply line. Refused with a message when there is none.
- [confirmed] Sticky mode with keyword **Twostep** at the main prompt:
  `[Header/Guide/Twostep/Cmd/Undo/Done]`. While it's on the prompt shows `(twostep)`, and
  Twostep again switches back.
- [confirmed] Elbow tie-in is automatic, like header ends: a unit outside an elbow extends one leg
  through the elbow and tees at the elbow vertex. Flip picks the other leg when both legs could
  work.
- [confirmed] Return at an elbow: extended through the return header's own matching elbow, side by
  side with the supply.
- [proposed] Twostep stays on for the rest of the CHWNET session (global `*cn-twostep*`, not saved in
  the drawing) and starts off in a new session.
- [proposed] The header click must hit one of the picked supply header pieces. Otherwise:
  "That is not the supply header" and pick again. Esc goes back to the main prompt.
- [follows code] cn- namespace, logging through cn-log-event, Undo record / `*cn-pending*` cleanup
  unchanged, commands named in four places (no new command here), zwcad_test cases with the change.

## Delegation
| Task | Owner | Check | Why safe |
|---|---|---|---|
| Geometry: paired return segment, elbow leg choice, Twostep foot | orchestrator | hook + autolisp-reviewer | routing decisions |
| Pick loop: Twostep keyword and the header-line click | orchestrator | hook + autolisp-reviewer | prompt flow, Esc / Undo |
| Tests (chwnet.py), skill, README | orchestrator | hook | low-token mode |

## Changes (ChwNet/src/cn_branch.lsp, ChwNet/ChwNet.lsp)
1. **`cn-seg-foot (p seg)`**: (foot rawFoot unitDir) on one segment. `cn-header-foot` uses it
   (no behaviour change).
2. **`cn-paired-return (sSeg hR)`**: the return segment parallel to sSeg (cross < 0.02) with the
   smallest perpendicular offset from sSeg's line. Returns nil when there is none.
3. **`cn-end-plan` return end**: replace the "1e6 along e" lookup. Take the paired return segment
   of the supply segment whose end was clamped, and use its end on the unit's side (larger x along
   e) as `fR`. This fixes elbows and also bent return headers at plain ends. `cn-end-plan` gets the
   supply segment passed in. Its refusals stay as they are.
4. **Elbow leg choice**: when the clamped supply foot is a vertex shared by two segments (an
   elbow), both legs are candidates; extending either must put the unit on the outside (raw t > 1
   or < 0). Default: the leg giving the shorter drop to the unit. `side` = -1 (Flip) uses the other
   leg; Flip keeps its normal meaning for straight drops.
5. **Twostep in `cn-branch-plan`**: an optional `sSeg` argument. When given, the supply foot is
   `cn-seg-foot p sSeg`, a clamped foot goes to `cn-end-plan` with that segment, and the straight
   case uses `cn-paired-return` instead of the nearest return foot.
6. **Pick loop**: the `Twostep` keyword toggles `*cn-twostep*`. In Twostep mode, after the terminal
   point: `Click the supply header line to connect to:` (`entsel` on a header piece; the segment of
   that entity nearest the click via `cn-ent-segs`). Then the same preview, box, flow, undo and
   logging. `BRANCH_ADDED` (or the existing event) gets `mode` `nearest` / `twostep` and
   `elbow` T/nil.
7. **Docs**: chwnet skill (Branches section: Twostep, elbows, the new return pairing), ChwNet README
   (Branches...), cad-debug-analyzer ChwNet event fields.

## Verification
- `python tools/hooks/check_lsp.py .` reports 0 problems.
- New cases in tools/zwcad_test/cases/chwnet.py, using L-shaped LWPOLYLINE headers (supply and
  return as matching polylines one spacing apart):
  - `branch_elbow_ext`: unit outside the elbow. The supply runs from the elbow vertex along the
    extended leg; the return runs from its own elbow; check the vertices. CHWNET sizing then sees the
    elbow vertex as a 3-way node and the flow reaches the root.
  - `branch_elbow_flip`: Flip extends the other leg.
  - `branch_elbow_return_outside`: the return header on the outer side of the bend gets the paired
    segment (no `not parallel` refusal).
  - `branch_twostep_far_line`: two parallel header runs; Twostep picks the farther line and the
    drop goes to it, not the nearest.
  - `branch_twostep_extrapolate`: the foot is past the chosen line's end, so an ext route is used.
  - `branch_twostep_toggle`: the keyword toggles, and the prompt text shows `(twostep)`.
- The existing chwnet suite still passes (39/39), especially `branch_end_*`. Both runs only after
  asking Andrew.
- Andrew does a manual check on a real CHW plan with L-shaped headers.
