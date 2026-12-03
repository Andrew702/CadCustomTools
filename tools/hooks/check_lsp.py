"""PostToolUse hook: validate edited CadCustomTools files.

Wired up in .claude/settings.json (Claude Code):
stdin {"tool_input": {"file_path": ...}}; feedback = exit code 2 + stderr.

Also runs standalone over files or folders (CPython 3):
    python tools/hooks/check_lsp.py <file-or-dir> [...]

Checks:
- *.lsp : parentheses balance; strings, ';|...|;' block comments closed.
          Entry files (<Tool>/<Tool>.lsp): the header 'Commands:' line lists
          every (defun c:NAME).
          Files under <Tool>/src/: no defun whose body is a copy of one in
          common/ (put shared code in common/, see the common-runtime skill).
- *.dcl : braces and parentheses balance; strings and /* */ comments closed.
- *.py  : compiles (syntax only; nothing is imported or run).
- Command lists (AGENTS.md "four places"): every (defun c:NAME) of a tool is
          named in the entry header, <Tool>/README.md, the root README.md and
          the tool skill. Runs for the tool(s) an edited .lsp/.md belongs to:
          a tool file -> that tool, a tool skill -> its tool, the root
          README.md -> every tool. Ranges such as `SH1`-`SH5` count.
"""
import json
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


# --------------------------------------------------------------------------
# AutoLISP lexer: strip comments/strings, track bracket depth
# --------------------------------------------------------------------------

def scan_lisp(src):
    """Return (problems, code) where code has strings/comments blanked out."""
    problems = []
    out = []
    stack = []  # line numbers of open '('
    i, n, line = 0, len(src), 1
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            out.append(c)
            i += 1
        elif c == ";":
            if src.startswith(";|", i):
                end = src.find("|;", i + 2)
                if end < 0:
                    problems.append("line {}: block comment ';|' never closed".format(line))
                    break
                chunk = src[i:end + 2]
                line += chunk.count("\n")
                out.append("\n" * chunk.count("\n"))
                i = end + 2
            else:
                end = src.find("\n", i)
                i = n if end < 0 else end
        elif c == '"':
            start = line
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\":
                    i += 1
                if i < n and src[i] == "\n":
                    line += 1
                i += 1
            if i >= n:
                problems.append("line {}: string never closed".format(start))
                break
            out.append('""')
            i += 1
        else:
            if c == "(":
                stack.append(line)
            elif c == ")":
                if not stack:
                    problems.append("line {}: unexpected ')' (no matching '(')".format(line))
                else:
                    stack.pop()
            out.append(c)
            i += 1
    for ln in stack[-3:]:
        problems.append("line {}: '(' never closed".format(ln))
    if len(stack) > 3:
        problems.append("... {} unclosed '(' in total".format(len(stack)))
    return problems, "".join(out)


def top_level_defuns(src):
    """Yield (name, text) for each top-level (defun ...) form in src."""
    _, code = scan_lisp(src)
    depth, start = 0, None
    for idx, c in enumerate(code):
        if c == "(":
            if depth == 0:
                start = idx
            depth += 1
        elif c == ")" and depth:
            depth -= 1
            if depth == 0 and start is not None:
                form = code[start:idx + 1]
                m = re.match(r"\(\s*defun\s+([^\s()]+)", form, re.I)
                if m:
                    yield m.group(1), form


def normalize(form, prefix):
    form = re.sub(r"(\*?)\b{}-".format(re.escape(prefix)), r"\1X-", form, flags=re.I)
    return re.sub(r"\s+", " ", form).strip().lower()


def common_bodies():
    bodies = {}
    cdir = os.path.join(REPO, "common")
    if os.path.isdir(cdir):
        for fn in os.listdir(cdir):
            if fn.lower().endswith(".lsp"):
                src = open(os.path.join(cdir, fn), encoding="utf-8", errors="replace").read()
                for name, form in top_level_defuns(src):
                    bodies[normalize(form, "ct")] = name
    return bodies


