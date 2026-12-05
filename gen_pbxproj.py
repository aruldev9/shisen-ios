#!/usr/bin/env python3
"""Generate Shisen.xcodeproj/project.pbxproj for the Shisen iOS project.

Scans ~/workspace/shisen-ios/Shisen/ for source files and emits a valid
Xcode project file with deterministic UUIDs (md5 of the relative path).
No Xcode needed — run with python3.
"""
import hashlib
import os
import sys

ROOT = os.path.expanduser("~/workspace/shisen-ios")
SRC = os.path.join(ROOT, "Shisen")
PROJ = os.path.join(ROOT, "Shisen.xcodeproj")
PBXPROJ = os.path.join(PROJ, "project.pbxproj")

# (relative path, lastKnownFileType)
# NOTE: Info.plist is added separately below as a file reference only
# (it must NOT be in the Sources build phase).
GROUPS = {
    "": [],
    "Models": [],
    "Services": [],
    "Subtitles": [],
    "Store": [],
    "Themes": [],
    "Views": [],
}

for dirpath, _dirnames, filenames in os.walk(SRC):
    rel_dir = os.path.relpath(dirpath, SRC)
    for fn in sorted(filenames):
        if not fn.endswith(".swift"):
            continue
        group = "" if rel_dir == "." else rel_dir.replace(os.sep, "/")
        GROUPS.setdefault(group, []).append(fn)

# Extra files at project root level (file refs only, not built).
EXTRA_ROOT_FILES = ["README_IOS.md", "LICENSE"]


def uuid_for(key: str) -> str:
    """Deterministic 24-hex-char Xcode UUID."""
    return hashlib.md5(key.encode()).hexdigest()[:24].upper()


def file_type(name: str) -> str:
    if name.endswith(".swift"):
        return "sourcecode.swift"
    if name.endswith(".plist"):
        return "text.plist.xml"
    if name.endswith(".xcassets"):
        return "folder.assetcatalog"
    if name.endswith(".md"):
        return "text"
    return "text"


def ref_comment(path: str) -> str:
    return os.path.basename(path)


lines = []
lines.append("// !$*UTF8*$!")
lines.append("{")
lines.append("\tarchiveVersion = 1;")
lines.append("\tclasses = {")
lines.append("\t};")
lines.append("\tobjectVersion = 56;")
lines.append("\tobjects = {")

build_files = []   # (uuid, comment)
file_refs = {}     # rel path -> (uuid, comment)
group_uuids = {}   # group path -> uuid

# --- File references + build files -------------------------------------
swift_files = []   # rel paths
for group, files in sorted(GROUPS.items()):
    for fn in files:
        rel = f"{group}/{fn}" if group else fn
        swift_files.append(rel)

for rel in swift_files:
    ref = uuid_for("ref:" + rel)
    file_refs[rel] = (ref, ref_comment(rel))
    lines.append(f"\t\t{ref} /* {ref_comment(rel)} */ = {{isa = PBXFileReference; "
                 f"lastKnownFileType = {file_type(rel)}; name = {ref_comment(rel)}; "
                 f"path = {ref_comment(rel)}; sourceTree = \"<group>\"; }};")
    bf = uuid_for("build:" + rel)
    build_files.append((bf, ref_comment(rel)))
    lines.append(f"\t\t{bf} /* {ref_comment(rel)} in Sources */ = {{isa = PBXBuildFile; "
                 f"fileRef = {ref} /* {ref_comment(rel)} */; }};")

# Info.plist — file reference only, never a build file.
plist_ref = uuid_for("ref:Info.plist")
file_refs["Info.plist"] = (plist_ref, "Info.plist")
lines.append(f"\t\t{plist_ref} /* Info.plist */ = {{isa = PBXFileReference; "
             f"lastKnownFileType = text.plist.xml; name = Info.plist; "
             f"path = Info.plist; sourceTree = \"<group>\"; }};")

# Assets catalog
assets_ref = uuid_for("ref:Assets.xcassets")
file_refs["Assets.xcassets"] = (assets_ref, "Assets.xcassets")
lines.append(f"\t\t{assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; "
             f"lastKnownFileType = folder.assetcatalog; name = Assets.xcassets; "
             f"path = Assets.xcassets; sourceTree = \"<group>\"; }};")
