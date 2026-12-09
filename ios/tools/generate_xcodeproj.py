#!/usr/bin/env python3
"""Generates ios/PandaTogether.xcodeproj (app + WidgetKit extension) from the files on disk.

Run from anywhere:  python3 ios/tools/generate_xcodeproj.py
Re-run after adding or removing Swift files. Classic explicit file references
(objectVersion 56) so it opens in Xcode 15, 16 and later.
"""
import hashlib
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
PROJ = os.path.join(ROOT, "PandaTogether.xcodeproj")

def oid(*parts):
    """Stable 24-hex-char object ID derived from a name."""
    return hashlib.sha1("/".join(parts).encode()).hexdigest()[:24].upper()

def swift_files(folder):
    out = []
    for dirpath, _, files in os.walk(os.path.join(ROOT, folder)):
        for f in sorted(files):
            if f.endswith(".swift"):
                out.append(os.path.relpath(os.path.join(dirpath, f), ROOT))
    return sorted(out)

APP_SOURCES = swift_files("PandaTogether/App") + swift_files("PandaTogether/Features")
SHARED_SOURCES = swift_files("PandaTogether/Shared")
WIDGET_SOURCES = swift_files("PandaWidgets")

objects = {}
def add(id_, body, comment=""):
    objects[id_] = (body, comment)

def q(s):
    """Quote a pbxproj string when needed."""
    safe = all(c.isalnum() or c in "._/$" for c in s) and s != ""
    return s if safe else '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'

def ftype(path):
    if path.endswith(".swift"): return "sourcecode.swift"
    if path.endswith(".xcassets"): return "folder.assetcatalog"
    if path.endswith(".plist"): return "text.plist.xml"
    if path.endswith(".entitlements"): return "text.plist.entitlements"
    if path.endswith(".xcconfig"): return "text.xcconfig"
    if path.endswith(".md"): return "net.daringfireball.markdown"
    return "text"

# ---------------------------------------------------------------- file refs
file_refs = {}
def file_ref(path):
    if path not in file_refs:
        fid = oid("fileref", path)
        file_refs[path] = fid
        add(fid, "{isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; }"
            % (ftype(path), q(os.path.basename(path))), os.path.basename(path))
    return file_refs[path]

for p in APP_SOURCES + SHARED_SOURCES + WIDGET_SOURCES + [
        "PandaTogether/Assets.xcassets", "PandaTogether/Info.plist", "PandaTogether/PandaTogether.entitlements",
        "PandaWidgets/Info.plist", "PandaWidgets/PandaWidgets.entitlements",
        "Config/PandaTogether.xcconfig", "Config/Secrets.example.xcconfig"]:
    file_ref(p)

APP_PRODUCT = oid("product", "app")
WIDGET_PRODUCT = oid("product", "widget")
add(APP_PRODUCT, '{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = PandaTogether.app; sourceTree = BUILT_PRODUCTS_DIR; }', "PandaTogether.app")
add(WIDGET_PRODUCT, '{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PandaWidgetsExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; }', "PandaWidgetsExtension.appex")

# ---------------------------------------------------------------- groups (mirror folders)
def group_for(folder, name=None):
    gid = oid("group", folder)
    children = []
    subdirs = set()
    for path in sorted(file_refs):
        rel = os.path.relpath(path, folder) if folder else path
        if rel.startswith(".."):
            continue
        parts = rel.split(os.sep)
        if len(parts) == 1:
            children.append(file_refs[path])
        else:
            subdirs.add(parts[0])
    for d in sorted(subdirs):
        sub = os.path.join(folder, d) if folder else d
        if sub.endswith(".xcassets"):
            continue
        children.append(group_for(sub))
    label = name or os.path.basename(folder)
    add(gid, "{isa = PBXGroup; children = (%s); path = %s; sourceTree = \"<group>\"; }"
        % (", ".join(children), q(os.path.basename(folder))), label)
    return gid

PRODUCTS_GROUP = oid("group", "Products")
add(PRODUCTS_GROUP, "{isa = PBXGroup; children = (%s, %s); name = Products; sourceTree = \"<group>\"; }" % (APP_PRODUCT, WIDGET_PRODUCT), "Products")
MAIN_GROUP = oid("group", "main")
top = [group_for("PandaTogether"), group_for("PandaWidgets"), group_for("Config")]
add(MAIN_GROUP, "{isa = PBXGroup; children = (%s, %s); sourceTree = \"<group>\"; }" % (", ".join(top), PRODUCTS_GROUP), "")

# ---------------------------------------------------------------- build phases
def build_file(target, path, phase):
    bid = oid("buildfile", target, path)
    add(bid, "{isa = PBXBuildFile; fileRef = %s; }" % file_refs[path], "%s in %s" % (os.path.basename(path), phase))
    return bid