def check_lsp(path, norm):
    src = open(path, encoding="utf-8", errors="replace").read()
    problems, code = scan_lisp(src)
    if problems:
        return problems

    parts = norm.split("/")
    # Entry file: <Tool>/<Tool>.lsp -> header must list every c: command
    if len(parts) >= 2 and parts[-1].lower() == parts[-2].lower() + ".lsp":
        cmds = {m.upper() for m in re.findall(r"\(\s*defun\s+c:([^\s()]+)", code, re.I)}
        header = []
        for ln in src.splitlines()[:12]:
            if not ln.startswith(";"):
                break
            header.append(ln)
        m = re.search(r"Commands:\s*(.*)", "\n".join(header))
        listed = set(re.findall(r"[A-Za-z][A-Za-z0-9_]*", m.group(1).upper())) if m else set()
        missing = sorted(cmds - listed)
        if missing:
            problems.append("header 'Commands:' line is missing: " + ", ".join(missing))

    # <Tool>/src/<pfx>_*.lsp -> no copies of common/ functions
    if len(parts) >= 3 and parts[-2] == "src" and parts[-3] != "common":
        prefix = parts[-1].split("_")[0]
        shared = common_bodies()
        for name, form in top_level_defuns(src):
            hit = shared.get(normalize(form, prefix))
            if hit:
                problems.append("{} is a copy of {} in common/; call that instead".format(name, hit))
    return problems


# --------------------------------------------------------------------------
# DCL
# --------------------------------------------------------------------------

def check_dcl(path):
    src = open(path, encoding="utf-8", errors="replace").read()
    problems, stack = [], []
    pairs = {"}": "{", ")": "("}
    i, n, line = 0, len(src), 1
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
        elif src.startswith("//", i):
            end = src.find("\n", i)
            i = n if end < 0 else end
            continue
        elif src.startswith("/*", i):
            end = src.find("*/", i + 2)
            if end < 0:
                problems.append("line {}: '/*' comment never closed".format(line))
                break
            line += src[i:end].count("\n")
            i = end + 2
            continue
        elif c == '"':
            start = line
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\":
                    i += 1
                i += 1
            if i >= n:
                problems.append("line {}: string never closed".format(start))
                break
        elif c in "{(":
            stack.append((c, line))
        elif c in "})":
            if not stack or stack[-1][0] != pairs[c]:
                problems.append("line {}: unexpected '{}'".format(line, c))
            else:
                stack.pop()
        i += 1
    for ch, ln in stack:
        problems.append("line {}: '{}' never closed".format(ln, ch))
    return problems


# --------------------------------------------------------------------------
# Python
# --------------------------------------------------------------------------

def check_py(path):
    src = open(path, encoding="utf-8", errors="replace").read()
    try:
        compile(src, path, "exec")
    except SyntaxError as e:
        return ["line {}: {}".format(e.lineno, e.msg)]
    return []


# --------------------------------------------------------------------------
# Command lists across the four places
# --------------------------------------------------------------------------

def read(path):
    try:
        return open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return None


def tools():
    """Top-level folders <Tool> that hold <Tool>/<Tool>.lsp."""
    return sorted(d for d in os.listdir(REPO)
                  if os.path.isfile(os.path.join(REPO, d, d + ".lsp")))


def tool_skills():
    """{Tool: skill folder}, from 'ZWCAD <Tool> AutoLISP tool' in a skill's description."""
    found = {}
    sdir = os.path.join(REPO, ".claude", "skills")
    if os.path.isdir(sdir):
        for name in os.listdir(sdir):
            text = read(os.path.join(sdir, name, "SKILL.md")) or ""
            m = re.search(r"^description:.*?ZWCAD (\w+) AutoLISP tool", text, re.M)
            if m:
                found[m.group(1)] = name
    return found


def doc_names(text):
    """Upper-case names in a doc, with ranges like SH1-SH5 expanded."""
    up = text.upper()
    names = set(re.findall(r"[A-Z0-9_]+", up))
    for stem, lo, hi in re.findall(r"\b([A-Z]+)(\d+)`?\s*(?:-|–|TO)\s*`?\1(\d+)\b", up):
        names.update("{}{}".format(stem, k) for k in range(int(lo), int(hi) + 1))
    return names


