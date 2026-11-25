"""Lightweight Lua 5.1 structure checker (no Lua interpreter needed).

Tokenizes Lua (comments, long strings, quoted strings, numbers, names) and checks:
  * block balance: function/if/do/while/for/repeat ... end/until
  * bracket balance: ( ) [ ] { }
  * operators that are not Lua: != += -= *= /= && ||  (outside strings/comments)
  * 'then' after if/elseif and 'do' after while/for
It is not a full parser; it catches the mistakes that break a whole file in-game.

Usage: python check_lua.py [file or dir ...]
With no arguments it checks the suite: every Keystone*/ folder next to the Keystone folder this script is in
(Libs folders are skipped). A path that does not exist, or a run that finds no Lua files, fails.
"""
import os
import re
import sys

KEYWORDS = {
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "goto",
}
BAD_OPS = ["!=", "+=", "-=", "*=", "/=", "&&", "||"]


def tokenize(src):
    i, n, line = 0, len(src), 1
    toks = []
    long_open = re.compile(r"\[(=*)\[")
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if c in " \t\r":
            i += 1
            continue
        if src.startswith("--", i):
            m = long_open.match(src, i + 2)
            if m:
                close = "]" + m.group(1) + "]"
                j = src.find(close, m.end())
                if j < 0:
                    raise SyntaxError(f"line {line}: unterminated long comment")
                line += src.count("\n", i, j)
                i = j + len(close)
            else:
                j = src.find("\n", i)
                i = n if j < 0 else j
            continue
        m = long_open.match(src, i)
        if m:
            close = "]" + m.group(1) + "]"
            j = src.find(close, m.end())
            if j < 0:
                raise SyntaxError(f"line {line}: unterminated long string")
            line += src.count("\n", i, j)
            toks.append(("str", "<long>", line))
            i = j + len(close)
            continue
        if c in "'\"":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n":
                    raise SyntaxError(f"line {line}: unterminated string")
                j += 1
            if j >= n:
                raise SyntaxError(f"line {line}: unterminated string")
            toks.append(("str", src[i:j + 1], line))
            i = j + 1
            continue
        m = re.compile(r"0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?").match(src, i)
        if m and (c.isdigit() or (c == "." and i + 1 < n and src[i + 1].isdigit())):
            toks.append(("num", m.group(0), line))
            i = m.end()
            continue
        m = re.compile(r"[A-Za-z_][A-Za-z0-9_]*").match(src, i)
        if m:
            w = m.group(0)
            toks.append(("kw" if w in KEYWORDS else "name", w, line))
            i = m.end()
            continue
        two = src[i:i + 2]
        three = src[i:i + 3]
        if three == "...":
            toks.append(("op", "...", line))
            i += 3
            continue
        if two in BAD_OPS:
            raise SyntaxError(f"line {line}: '{two}' is not a Lua operator")
        if two in ("==", "~=", "<=", ">=", ".."):
            toks.append(("op", two, line))
            i += 2
            continue
        toks.append(("op", c, line))
        i += 1
    return toks


def check(src):
    toks = tokenize(src)
    stack = []  # (kind, line)
    pending_loop = 0
    expect = []  # stack of expected follow keywords for if/elseif ('then') and loops ('do')
    for idx, (kind, val, line) in enumerate(toks):
        if kind == "op":
            if val in "([{":
                stack.append((val, line))
            elif val in ")]}":
                want = {")": "(", "]": "[", "}": "{"}[val]
                if not stack or stack[-1][0] != want:
                    top = stack[-1] if stack else ("nothing", 0)
                    raise SyntaxError(f"line {line}: '{val}' closes '{top[0]}' from line {top[1]}")
                stack.pop()
            continue
        if kind != "kw":
            continue
        if val in ("function", "if", "repeat"):
            stack.append((val, line))
            if val == "if":
                expect.append(("then", line))
        elif val == "elseif":
            expect.append(("then", line))
        elif val == "then":
            if not expect or expect[-1][0] != "then":
                raise SyntaxError(f"line {line}: unexpected 'then'")
            expect.pop()
        elif val in ("while", "for"):
            stack.append(("loop", line))
            expect.append(("do", line))
        elif val == "do":
            if expect and expect[-1][0] == "do":
                expect.pop()
            else:
                stack.append(("do", line))
        elif val == "end":
            if not stack or stack[-1][0] not in ("function", "if", "do", "loop"):
                top = stack[-1] if stack else ("nothing", 0)
                raise SyntaxError(f"line {line}: 'end' closes '{top[0]}' from line {top[1]}")
            stack.pop()
        elif val == "until":
            if not stack or stack[-1][0] != "repeat":
                raise SyntaxError(f"line {line}: 'until' without 'repeat'")
            stack.pop()
        if expect and val in ("end", "function") and expect[-1][0] in ("then", "do") and val == "end":
            raise SyntaxError(f"line {expect[-1][1]}: missing '{expect[-1][0]}'")
    if expect:
        raise SyntaxError(f"line {expect[-1][1]}: missing '{expect[-1][0]}'")
    if stack:
        raise SyntaxError(f"line {stack[-1][1]}: '{stack[-1][0]}' is never closed")
    return len(toks)


def files(paths):
    for p in paths:
        if os.path.isdir(p):
            for dirpath, _, names in os.walk(p):
                if os.sep + "Libs" in dirpath or "/Libs" in dirpath:
                    continue
                for name in sorted(names):
                    if name.endswith(".lua"):
                        yield os.path.join(dirpath, name)
        else:
            yield p


def suite_dirs():
    addons = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
    return [os.path.join(addons, d) for d in sorted(os.listdir(addons))
            if d.startswith("Keystone") and os.path.isdir(os.path.join(addons, d))]


def main(argv):
    paths = argv[1:] or suite_dirs()
    missing = [p for p in paths if not os.path.exists(p)]
    if missing:
        for p in missing:
            print(f"{p}: no such file or directory")
        return 2
    bad = 0
    count = 0
    for path in files(paths):
        count += 1
        with open(path, encoding="utf-8") as fh:
            src = fh.read()
        try:
            check(src)
        except SyntaxError as e:
            bad += 1
            print(f"{path}: {e.msg if hasattr(e, 'msg') else e}")
    if count == 0:
        print("no Lua files found in: " + ", ".join(paths))
        return 2
    print(f"checked {count} files, {bad} with errors")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