def phase(target, isa, name, files):
    pid = oid("phase", target, isa)
    add(pid, "{isa = %s; buildActionMask = 2147483647; files = (%s); runOnlyForDeploymentPostprocessing = 0; }"
        % (isa, ", ".join(files)), name)
    return pid

app_src = phase("app", "PBXSourcesBuildPhase", "Sources", [build_file("app", p, "Sources") for p in APP_SOURCES + SHARED_SOURCES])
app_fw = phase("app", "PBXFrameworksBuildPhase", "Frameworks", [])
app_res = phase("app", "PBXResourcesBuildPhase", "Resources", [build_file("app", "PandaTogether/Assets.xcassets", "Resources")])
wid_src = phase("widget", "PBXSourcesBuildPhase", "Sources", [build_file("widget", p, "Sources") for p in WIDGET_SOURCES + SHARED_SOURCES])
wid_fw = phase("widget", "PBXFrameworksBuildPhase", "Frameworks", [])
wid_res = phase("widget", "PBXResourcesBuildPhase", "Resources", [])

EMBED_FILE = oid("buildfile", "embed", "widget")
add(EMBED_FILE, "{isa = PBXBuildFile; fileRef = %s; settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; }" % WIDGET_PRODUCT,
    "PandaWidgetsExtension.appex in Embed Foundation Extensions")
EMBED_PHASE = oid("phase", "app", "embed")
add(EMBED_PHASE, '{isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = (%s); name = "Embed Foundation Extensions"; runOnlyForDeploymentPostprocessing = 0; }' % EMBED_FILE,
    "Embed Foundation Extensions")

# ---------------------------------------------------------------- targets
PROJECT = oid("project")
APP_TARGET = oid("target", "app")
WIDGET_TARGET = oid("target", "widget")
PROXY = oid("proxy", "widget")
DEPENDENCY = oid("dependency", "widget")
add(PROXY, "{isa = PBXContainerItemProxy; containerPortal = %s; proxyType = 1; remoteGlobalIDString = %s; remoteInfo = PandaWidgetsExtension; }"
    % (PROJECT, WIDGET_TARGET), "PBXContainerItemProxy")
add(DEPENDENCY, "{isa = PBXTargetDependency; target = %s; targetProxy = %s; }" % (WIDGET_TARGET, PROXY), "PBXTargetDependency")

XCCONFIG = file_refs["Config/PandaTogether.xcconfig"]

def settings_block(d):
    lines = []
    for k in sorted(d):
        v = d[k]
        if isinstance(v, list):
            lines.append("%s = (%s);" % (k, ", ".join(q(x) for x in v)))
        else:
            lines.append("%s = %s;" % (k, q(str(v))))
    return "{" + " ".join(lines) + "}"

def config(owner, name, s, base=None):
    cid = oid("config", owner, name)
    base_ref = ("baseConfigurationReference = %s; " % base) if base else ""
    add(cid, "{isa = XCBuildConfiguration; %sbuildSettings = %s; name = %s; }" % (base_ref, settings_block(s), name), name)
    return cid

def config_list(owner, ids, label):
    lid = oid("configlist", owner)
    add(lid, "{isa = XCConfigurationList; buildConfigurations = (%s); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }"
        % ", ".join(ids), label)
    return lid

COMMON = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
    "COPY_PHASE_STRIP": "NO", "ENABLE_STRICT_OBJC_MSGSEND": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SDKROOT": "iphoneos",
    "SWIFT_VERSION": "5.0", "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
}
proj_debug = dict(COMMON, **{"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
                             "ONLY_ACTIVE_ARCH": "YES", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
                             "SWIFT_OPTIMIZATION_LEVEL": "-Onone", "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"]})
proj_release = dict(COMMON, **{"DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO",
                               "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES"})
PROJ_LIST = config_list("project", [config("project", "Debug", proj_debug, XCCONFIG), config("project", "Release", proj_release, XCCONFIG)],
                        'Build configuration list for PBXProject "PandaTogether"')

APP_SETTINGS = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "PandaTogether/PandaTogether.entitlements", "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": "$(PT_TEAM_ID)", "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "PandaTogether/Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "$(PT_BUNDLE_ID)", "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1", "SUPPORTS_MACCATALYST": "NO",
}
WIDGET_SETTINGS = {
    "CODE_SIGN_ENTITLEMENTS": "PandaWidgets/PandaWidgets.entitlements", "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": "$(PT_TEAM_ID)", "GENERATE_INFOPLIST_FILE": "NO",
    "INFOPLIST_FILE": "PandaWidgets/Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
    "MARKETING_VERSION": "1.0", "PRODUCT_BUNDLE_IDENTIFIER": "$(PT_BUNDLE_ID).widgets", "PRODUCT_NAME": "$(TARGET_NAME)",
    "SKIP_INSTALL": "YES", "SWIFT_EMIT_LOC_STRINGS": "YES", "TARGETED_DEVICE_FAMILY": "1",
}
APP_LIST = config_list("app", [config("app", "Debug", APP_SETTINGS), config("app", "Release", APP_SETTINGS)],
                       'Build configuration list for PBXNativeTarget "PandaTogether"')