assets_bf = uuid_for("build:Assets.xcassets")
lines.append(f"\t\t{assets_bf} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; "
             f"fileRef = {assets_ref} /* Assets.xcassets */; }};")

# Extra root files (README, LICENSE)
for fn in EXTRA_ROOT_FILES:
    ref = uuid_for("ref:" + fn)
    file_refs[fn] = (ref, fn)
    lines.append(f"\t\t{ref} /* {fn} */ = {{isa = PBXFileReference; "
                 f"lastKnownFileType = text; name = {fn}; path = ../{fn}; "
                 f"sourceTree = \"<group>\"; }};")

# --- Groups ------------------------------------------------------------
main_group = uuid_for("group:main")
shisen_group = uuid_for("group:Shisen")
products_group = uuid_for("group:Products")
app_ref = uuid_for("ref:product:Shisen.app")

for group in sorted(GROUPS.keys()):
    if group == "":
        continue
    group_uuids[group] = uuid_for("group:" + group)

# Subgroups first (they reference file refs).
for group in sorted(GROUPS.keys()):
    if group == "":
        continue
    gu = group_uuids[group]
    children = []
    for fn in GROUPS[group]:
        rel = f"{group}/{fn}"
        ref, comment = file_refs[rel]
        children.append(f"\t\t\t\t{ref} /* {comment} */,")
    lines.append(f"\t\t{gu} /* {group} */ = {{isa = PBXGroup; children = (")
    lines.extend(children)
    lines.append(f"\t\t\t); name = {group}; path = {group}; sourceTree = \"<group>\"; }};")

# Shisen group: root files + subgroups + Assets.xcassets
children = []
for fn in GROUPS[""]:
    ref, comment = file_refs[fn]
    children.append(f"\t\t\t\t{ref} /* {comment} */,")
children.append(f"\t\t\t\t{plist_ref} /* Info.plist */,")
for group in sorted(group_uuids.keys()):
    children.append(f"\t\t\t\t{group_uuids[group]} /* {group} */,")
children.append(f"\t\t\t\t{assets_ref} /* Assets.xcassets */,")
lines.append(f"\t\t{shisen_group} /* Shisen */ = {{isa = PBXGroup; children = (")
lines.extend(children)
lines.append("\t\t\t); name = Shisen; path = Shisen; sourceTree = \"<group>\"; };")

# Products group
lines.append(f"\t\t{products_group} /* Products */ = {{isa = PBXGroup; children = (")
lines.append(f"\t\t\t\t{app_ref} /* Shisen.app */,")
lines.append("\t\t\t); name = Products; sourceTree = \"<group>\"; };")

# Main group: Shisen + Products + extra root files
children = [f"\t\t\t\t{shisen_group} /* Shisen */,", f"\t\t\t\t{products_group} /* Products */,"]
for fn in EXTRA_ROOT_FILES:
    ref, comment = file_refs[fn]
    children.append(f"\t\t\t\t{ref} /* {comment} */,")
lines.append(f"\t\t{main_group} = {{isa = PBXGroup; children = (")
lines.extend(children)
lines.append("\t\t\t); sourceTree = \"<group>\"; };")

# --- Build phases ------------------------------------------------------
sources_phase = uuid_for("phase:sources")
frameworks_phase = uuid_for("phase:frameworks")
resources_phase = uuid_for("phase:resources")

lines.append(f"\t\t{sources_phase} /* Sources */ = {{isa = PBXSourcesBuildPhase; "
             f"buildActionMask = 2147483647; files = (")
for bf, comment in build_files:
    lines.append(f"\t\t\t\t{bf} /* {comment} in Sources */,")
lines.append("\t\t\t); runOnlyForDeploymentPostprocessing = 0; };")

lines.append(f"\t\t{frameworks_phase} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; "
             f"buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};")

lines.append(f"\t\t{resources_phase} /* Resources */ = {{isa = PBXResourcesBuildPhase; "
             f"buildActionMask = 2147483647; files = (")
lines.append(f"\t\t\t\t{assets_bf} /* Assets.xcassets in Resources */,")
lines.append("\t\t\t); runOnlyForDeploymentPostprocessing = 0; };")

