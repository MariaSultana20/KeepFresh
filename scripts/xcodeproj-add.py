#!/usr/bin/env python3
"""Register new Swift files in KeepFresh.xcodeproj.

The project uses classic Xcode groups (not synced folders), so a file that
exists on disk is not compiled until project.pbxproj lists it. This script
adds the file reference, the group entries (creating missing groups along the
path) and the "Sources" build-phase entry for the chosen target.

Usage (from the repo root):
    scripts/xcodeproj-add.py KeepFresh KeepFresh/Features/Settings/SettingsViewController.swift
    scripts/xcodeproj-add.py KeepFreshTests KeepFreshTests/SettingsStoreTests.swift

Idempotent: a file already registered is skipped. Prefer adding files through
Xcode when it is open; this is for command-line sessions.
"""
import os
import re
import secrets
import sys

PBXPROJ = "KeepFresh.xcodeproj/project.pbxproj"


def new_id(text):
    while True:
        candidate = secrets.token_hex(12).upper()
        if candidate not in text:
            return candidate


def block(text, obj_id):
    """Return (start, end) of the `ID /* ... */ = { ... };` object block."""
    m = re.search(r"^\t\t" + obj_id + r"(?: /\*.*?\*/)? = \{$", text, re.M)
    if not m:
        raise SystemExit(f"object {obj_id} not found")
    end = text.index("\n\t\t};\n", m.end()) + len("\n\t\t};\n")
    return m.start(), end


def children(text, group_id):
    s, e = block(text, group_id)
    body = text[s:e]
    m = re.search(r"children = \((.*?)\);", body, re.S)
    return re.findall(r"([0-9A-F]{24}) /\* (.*?) \*/", m.group(1)) if m else []


def insert_into_list(text, obj_id, list_name, entry):
    s, e = block(text, obj_id)
    body = text[s:e]
    marker = f"\t\t\t{list_name} = (\n"
    i = body.index(marker)
    close = body.index("\t\t\t);", i)
    body = body[:close] + f"\t\t\t\t{entry},\n" + body[close:]
    return text[:s] + body + text[e:]


def insert_section(text, section, entry):
    marker = f"/* End {section} section */"
    i = text.index(marker)
    return text[:i] + entry + "\n" + text[i:]


def sources_phase(text, target_name):
    for m in re.finditer(r"^\t\t([0-9A-F]{24}) /\* (.*?) \*/ = \{\n\t\t\tisa = PBXNativeTarget;", text, re.M):
        if m.group(2) != target_name:
            continue
        s, e = block(text, m.group(1))
        phase = re.search(r"([0-9A-F]{24}) /\* Sources \*/", text[s:e])
        return phase.group(1)
    raise SystemExit(f"target {target_name} not found")


def ensure_group(text, rel_dir):
    group = re.search(r"mainGroup = ([0-9A-F]{24});", text).group(1)
    for part in [p for p in rel_dir.split("/") if p]:
        match = [cid for cid, name in children(text, group) if name == part]
        if match:
            group = match[0]
            continue
        gid = new_id(text)
        entry = (
            f"\t\t{gid} /* {part} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
            f"\t\t\t);\n\t\t\tpath = {part};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};"
        )
        text = insert_section(text, "PBXGroup", entry)
        text = insert_into_list(text, group, "children", f"{gid} /* {part} */")
        group = gid
    return text, group


def add(text, target, rel_path):
    name = os.path.basename(rel_path)
    text, group = ensure_group(text, os.path.dirname(rel_path))
    if any(n == name for _, n in children(text, group)):
        print(f"skip (already listed): {rel_path}")
        return text
    ref, build = new_id(text), None
    text = insert_section(
        text, "PBXFileReference",
        f"\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; "
        f"path = {name}; sourceTree = \"<group>\"; }};",
    )
    build = new_id(text)
    text = insert_section(
        text, "PBXBuildFile",
        f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};",
    )
    text = insert_into_list(text, group, "children", f"{ref} /* {name} */")
    text = insert_into_list(text, sources_phase(text, target), "files", f"{build} /* {name} in Sources */")
    print(f"added: {rel_path} -> {target}")
    return text


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    target, paths = sys.argv[1], sys.argv[2:]
    with open(PBXPROJ) as f:
        text = f.read()
    for path in paths:
        if not os.path.exists(path):
            raise SystemExit(f"no such file: {path}")
        text = add(text, target, path)
    with open(PBXPROJ, "w") as f:
        f.write(text)


if __name__ == "__main__":
    main()
