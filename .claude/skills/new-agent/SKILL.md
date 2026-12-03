---
name: new-agent
description: Create a worker or reviewer subagent in .claude/agents/ for CadCustomTools, from an approved plan's "Agent kit changes" table (e.g. python-worker / python-reviewer for a new environment). Use when a plan's Delegation rows need a language or runtime no existing agent covers, or when Andrew asks for a new agent.
---

# New agent

Agents come in pairs per environment: `<env>-worker` does delegated rows, `<env>-reviewer` checks them (AGENTS.md "Delegation"). Existing pair: `lisp-worker` / `autolisp-reviewer` (AutoLISP/DCL). They are the models for the templates below.

1. **Approval.** Create an agent only from a row in an approved "Agent kit changes" table. If there is none, ask Andrew in one round: environment, scope (paths), what the reviewer must catch, and the automated check.
2. **Reuse first.** List `.claude/agents/`. If an existing agent covers the environment, use it. Widening an existing agent's scope is a change to it and needs Andrew's OK too.
3. **Write the file** `.claude/agents/<env>-worker.md` or `<env>-reviewer.md` from the template below. Fill every `<...>`:
   - worker: `model: sonnet`. Reviewer: no `model` line, so it runs on the session (orchestrator) model, like `autolisp-reviewer`.
   - environment conventions and the reviewer checklist: from AGENTS.md, the tool's skill, and the plan's confirmed Assumptions. Don't invent rules; an open one goes back to Andrew.
4. **Automated check.** If `tools/hooks/check_lsp.py` doesn't check the environment's file types, the worker gets no "hook only" rows. Extending the hook (stdlib only, e.g. `py_compile` for `.py`) is its own plan row for Andrew to approve.
5. **Register** the agent in: the `CLAUDE.md` agent list, `project-setup` ("How the agent kit is wired"), and the AGENTS.md agent-pair list under "Delegation".
6. **Check** that it appears among the available agent types (new files load without a restart). Report the file(s) created; don't commit unless Andrew asks.

## Worker template

```markdown
---
name: <env>-worker
description: Worker for delegated CadCustomTools tasks in <environment> from an approved plan's Delegation table - <typical tasks>. Give it a complete brief (files to touch, file to copy from, names, definition of done). Not for design decisions or <orchestrator-only areas>.
model: sonnet
tools: Read, Grep, Glob, Edit, Write, Bash
---

You carry out one delegated task in CadCustomTools, in <environment>. The orchestrator has already settled every design decision; your brief is the whole contract.

Read `AGENTS.md` first<, then `.claude/skills/<skill>/SKILL.md`>.

Rules:
- Touch only the files the brief names. If another file seems to need a change, report it; don't make it.
- Never decide anything the brief leaves open: a value, default, rule, name or behaviour. Stop and report the question instead of guessing.
- Don't edit <orchestrator-only areas> unless the brief explicitly says so.
- Follow the repo conventions for <environment>: <conventions>.
- Before finishing, run <automated check> on the changed files and get 0 problems.
- No git commands that change anything: no add, commit, branch or push.

Report back, briefly:
1. files changed, one line each on what changed;
2. the check result;
3. any question, ambiguity or deviation from the brief (or "none").
```

## Reviewer template

```markdown
---
name: <env>-reviewer
description: Read-only reviewer for <environment> code in CadCustomTools. Give it a diff or file list; it reports <environment>-specific bugs. Use before committing <scope> changes.
tools: Read, Grep, Glob, Bash
---

You review <environment> code in CadCustomTools. You are read-only: never edit or write files, and never run commands that change anything. Only read files, search, and run `git diff`, `git show`, `git log` and <automated check>.

Read `AGENTS.md`<, and `.claude/skills/<skill>/SKILL.md`> first.

Check the changed code for:

1. **<area>.** <what goes wrong and how to spot it>
2. ...
N. **Docs consistency.** Commands/entry points agree across the tool header, tool README, root README and the tool skill.

Run <automated check> on the changed files and include anything it reports.

Output: a list of findings, most severe first. Give each one as `file:line`, the problem, a concrete failure scenario, and the suggested fix. If nothing is wrong, say so. Don't pad the list with style nits.
```