# --- Target + project --------------------------------------------------
target_uuid = uuid_for("target:Shisen")
project_uuid = uuid_for("project:Shisen")
config_list_target = uuid_for("configlist:target")
config_list_project = uuid_for("configlist:project")
config_debug_target = uuid_for("config:target:Debug")
config_release_target = uuid_for("config:target:Release")
config_debug_project = uuid_for("config:project:Debug")
config_release_project = uuid_for("config:project:Release")

lines.append(f"\t\t{app_ref} /* Shisen.app */ = {{isa = PBXFileReference; "
             f"explicitFileType = wrapper.application; includeInIndex = 0; "
             f"path = Shisen.app; sourceTree = BUILT_PRODUCTS_DIR; }};")

lines.append(f"\t\t{target_uuid} /* Shisen */ = {{isa = PBXNativeTarget; "
             f"buildConfigurationList = {config_list_target} /* Build configuration list for PBXNativeTarget \"Shisen\" */; "
             f"buildPhases = (")
lines.append(f"\t\t\t\t{sources_phase} /* Sources */,")
lines.append(f"\t\t\t\t{frameworks_phase} /* Frameworks */,")
lines.append(f"\t\t\t\t{resources_phase} /* Resources */,")
lines.append("\t\t\t);")
lines.append("\t\t\tbuildRules = (")
lines.append("\t\t\t);")
lines.append("\t\t\tdependencies = (")
lines.append("\t\t\t);")
lines.append("\t\t\tname = Shisen;")
lines.append("\t\t\tproductName = Shisen;")
lines.append(f"\t\t\tproductReference = {app_ref} /* Shisen.app */;")
lines.append("\t\t\tproductType = \"com.apple.product-type.application\"; };")

lines.append(f"\t\t{project_uuid} /* Project object */ = {{isa = PBXProject; attributes = {{")
lines.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
lines.append("\t\t\t\tLastUpgradeCheck = 1500;")
lines.append("\t\t\t\tTargetAttributes = {")
lines.append(f"\t\t\t\t\t{target_uuid} = {{")
lines.append("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
lines.append("\t\t\t\t\t};")
lines.append("\t\t\t\t};")
lines.append("\t\t\t};")
lines.append(f"\t\t\tbuildConfigurationList = {config_list_project} /* Build configuration list for PBXProject \"Shisen\" */;")
lines.append("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
lines.append("\t\t\tdevelopmentRegion = en;")
lines.append("\t\t\thasScannedForEncodings = 0;")
lines.append("\t\t\tknownRegions = (")
lines.append("\t\t\t\ten,")
lines.append("\t\t\t\tBase,")
lines.append("\t\t\t);")
lines.append(f"\t\t\tmainGroup = {main_group};")
lines.append(f"\t\t\tproductRefGroup = {products_group} /* Products */;")
lines.append("\t\t\tprojectDirPath = \"\";")
lines.append("\t\t\tprojectRoot = \"\";")
lines.append("\t\t\ttargets = (")
lines.append(f"\t\t\t\t{target_uuid} /* Shisen */,")
lines.append("\t\t\t); };")

# --- Build configurations ----------------------------------------------
def fmt_setting(value):
    # Tuple/list values must be rendered as a real plist array:
    # ("$(inherited)", "@executable_path/Frameworks")
    # (NOT Python's repr, which wraps items in single quotes — invalid plist.)
    if isinstance(value, (tuple, list)):
        return "(" + ", ".join(fmt_setting(v) for v in value) + ")"
    return value


def build_config(uuid, name, settings, comment):
    lines.append(f"\t\t{uuid} /* {name} */ = {{isa = XCBuildConfiguration; buildSettings = {{")
    for key, value in settings.items():
        # An empty value would render as `KEY = ;` — invalid plist.
        # Real Xcode omits such keys (e.g. no SWIFT_ACTIVE_COMPILATION_CONDITIONS in Release).
        if value == "":
            continue
        lines.append(f"\t\t\t\t{key} = {fmt_setting(value)};")
    lines.append("\t\t\t};")
    lines.append(f"\t\t\tname = {name}; }};")

common_target = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1020503",
    "INFOPLIST_FILE": "Shisen/Info.plist",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "LD_RUNPATH_SEARCH_PATHS": (
        "\"$(inherited)\"",
        "\"@executable_path/Frameworks\"",
    ),
    "MARKETING_VERSION": "1.2.5",
    "PRODUCT_BUNDLE_IDENTIFIER": "id.shisen.app",
    "PRODUCT_NAME": "\"$(TARGET_NAME)\"",
    "SUPPORTS_MACCATALYST": "YES",
    "SWIFT_EMBED_LIBRARIES_WITH_INSTALL": "YES",
    "SWIFT_VERSION": "5.0",
    "TARGETED_DEVICE_FAMILY": "\"1,2,6\"",
}
debug_target = dict(common_target)
debug_target["DEBUG_INFORMATION_FORMAT"] = "dwarf"
release_target = dict(common_target)
release_target["DEBUG_INFORMATION_FORMAT"] = "\"dwarf-with-dsym\""

common_project = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ANALYZER_NONNULL": "YES",
    "CLANG_ANALYZER_NUMBER_OBJECT_CONVERSION": "YES_AGGRESSIVE",
    "CLANG_CXX_LANGUAGE_STANDARD": "\"gnu++20\"",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CLANG_ENABLE_OBJC_WEAK": "YES",
    "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
    "CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER": "YES",
    "CLANG_WARN_UNGUARDED_AVAILABILITY": "YES_AGGRESSIVE",
    "COPY_PHASE_STRIP": "NO",
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_TESTABILITY": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "GCC_DYNAMIC_NO_PIC": "NO",
    "GCC_NO_COMMON_BLOCKS": "YES",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "GCC_PREPROCESSOR_DEFINITIONS": (
        "\"DEBUG=1\"",
        "\"$(inherited)\"",
    ),
    "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
    "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
    "GCC_WARN_UNDECLARED_SELECTOR": "YES",
    "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
    "GCC_WARN_UNUSED_FUNCTION": "YES",
    "GCC_WARN_UNUSED_VARIABLE": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "LOCALIZATION_PREFS": "en",
    "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
    "MTL_FAST_MATH": "YES",
    "ONLY_ACTIVE_ARCH": "YES",
    "SDKROOT": "iphoneos",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
    "SWIFT_OPTIMIZATION_LEVEL": "\"-Onone\"",
}

