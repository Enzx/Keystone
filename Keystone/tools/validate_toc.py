"""Validate Keystone TOC files.

Checks every Keystone*/ *.toc under the AddOns folder:
  * files listed exist (case-sensitive match on disk, like the game on some systems)
  * X-Keystone-Id format, X-Keystone-Version parses, Api/Requires ranges look valid
  * Provides/Requires capability syntax, known roles, unique ids
  * X-Keystone-Slash (the /ks word that opens a plugin's page): one word, used by one TOC only
  * Interface number present
and cross-checks each TOC against its addon's Lua (text search, no parsing):
  * the X-Keystone-Id appears in a NewPlugin("<id>") or NewAdapter("<id>" call in a listed file
  * every .lua file in the folder is loaded, by the TOC or by an .xml the TOC loads
    (folders that are not loaded on purpose are skipped: Libs, tests, tools, docs)
  * each X-Keystone-Provides capability has a :Provide("<name>" in the addon's files; an adapter pack
    (X-Keystone-Role: adapters) has no single id, so instead each adapter's provides = { "<name>@..." }
    must have its ["<name>"] key in the same file, the table activate() returns and the core provides
  * no file under a Keystone_* folder other than Keystone_Dev calls Internals() (the host's private
    namespace; it is for Keystone_Dev and the tests only)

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
SLASH_RE = re.compile(r"^[A-Za-z][A-Za-z0-9\-]*$")
UNLOADED_DIRS = {"Libs", "tests", "tools", "docs"}
XML_FILE_RE = re.compile(r"<(?:Script|Include)\s+file\s*=\s*\"([^\"]+)\"", re.I)
ADAPTER_PROVIDES_RE = re.compile(r"provides\s*=\s*\{([^}]*)\}")
QUOTED_CAP_RE = re.compile(r"[\"']([\w.\-]+)(?:@[^\"']*)?[\"']")
PRIVATE_OK = {"Keystone", "Keystone_Dev"}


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


def norm(path):
    return path.replace("\\", "/")


def read(path):
    with open(path, encoding="utf-8", errors="replace") as fh:
        return fh.read()


def loaded_files(addon_dir, listed):
    """Relative paths the game loads for this addon: the TOC's entries plus what its .xml files pull in."""
    out, todo = set(), [norm(f) for f in listed]
    while todo:
        rel = todo.pop()
        if rel in out:
            continue
        out.add(rel)
        full = os.path.join(addon_dir, rel)
        if rel.lower().endswith(".xml") and os.path.isfile(full):
            base = os.path.dirname(rel)
            for inc in XML_FILE_RE.findall(read(full)):
                todo.append(norm(os.path.normpath(os.path.join(base, norm(inc)))))
    return out


def lua_files(addon_dir, skip=()):
    for dirpath, dirs, names in os.walk(addon_dir):
        dirs[:] = sorted(d for d in dirs if d not in skip)
        for name in sorted(names):
            if name.endswith(".lua"):
                yield norm(os.path.relpath(os.path.join(dirpath, name), addon_dir))


def check_lua_side(addon, addon_dir, meta, listed, role):
    errors, where = [], f"{addon}.toc"
    loaded = loaded_files(addon_dir, listed)
    for rel in lua_files(addon_dir, UNLOADED_DIRS):
        if rel not in loaded:
            errors.append(f"{where}: {rel} is not listed, so it never loads")
    texts = {rel: read(os.path.join(addon_dir, rel)) for rel in sorted(loaded)
             if rel.endswith(".lua") and os.path.isfile(os.path.join(addon_dir, rel))}
    code = "\n".join(texts.values())
    kid = meta.get("X-Keystone-Id")
    if kid and not re.search(r"New(?:Plugin|Adapter)\(\s*[\"']" + re.escape(kid) + r"[\"']", code):
        errors.append(f"{where}: no NewPlugin(\"{kid}\") or NewAdapter(\"{kid}\" in its listed files")
    for item in filter(None, (x.strip() for x in meta.get("X-Keystone-Provides", "").split(","))):
        name = item.split("@")[0]
        if not re.search(r":Provide\(\s*[\"']" + re.escape(name) + r"[\"']", code):
            errors.append(f"{where}: provides {name} but no :Provide(\"{name}\" in its files")
    if role == "adapters":
        for rel, text in texts.items():
            for block in ADAPTER_PROVIDES_RE.findall(text):
                for name in QUOTED_CAP_RE.findall(block):
                    if not re.search(r"\[\s*[\"']" + re.escape(name) + r"[\"']\s*\]", text):
                        errors.append(f"{addon}/{rel}: adapter provides {name} but activate() returns no [\"{name}\"]")
    return errors


def check_private(addon, addon_dir):
    if addon in PRIVATE_OK:
        return []
    return [f"{addon}/{rel}: calls Internals(), the host's private namespace"
            for rel in lua_files(addon_dir, {"Libs"})
            if "Internals()" in read(os.path.join(addon_dir, rel))]


def main(argv):
    root = argv[1] if len(argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "..")
    root = os.path.abspath(root)
    errors, ids, slashes = [], {}, {}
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
        errors.extend(check_lua_side(addon, os.path.join(root, addon), meta, files, role))
        errors.extend(check_private(addon, os.path.join(root, addon)))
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
        slash = meta.get("X-Keystone-Slash")
        if slash is not None:
            word = slash.strip().lower()
            if not SLASH_RE.match(word):
                errors.append(f"{where}: bad X-Keystone-Slash '{slash}' (one word of letters, digits and -)")
            elif word in slashes:
                errors.append(f"{where}: X-Keystone-Slash {word} also used by {slashes[word]}")
            else:
                slashes[word] = addon
            if role != "plugin":
                errors.append(f"{where}: X-Keystone-Slash is for plugins")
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
