"""Run every Keystone check: the offline specs, the Lua structure check, the TOC check, the globals check and the bar textures check.

Prints one line per check, with the check's own output above it when it fails; exits non-zero if any failed.
LuaJIT is taken from PATH, or from --luajit PATH.

Usage: python check.py [--luajit PATH]
"""
import os
import shutil
import subprocess
import sys

TOOLS = os.path.dirname(os.path.abspath(__file__))
ADDONS = os.path.abspath(os.path.join(TOOLS, "..", ".."))


def checks(luajit):
    py = sys.executable
    return [
        ("specs", [luajit, os.path.join("Keystone", "tests", "run.lua")]),
        ("check_lua", [py, os.path.join(TOOLS, "check_lua.py")]),
        ("validate_toc", [py, os.path.join(TOOLS, "validate_toc.py")]),
        ("check_globals", [py, os.path.join(TOOLS, "check_globals.py"), "--luajit", luajit]),
        ("bar_textures", [py, os.path.join(TOOLS, "bars.py"), "--check"]),
    ]


def main(argv):
    luajit = argv[2] if argv[1:2] == ["--luajit"] and len(argv) > 2 else shutil.which("luajit")
    if not luajit:
        print("luajit not found: put it on PATH or pass --luajit PATH")
        return 2
    failed = 0
    for name, cmd in checks(luajit):
        res = subprocess.run(cmd, cwd=ADDONS, capture_output=True, text=True, encoding="utf-8", errors="replace")
        lines = (res.stdout + res.stderr).strip().splitlines()
        if res.returncode != 0:
            failed += 1
            print("\n".join("  " + line for line in lines[-40:]))
        print(f"{'PASS' if res.returncode == 0 else 'FAIL'}  {name}: {lines[-1] if lines else ''}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