def check_commands(tool, skills):
    tdir = os.path.join(REPO, tool)
    cmds = set()
    for root, dirs, names in os.walk(tdir):
        dirs[:] = [d for d in dirs if not d.startswith(".") and d != "logs"]
        for f in names:
            if f.lower().endswith(".lsp"):
                _, code = scan_lisp(read(os.path.join(root, f)) or "")
                cmds |= {m.upper() for m in re.findall(r"\(\s*defun\s+c:([^\s()]+)", code, re.I)}
    places = [("{}/README.md".format(tool), os.path.join(tdir, "README.md")),
              ("README.md", os.path.join(REPO, "README.md"))]
    if tool in skills:
        sk = ".claude/skills/{}/SKILL.md".format(skills[tool])
        places.append((sk, os.path.join(REPO, sk)))
    problems = [] if tool in skills else ["no skill whose description says 'ZWCAD {} AutoLISP tool'".format(tool)]
    for label, path in places:
        text = read(path)
        if text is None:
            problems.append("{} is missing".format(label))
            continue
        missing = sorted(cmds - doc_names(text))
        if missing:
            problems.append("{} doesn't name: {}".format(label, ", ".join(missing)))
    return problems


def related_tools(rel, all_tools, skills):
    """Tools whose command lists an edit of repo path rel can affect."""
    low = rel.lower()
    if not low.endswith((".lsp", ".md")):
        return set()
    if low == "readme.md":
        return set(all_tools)
    first = rel.split("/")[0]
    if first in all_tools:
        return {first}
    m = re.match(r"\.claude/skills/([^/]+)/skill\.md$", low)
    if m:
        return {t for t, s in skills.items() if s.lower() == m.group(1)}
    return set()


# --------------------------------------------------------------------------

def rel_path(path):
    return os.path.relpath(os.path.abspath(path), REPO).replace("\\", "/")


def check(path):
    rel = rel_path(path)
    low = rel.lower()
    if low.endswith(".lsp"):
        return check_lsp(path, rel)
    if low.endswith(".dcl"):
        return check_dcl(path)
    if low.endswith(".py"):
        return check_py(path)
    return []


def check_command_lists(paths):
    """[(label, problems)] for the tools the given paths belong to."""
    all_tools, skills = tools(), tool_skills()
    wanted = set()
    for p in paths:
        wanted |= related_tools(rel_path(p), all_tools, skills)
    out = []
    for t in sorted(wanted):
        problems = check_commands(t, skills)
        if problems:
            out.append(("{} command lists".format(t), problems))
    return out


def report(name, problems):
    print("{} check failed:\n- {}".format(name, "\n- ".join(problems)), file=sys.stderr)


def main():
    if len(sys.argv) > 1:
        files = []
        for arg in sys.argv[1:]:
            if os.path.isdir(arg):
                for root, dirs, names in os.walk(arg):
                    dirs[:] = [d for d in dirs
                               if d == ".claude" or not (d.startswith(".") or d == "__pycache__")]
                    files += [os.path.join(root, f) for f in names
                              if f.lower().endswith((".lsp", ".dcl", ".py", ".md"))]
            else:
                files.append(arg)
        bad = 0
        for f in sorted(files):
            problems = check(f)
            if problems:
                bad += 1
                report(os.path.basename(f), problems)
        lists = check_command_lists(files)
        for label, problems in lists:
            report(label, problems)
        print("{} file(s) checked, {} with problems, {} tool(s) with command-list gaps"
              .format(len(files), bad, len(lists)))
        sys.exit(2 if bad or lists else 0)

    data = json.load(sys.stdin)
    path = (data.get("tool_input") or {}).get("file_path") or ""
    if not path or not os.path.isfile(path):
        sys.exit(0)
    found = []
    problems = check(path)
    if problems:
        found.append((os.path.basename(path), problems))
    found += check_command_lists([path])
    for label, problems in found:
        report(label, problems)
    if found:
        sys.exit(2)


if __name__ == "__main__":
    main()