WIDGET_LIST = config_list("widget", [config("widget", "Debug", WIDGET_SETTINGS), config("widget", "Release", WIDGET_SETTINGS)],
                          'Build configuration list for PBXNativeTarget "PandaWidgetsExtension"')

add(APP_TARGET, '{isa = PBXNativeTarget; buildConfigurationList = %s; buildPhases = (%s, %s, %s, %s); buildRules = (); dependencies = (%s); name = PandaTogether; productName = PandaTogether; productReference = %s; productType = "com.apple.product-type.application"; }'
    % (APP_LIST, app_src, app_fw, app_res, EMBED_PHASE, DEPENDENCY, APP_PRODUCT), "PandaTogether")
add(WIDGET_TARGET, '{isa = PBXNativeTarget; buildConfigurationList = %s; buildPhases = (%s, %s, %s); buildRules = (); dependencies = (); name = PandaWidgetsExtension; productName = PandaWidgetsExtension; productReference = %s; productType = "com.apple.product-type.app-extension"; }'
    % (WIDGET_LIST, wid_src, wid_fw, wid_res, WIDGET_PRODUCT), "PandaWidgetsExtension")
add(PROJECT, '{isa = PBXProject; attributes = {BuildIndependentTargetsInParallel = 1; LastSwiftUpdateCheck = 1600; LastUpgradeCheck = 1600; TargetAttributes = {%s = {CreatedOnToolsVersion = 16.0; }; %s = {CreatedOnToolsVersion = 16.0; }; }; }; buildConfigurationList = %s; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = %s; productRefGroup = %s; projectDirPath = ""; projectRoot = ""; targets = (%s, %s); }'
    % (APP_TARGET, WIDGET_TARGET, PROJ_LIST, MAIN_GROUP, PRODUCTS_GROUP, APP_TARGET, WIDGET_TARGET), "Project object")

# ---------------------------------------------------------------- write
ORDER = ["PBXBuildFile", "PBXContainerItemProxy", "PBXCopyFilesBuildPhase", "PBXFileReference", "PBXFrameworksBuildPhase",
         "PBXGroup", "PBXNativeTarget", "PBXProject", "PBXResourcesBuildPhase", "PBXSourcesBuildPhase",
         "PBXTargetDependency", "XCBuildConfiguration", "XCConfigurationList"]
def isa_of(body):
    return body.split("isa = ", 1)[1].split(";", 1)[0]

out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {", ""]
for isa in ORDER:
    items = sorted((k, v) for k, v in objects.items() if isa_of(v[0]) == isa)
    if not items:
        continue
    out.append("/* Begin %s section */" % isa)
    for k, (body, comment) in items:
        out.append("\t\t%s%s = %s;" % (k, (" /* %s */" % comment) if comment else "", body))
    out.append("/* End %s section */" % isa)
    out.append("")
out += ["\t};", "\trootObject = %s /* Project object */;" % PROJECT, "}", ""]

# Self-check: every 24-hex reference must resolve to an object.
import re
text = "\n".join(out)
refs = set(re.findall(r"\b[0-9A-F]{24}\b", text))
missing = refs - set(objects)
if missing:
    sys.exit("unresolved object references: %s" % missing)
if text.count("{") != text.count("}") or text.count("(") != text.count(")"):
    sys.exit("unbalanced braces/parentheses")

os.makedirs(PROJ, exist_ok=True)
with open(os.path.join(PROJ, "project.pbxproj"), "w") as f:
    f.write(text)

# Shared scheme so "PandaTogether" appears immediately (and for xcodebuild in CI).
scheme_dir = os.path.join(PROJ, "xcshareddata", "xcschemes")
os.makedirs(scheme_dir, exist_ok=True)
ref = lambda tid, name, product: ('<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "%s" '
                                  'BuildableName = "%s" BlueprintName = "%s" ReferencedContainer = "container:PandaTogether.xcodeproj">'
                                  '</BuildableReference>' % (tid, product, name))
app_ref = ref(APP_TARGET, "PandaTogether", "PandaTogether.app")
scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {app_ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES"></TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {app_ref}
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
'''
with open(os.path.join(scheme_dir, "PandaTogether.xcscheme"), "w") as f:
    f.write(scheme)

print("wrote %s (%d objects; %d app + %d shared + %d widget Swift files)"
      % (os.path.relpath(PROJ), len(objects), len(APP_SOURCES), len(SHARED_SOURCES), len(WIDGET_SOURCES)))
