#!/usr/bin/env python3
"""Verify the Shisen iOS project without Xcode:
1. Brace/paren/bracket balance per Swift file (strings & comments stripped).
2. No empty files.
3. project.pbxproj references match files on disk (both directions).
4. Every .swift file has the GPL header.
"""
import os
import re
import sys

ROOT = os.path.expanduser("~/workspace/shisen-ios")
SRC = os.path.join(ROOT, "Shisen")
PBX = os.path.join(ROOT, "Shisen.xcodeproj/project.pbxproj")

errors = []
warnings = []


def strip_swift(text: str) -> str:
    """Remove // comments, /* */ comments, string literals and char literals."""
    out = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if c == "/" and nxt == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c == "/" and nxt == "*":
            depth = 1
            i += 2
            while i < n and depth:
                if text[i] == "/" and i + 1 < n and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif text[i] == "*" and i + 1 < n and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue
        if c == '"':
            # Swift multiline string """ or regular "..."
            if text[i:i + 3] == '"""':
                j = text.find('"""', i + 3)
                i = n if j == -1 else j + 3
            else:
                i += 1
                while i < n:
                    if text[i] == "\\":
                        i += 2
                        continue
                    if text[i] == '"':
                        i += 1
                        break
                    if text[i] == "\n":
                        break
                    i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def check_balance(path: str):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if not text.strip():
        errors.append(f"EMPTY: {path}")
        return
    if "GPL-3.0" not in text[:600]:
        warnings.append(f"NO GPL HEADER: {path}")
    code = strip_swift(text)
    pairs = {"{": "}", "(": ")", "[": "]"}
    stack = []
    for idx, ch in enumerate(code):
        if ch in pairs:
            stack.append((ch, idx))
        elif ch in "})]":
            if not stack:
                errors.append(f"UNMATCHED {ch} at char {idx} in {path}")
                return
            opener, _ = stack.pop()
            if pairs[opener] != ch:
                errors.append(f"MISMATCH {opener} vs {ch} at char {idx} in {path}")
                return
    if stack:
        errors.append(f"UNCLOSED {stack[-1][0]} (depth {len(stack)}) in {path}")


swift_files = []
for dirpath, _dirs, files in os.walk(SRC):
    for fn in sorted(files):
        p = os.path.join(dirpath, fn)
        if fn.endswith(".swift"):
            swift_files.append(p)
            check_balance(p)
        elif os.path.getsize(p) == 0:
            errors.append(f"EMPTY: {p}")

print(f"Swift files checked: {len(swift_files)}")

# --- pbxproj cross-check ---
with open(PBX, encoding="utf-8") as f:
    pbx = f.read()

# File refs: `path = X.swift;` and `path = ../README_IOS.md;` etc.
refs = re.findall(r"path = ([^;]+);", pbx)
missing = []
for ref in refs:
    ref = ref.strip().strip('"')
    if ref in ("Shisen.app",):
        continue
    if ref.startswith("../"):
        disk = os.path.join(ROOT, ref[3:])
    elif ref == "Shisen":
        continue
    else:
        # group-relative: resolve against Shisen/ + known subgroups
        disk = None
        for cand in [os.path.join(SRC, ref)] + [
            os.path.join(SRC, g, ref)
            for g in ("Models", "Services", "Subtitles", "Store", "Themes", "Views")
        ]:
            if os.path.exists(cand):
                disk = cand
                break
        if disk is None:
            missing.append(ref)
            continue
    if not os.path.exists(disk):
        missing.append(ref)
if missing:
    errors.append(f"PBXREFS MISSING ON DISK: {missing}")

# Every .swift on disk must be referenced in the pbxproj (by file name).
for p in swift_files:
    name = os.path.basename(p)
    if f"name = {name};" not in pbx:
        errors.append(f"NOT IN PBXPROJ: {p}")

# Sources phase count should equal swift file count.
src_count = len(re.findall(r" in Sources \*/", pbx)) // 2
if src_count != len(swift_files):
    errors.append(f"SOURCES PHASE COUNT {src_count} != swift files {len(swift_files)}")

print(f"pbxproj file refs: {len(refs)}")
print()
for w in warnings:
    print("WARN:", w)
if errors:
    print(f"ERRORS ({len(errors)}):")
    for e in errors:
        print("  FAIL:", e)
    sys.exit(1)
print("ALL CHECKS PASSED")
