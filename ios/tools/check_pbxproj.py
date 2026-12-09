#!/usr/bin/env python3
"""Parses project.pbxproj (OpenStep plist) and checks target wiring. Usage: python3 ios/tools/check_pbxproj.py"""
import os, re, sys
path = os.path.join(os.path.dirname(__file__), "..", "PandaTogether.xcodeproj", "project.pbxproj")
src = re.sub(r"/\*.*?\*/", "", open(path).read(), flags=re.S).replace("// !$*UTF8*$!", "")
i = 0
def ws():
    global i
    while i < len(src) and src[i].isspace(): i += 1
def value():
    global i
    ws(); c = src[i]
    if c == "{":
        i += 1; d = {}
        while True:
            ws()
            if src[i] == "}": i += 1; return d
            k = value(); ws(); assert src[i] == "=", ("expected = at", i); i += 1
            d[k] = value(); ws(); assert src[i] == ";", ("expected ; at", i, src[i-40:i+10]); i += 1
    if c == "(":
        i += 1; a = []
        while True:
            ws()
            if src[i] == ")": i += 1; return a
            a.append(value()); ws()
            if src[i] == ",": i += 1
    if c == '"':
        i += 1; s = ""
        while src[i] != '"':
            if src[i] == "\\": i += 1
            s += src[i]; i += 1
        i += 1; return s
    m = re.compile(r"[A-Za-z0-9_./$\-+:<>@]+").match(src, i)
    assert m, ("bad token at", i, src[i:i+20]); i = m.end(); return m.group(0)
root = value(); ws(); assert i == len(src), "trailing data"
objs = root["objects"]
proj = objs[root["rootObject"]]
names = {objs[t]["name"]: objs[t] for t in proj["targets"]}
app, wid = names["PandaTogether"], names["PandaWidgetsExtension"]
def phase_files(t, isa):
    ph = [objs[p] for p in t["buildPhases"] if objs[p]["isa"] == isa]
    return [objs[objs[b]["fileRef"]]["path"] for p in ph for b in p["files"]]
print("app sources:", len(phase_files(app, "PBXSourcesBuildPhase")), "| widget sources:", len(phase_files(wid, "PBXSourcesBuildPhase")))
print("app resources:", phase_files(app, "PBXResourcesBuildPhase"))
print("embedded:", phase_files(app, "PBXCopyFilesBuildPhase"))
assert "PandaWidgets.swift" not in phase_files(app, "PBXSourcesBuildPhase")
assert "AppShortcuts.swift" not in phase_files(wid, "PBXSourcesBuildPhase")
assert "SendIntents.swift" in phase_files(wid, "PBXSourcesBuildPhase")
for t in (app, wid):
    for c in objs[t["buildConfigurationList"]]["buildConfigurations"]:
        s = objs[c]["buildSettings"]
        assert s["INFOPLIST_FILE"] and s["CODE_SIGN_ENTITLEMENTS"] and s["DEVELOPMENT_TEAM"] == "$(PT_TEAM_ID)"
print("pbxproj parses and targets are wired correctly")