build_config(config_debug_target, "Debug", debug_target, "target")
build_config(config_release_target, "Release", release_target, "target")
build_config(config_debug_project, "Debug", common_project, "project")
release_project = dict(common_project)
release_project["COPY_PHASE_STRIP"] = "YES"
release_project["DEBUG_INFORMATION_FORMAT"] = "\"dwarf-with-dsym\""
release_project["ENABLE_TESTABILITY"] = "NO"
release_project["GCC_OPTIMIZATION_LEVEL"] = "s"
release_project["MTL_ENABLE_DEBUG_INFO"] = "NO"
release_project["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = ""
release_project["SWIFT_OPTIMIZATION_LEVEL"] = "\"-O\""
del release_project["ONLY_ACTIVE_ARCH"]
build_config(config_release_project, "Release", release_project, "project")

# --- Configuration lists -----------------------------------------------
lines.append(f"\t\t{config_list_target} /* Build configuration list for PBXNativeTarget \"Shisen\" */ = {{")
lines.append("\t\t\tisa = XCConfigurationList;")
lines.append("\t\t\tbuildConfigurations = (")
lines.append(f"\t\t\t\t{config_debug_target} /* Debug */,")
lines.append(f"\t\t\t\t{config_release_target} /* Release */,")
lines.append("\t\t\t);")
lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
lines.append("\t\t\tdefaultConfigurationName = Release;")
lines.append("\t\t};")

lines.append(f"\t\t{config_list_project} /* Build configuration list for PBXProject \"Shisen\" */ = {{")
lines.append("\t\t\tisa = XCConfigurationList;")
lines.append("\t\t\tbuildConfigurations = (")
lines.append(f"\t\t\t\t{config_debug_project} /* Debug */,")
lines.append(f"\t\t\t\t{config_release_project} /* Release */,")
lines.append("\t\t\t);")
lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
lines.append("\t\t\tdefaultConfigurationName = Release;")
lines.append("\t\t};")

lines.append("\t};")
lines.append(f"\trootObject = {project_uuid} /* Project object */;")
lines.append("}")

os.makedirs(PROJ, exist_ok=True)
with open(PBXPROJ, "w") as f:
    f.write("\n".join(lines) + "\n")

print(f"Wrote {PBXPROJ}")
print(f"Swift files: {len(swift_files)}")
for rel in swift_files:
    print("  ", rel)
