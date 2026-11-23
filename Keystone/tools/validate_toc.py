"""Validate Keystone TOC files.

Checks every Keystone*/ *.toc under the AddOns folder:
  * files listed exist (case-sensitive match on disk, like the game on some systems)
  * X-Keystone-Id format, X-Keystone-Version parses, Api/Requires ranges look valid
  * Provides/Requires capability syntax, known roles, unique ids
  * Interface number present

Usage: python validate_toc.py [AddOns folder]
"""
import os
import re
import sys

ROLES = {"plugin", "adapters", "media", "core", "dev"}
ID_RE = re.compile(r"^[A-Za-z][\w.\-]*$")
VER_RE = re.compile(r"^[vV]?\d+(\.\d+){0,2}")
TOKEN_RE = re.compile(r"^(\^|~|>=|<=|>|<|=)?[vV]?\d+(\.(\d+|[xX*])){0,2}$")
CAP_RE = re.compile(r"^([\w.\-]+)(?:@(.+))?$")


def valid_range(r):
    for alt in r.split("||"):
        alt = re.sub(r"([<>=~^]+)\s+", r"\1", alt.strip())
        for tok in alt.split():
            if tok not in ("*", "x") and not TOKEN_RE.match(tok):
                return False
    return True


def parse_toc(path):
    meta, files = {}, []
    with open(path, encoding="utf-8-sig") as fh:
        for raw in fh:
            line = raw.strip()
            if not line:
                continue
            if line.startswith("##"):
                m = re.match(r"^##\s*([^:]+):\s*(.*)$", line)
                if m:
                    meta[m.group(1).strip()] = m.group(2).strip()
            elif not line.startswith("#"):
                files.append(line)
    return meta, files


def main(argv):
    root = argv[1] if len(argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "..")
    root = os.path.abspath(root)
    errors, ids = [], {}
    tocs = 0
    for addon in sorted(os.listdir(root)):
        if not addon.startswith("Keystone"):
            continue
        toc = os.path.join(root, addon, addon + ".toc")
        if not os.path.isfile(toc):
            errors.append(f"{addon}: missing {addon}.toc")
            continue
        tocs += 1
        meta, files = parse_toc(toc)
        where = f"{addon}.toc"
        if "Interface" not in meta:
            errors.append(f"{where}: no ## Interface")
        for f in files:
            parts = f.replace("\\", "/").split("/")
            cur = os.path.join(root, addon)
            for part in parts:
                if not os.path.isdir(cur) or part not in os.listdir(cur):
                    errors.append(f"{where}: listed file not found (case-sensitive): {f}")
                    break
                cur = os.path.join(cur, part)
        role = meta.get("X-Keystone-Role", "plugin").lower()
        if role not in ROLES:
            errors.append(f"{where}: unknown X-Keystone-Role {role}")
        kid = meta.get("X-Keystone-Id")
        if kid:
            if not ID_RE.match(kid):
                errors.append(f"{where}: bad X-Keystone-Id {kid}")
            if kid in ids:
                errors.append(f"{where}: X-Keystone-Id {kid} also used by {ids[kid]}")
            ids[kid] = addon
            if role == "plugin" and meta.get("LoadOnDemand") != "1":
                errors.append(f"{where}: plugins should be LoadOnDemand: 1 (the core loads them)")
            if role == "plugin" and "Keystone" not in meta.get("Dependencies", ""):
                errors.append(f"{where}: plugins must list Keystone in ## Dependencies")
        ver = meta.get("X-Keystone-Version") or meta.get("Version")
        if ver and not VER_RE.match(ver):
            errors.append(f"{where}: unparseable version {ver}")
        api = meta.get("X-Keystone-Api")
        if api and not valid_range(api):
            errors.append(f"{where}: bad X-Keystone-Api range {api}")
        for field, is_range in (("X-Keystone-Provides", False), ("X-Keystone-Requires", True), ("X-Keystone-Optional", True)):
            for item in filter(None, (x.strip() for x in meta.get(field, "").split(","))):
                m = CAP_RE.match(item)
                if not m:
                    errors.append(f"{where}: bad capability '{item}' in {field}")
                elif m.group(2):
                    ok = valid_range(m.group(2)) if is_range else bool(VER_RE.match(m.group(2)))
                    if not ok:
                        errors.append(f"{where}: bad version '{m.group(2)}' for {m.group(1)} in {field}")
    for e in errors:
        print(e)
    print(f"checked {tocs} TOC files, {len(errors)} problems")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
