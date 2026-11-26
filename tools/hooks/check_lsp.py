"""PostToolUse hook: validate edited ZWCAD AutoLISP / DCL files.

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

def check(path):
    norm = os.path.abspath(path).replace("\\", "/")
    rel = os.path.relpath(norm, REPO).replace("\\", "/")
    low = norm.lower()
    if low.endswith(".lsp"):
        return check_lsp(path, rel)
    if low.endswith(".dcl"):
        return check_dcl(path)
    return []


def report(path, problems):
    print("{} check failed:\n- {}".format(os.path.basename(path), "\n- ".join(problems)), file=sys.stderr)


def main():
    if len(sys.argv) > 1:
        files = []
        for arg in sys.argv[1:]:
            if os.path.isdir(arg):
                for root, dirs, names in os.walk(arg):
                    dirs[:] = [d for d in dirs if not d.startswith(".")]
                    files += [os.path.join(root, f) for f in names if f.lower().endswith((".lsp", ".dcl"))]
            else:
                files.append(arg)
        bad = 0
        for f in sorted(files):
            problems = check(f)
            if problems:
                bad += 1
                report(f, problems)
        print("{} file(s) checked, {} with problems".format(len(files), bad))
        sys.exit(2 if bad else 0)

    data = json.load(sys.stdin)
    path = (data.get("tool_input") or {}).get("file_path") or ""
    if not path or not os.path.isfile(path):
        sys.exit(0)
    problems = check(path)
    if problems:
        report(path, problems)
        sys.exit(2)


if __name__ == "__main__":
    main()
