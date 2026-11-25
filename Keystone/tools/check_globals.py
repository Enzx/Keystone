"""Find writes to global variables in the Keystone suite's Lua.

Compiles each file with `luajit -bl` (list bytecode) and reports every GSET (a global write) whose name is
not allowed below or a saved variable named in a Keystone TOC. Table writes such as SlashCmdList.X are
TSETs, not GSETs, and are not reported. A file LuaJIT cannot compile is reported too.

Checks every .lua under the Keystone*/ folders next to the Keystone folder this script is in (Libs skipped),
or the files and folders given.

Usage: python check_globals.py [--luajit PATH] [file or dir ...]
"""
import os
import re
import shutil
import subprocess
import sys

# Intended global writes, each with why it has to be global.
ALLOWED = {
    "Keystone": "the public API object (Core/API.lua), also reachable as LibStub(\"Keystone-1.0\")",
    "SLASH_KEYSTONE1": "/ks slash command name (UI/Slash.lua); the game reads SLASH_<NAME>n globals",
    "SLASH_KEYSTONE2": "/keystone slash command name (UI/Slash.lua)",
    "KeystoneSpecs": "spec list shared by Keystone_Dev/Runner.lua, the spec files and tests/run.lua",
    "KeystoneSpec": "function the spec files call to register a spec (Keystone_Dev/Runner.lua)",
    "KeystoneDevRunner": "spec runner, called by /ks selftest and tests/run.lua (Keystone_Dev/Runner.lua)",
    "KeystoneDev": "Keystone_Dev's entry table, reached by the core's /ks selftest (Keystone_Dev/Runner.lua)",
    "ClickCastFrames": "the click-casting addons' shared registry of unit frames (Keystone_UnitFrames)",
    "LibDeflate": "tests/run.lua loads the library offline, where LibStub is absent and it is found as a global",
}
GSET_RE = re.compile(r"^\d+\s+(?:=>\s+)?GSET\s+\d+\s+\d+\s+;\s+\"(.*)\"\s*$")
HEADER_RE = re.compile(r"^-- BYTECODE -- .*:(\d+)-(\d+)$")  # starts each function's listing


def addons_dir():
    return os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))


def suite_dirs(root):
    return [os.path.join(root, d) for d in sorted(os.listdir(root))
            if d.startswith("Keystone") and os.path.isdir(os.path.join(root, d))]


def saved_variables(root):
    names = {}
    for d in suite_dirs(root):
        toc = os.path.join(d, os.path.basename(d) + ".toc")
        if not os.path.isfile(toc):
            continue
        with open(toc, encoding="utf-8-sig") as fh:
            for line in fh:
                m = re.match(r"^##\s*SavedVariables(?:PerCharacter)?:\s*(.*)$", line.strip())
                if m:
                    for name in filter(None, (x.strip() for x in m.group(1).split(","))):
                        names[name] = "saved variable of " + os.path.basename(d)
    return names


def lua_files(paths):
    for p in paths:
        if os.path.isdir(p):
            for dirpath, dirs, names in os.walk(p):
                dirs[:] = sorted(d for d in dirs if d != "Libs")
                for name in sorted(names):
                    if name.endswith(".lua"):
                        yield os.path.join(dirpath, name)
        else:
            yield p


def find_luajit(given):
    if given:
        return given if os.path.isfile(given) or shutil.which(given) else None
    return shutil.which("luajit")


def global_writes(luajit, path):
    """List of (where, name), or raises RuntimeError when the file does not compile."""
    res = subprocess.run([luajit, "-bl", path], capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        raise RuntimeError((res.stderr or res.stdout).strip().splitlines()[-1])
    out, where = [], "?"
    for line in res.stdout.splitlines():
        h = HEADER_RE.match(line.strip())
        if h:
            first, last = h.groups()
            where = "main chunk" if first == "0" else f"function at lines {first}-{last}"
            continue
        m = GSET_RE.match(line.strip())
        if m:
            out.append((where, m.group(1)))
    return out


def main(argv):
    args = argv[1:]
    given = None
    if args[:1] == ["--luajit"]:
        if len(args) < 2:
            print("--luajit needs a path")
            return 2
        given, args = args[1], args[2:]
    luajit = find_luajit(given)
    if not luajit:
        print("luajit not found: put it on PATH or pass --luajit PATH")
        return 2
    root = addons_dir()
    paths = args or suite_dirs(root)
    missing = [p for p in paths if not os.path.exists(p)]
    if missing:
        for p in missing:
            print(f"{p}: no such file or directory")
        return 2
    allowed = dict(ALLOWED, **saved_variables(root))
    count, problems = 0, []
    for path in lua_files(paths):
        count += 1
        rel = os.path.relpath(path, root).replace("\\", "/")
        try:
            writes = global_writes(luajit, path)
        except RuntimeError as e:
            problems.append(f"{rel}: does not compile: {e}")
            continue
        for where, name in writes:
            if name not in allowed:
                problems.append(f"{rel}: writes global '{name}' ({where})")
    if count == 0:
        print("no Lua files found in: " + ", ".join(paths))
        return 2
    for p in problems:
        print(p)
    print(f"checked {count} files, {len(problems)} unintended global writes")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
