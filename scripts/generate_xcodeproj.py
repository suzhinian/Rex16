#!/usr/bin/env python3
"""Generate Rex.xcodeproj/project.pbxproj without Xcode/XcodeGen.

Creates a classic Xcode project (objectVersion 56, Xcode 14+) with:
- Rex app target (iOS 16.0)
- RexTests unit-test target
- folder references for Assets.xcassets, *.lproj and OfficialModules
"""
import hashlib
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJECT = "Rex"
BUNDLE_PREFIX = "tv.rexnow.app"
DEPLOYMENT = "16.0"


def uid(*parts):
    h = hashlib.md5(("::".join(parts)).encode("utf-8")).hexdigest()[:24].upper()
    return h


def pbx_quote(value):
    if value == "":
        return '""'
    safe = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_./$() ")
    if all(c in safe for c in value) and not value.startswith("//"):
        if any(c in value for c in " ./$()"):
            return '"' + value.replace('"', '\\"') + '"'
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def build_file(file_uid, comment, settings=None):
    s = "{%s} /* %s in Sources */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };\n" % (
        uid("build", file_uid, settings or ""), comment, file_uid, comment
    )
    return s


class Project:
    def __init__(self):
        self.file_refs = {}       # path -> uid
        self.build_files = []     # (uid, comment, file_uid, phase_kind)
        self.groups = []          # (uid, name, path, children, sourceTree)
        self.sources_phase_files = []
        self.resources_phase_files = []
        self.test_sources_phase_files = []
        self.test_resources_phase_files = []

    def add_file_ref(self, path, name=None, file_type="sourcecode.swift", source_tree="<group>", explicit=False):
        key = path
        if key in self.file_refs:
            return self.file_refs[key]
        file_uid = uid("fileref", path)
        self.file_refs[key] = file_uid
        self._last_ref = (file_uid, name or os.path.basename(path), file_type, source_tree, explicit)
        return file_uid

    def refs_section(self):
        lines = []
        for path, file_uid in sorted(self.file_refs.items(), key=lambda kv: kv[0].lower()):
            name = os.path.basename(path)
            file_type = self._type_for(path)
            explicit = False
            if path.endswith(".app"):
                file_type = "wrapper.application"; explicit = True; name = "Rex.app"
            elif path.endswith(".xctest"):
                file_type = "wrapper.cfbundle"; explicit = True; name = "RexTests.xctest"
            if explicit:
                lines.append('\t\t%s /* %s */ = {isa = PBXFileReference; explicitFileType = %s; includeInIndex = 0; path = %s; sourceTree = BUILT_PRODUCTS_DIR; };\n' % (file_uid, name, file_type, pbx_quote(name)))
            elif path.endswith(".xcassets"):
                lines.append('\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = %s; sourceTree = "<group>"; };\n' % (file_uid, name, pbx_quote(path)))
            elif file_type == "folder":
                lines.append('\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = folder; path = %s; sourceTree = "<group>"; };\n' % (file_uid, name, pbx_quote(path)))
            elif path.endswith((".plist", ".xcprivacy")):
                lines.append('\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = %s; sourceTree = "<group>"; };\n' % (file_uid, name, pbx_quote(path)))
            else:
                lines.append('\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = "<group>"; };\n' % (file_uid, name, file_type, pbx_quote(path)))
        return "".join(lines)

    @staticmethod
    def _type_for(path):
        if path.endswith(".swift"):
            return "sourcecode.swift"
        if path.endswith(".xcassets"):
            return "folder.assetcatalog"
        if path.endswith((".plist", ".xcprivacy")):
            return "text.plist.xml"
        if path.endswith(".js"):
            return "sourcecode.javascript"
        if path.endswith(".json"):
            return "text.json"
        if path.endswith(".png"):
            return "image.png"
        if path.endswith(".strings"):
            return "text.plist.strings"
        return "folder"


def collect_folder_group(project, folder_rel, group_name=None, phase="resources"):
    """Create a folder reference (single PBXFileReference) for directory folders like .lproj / OfficialModules."""
    file_uid = project.add_file_ref(folder_rel)
    project.file_refs[folder_rel] = file_uid
    bf_uid = uid("build", file_uid)
    if phase == "resources":
        project.resources_phase_files.append((bf_uid, os.path.basename(folder_rel), file_uid))
    return file_uid


def main():
    project = Project()

    # Product references
    app_product = uid("product", "Rex.app")
    test_product = uid("product", "RexTests.xctest")
    project.file_refs["Rex.app"] = app_product
    project.file_refs["RexTests.xctest"] = test_product

    # Source files
    swift_files = []
    for base, _, files in os.walk(os.path.join(ROOT, "Sources")):
        for f in sorted(files):
            if f.endswith(".swift"):
                rel = os.path.relpath(os.path.join(base, f), ROOT)
                swift_files.append(rel)
    swift_files.sort()
    src_children = []
    for rel in swift_files:
        file_uid = project.add_file_ref(rel)
        bf_uid = uid("build", file_uid)
        project.sources_phase_files.append((bf_uid, os.path.basename(rel), file_uid))
        src_children.append((file_uid, os.path.basename(rel)))

    test_files = []
    for base, _, files in os.walk(os.path.join(ROOT, "Tests")):
        for f in sorted(files):
            if f.endswith(".swift"):
                test_files.append(os.path.relpath(os.path.join(base, f), ROOT))
    test_files.sort()
    test_children = []
    for rel in test_files:
        file_uid = project.add_file_ref(rel)
        bf_uid = uid("build", file_uid)
        project.test_sources_phase_files.append((bf_uid, os.path.basename(rel), file_uid))
        test_children.append((file_uid, os.path.basename(rel)))

    # Resources
    resource_children = []
    res_dir = os.path.join(ROOT, "Resources")
    # Assets
    assets_rel = "Resources/Assets.xcassets"
    assets_uid = project.add_file_ref(assets_rel)
    assets_bf = uid("build", assets_uid)
    project.resources_phase_files.append((assets_bf, "Assets.xcassets", assets_uid))
    resource_children.append((assets_uid, "Assets.xcassets"))
    # Privacy manifest
    privacy_rel = "Resources/PrivacyInfo.xcprivacy"
    privacy_uid = project.add_file_ref(privacy_rel)
    privacy_bf = uid("build", privacy_uid)
    project.resources_phase_files.append((privacy_bf, "PrivacyInfo.xcprivacy", privacy_uid))
    resource_children.append((privacy_uid, "PrivacyInfo.xcprivacy"))
    # Info.plist ref only
    info_rel = "Resources/Info.plist"
    info_uid = project.add_file_ref(info_rel)
    resource_children.append((info_uid, "Info.plist"))
    # Localization folders & OfficialModules folder reference
    for folder in ["zh-Hans.lproj", "en.lproj", "OfficialModules"]:
        rel = "Resources/" + folder
        fuid = uid("folderref", rel)
        project.file_refs[rel] = fuid
        bf_uid = uid("build", fuid)
        project.resources_phase_files.append((bf_uid, folder, fuid))
        resource_children.append((fuid, folder))

    # Groups: top-level, Sources, Resources, Tests
    # We use flattened groups per top folder to keep the pbxproj straightforward while preserving paths.
    group_ids = {
        "main": uid("group", "main"),
        "products": uid("group", "products"),
        "sources": uid("group", "sources"),
        "resources": uid("group", "resources"),
        "tests": uid("group", "tests"),
    }

    def children_lines(children):
        return "".join("\t\t\t\t%s /* %s */,\n" % (u, c) for u, c in children)

    groups_section = []
    groups_section.append("""\t\t%s = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t%s /* Sources */,
\t\t\t\t%s /* Resources */,
\t\t\t\t%s /* Tests */,
\t\t\t\t%s /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t} /* main */;
""" % (group_ids["main"], group_ids["sources"], group_ids["resources"], group_ids["tests"], group_ids["products"]))
    groups_section.append("""\t\t%s /* Sources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tpath = Sources;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["sources"], children_lines([(u, n) for u, n in src_children])))
    groups_section.append("""\t\t%s /* Resources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tpath = Resources;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["resources"], children_lines([(u, n) for u, n in resource_children])))
    groups_section.append("""\t\t%s /* Tests */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tpath = Tests;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["tests"], children_lines([(u, n) for u, n in test_children])))
    groups_section.append("""\t\t%s /* Products */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t%s /* Rex.app */,
\t\t\t\t%s /* RexTests.xctest */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["products"], app_product, test_product))

    # Note: paths inside Sources group children need to be relative to Sources folder.
    # Our file references above were created with full relative paths (Sources/Core/...).
    # To keep paths valid, we make Sources/Resources/Tests groups path-less with child paths relative to project root.
    groups_section[1] = """\t\t%s /* Sources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tname = Sources;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["sources"], children_lines([(u, n) for u, n in src_children]))
    groups_section[2] = """\t\t%s /* Resources */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tname = Resources;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["resources"], children_lines([(u, n) for u, n in resource_children]))
    groups_section[3] = """\t\t%s /* Tests */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
%s\t\t\t);
\t\t\tname = Tests;
\t\t\tsourceTree = "<group>";
\t\t};
""" % (group_ids["tests"], children_lines([(u, n) for u, n in test_children]))

    # Build files sections by phase
    def buildfiles(entries, phase_label):
        out = []
        for bf_uid, name, file_uid in entries:
            out.append("\t\t%s /* %s in %s */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };\n" % (bf_uid, name, phase_label, file_uid, name))
        return "".join(out)

    all_build_files = (
        buildfiles(project.sources_phase_files, "Sources") +
        buildfiles(project.resources_phase_files, "Resources") +
        buildfiles(project.test_sources_phase_files, "Sources")
    )

    # Phases
    sources_phase = uid("phase", "sources")
    frameworks_phase = uid("phase", "frameworks")
    resources_phase = uid("phase", "resources")
    test_sources_phase = uid("phase", "test_sources")
    test_frameworks_phase = uid("phase", "test_frameworks")
    test_resources_phase = uid("phase", "test_resources")

    def phases_files(entries):
        return "".join("\t\t\t\t%s /* %s in %s */,\n" % (u, n, "Sources" if p == "src" else "Resources") for (u, n, _), p in entries)

    src_phase_files = "".join("\t\t\t\t%s /* %s in Sources */,\n" % (u, n) for u, n, _ in project.sources_phase_files)
    res_phase_files = "".join("\t\t\t\t%s /* %s in Resources */,\n" % (u, n) for u, n, _ in project.resources_phase_files)
    test_src_phase_files = "".join("\t\t\t\t%s /* %s in Sources */,\n" % (u, n) for u, n, _ in project.test_sources_phase_files)

    # Targets
    app_target = uid("target", "Rex")
    test_target = uid("target", "RexTests")
    proxy = uid("proxy", "Rex")
    dependency = uid("dependency", "Rex")

    project_build_config_list = uid("cfglist", "project")
    target_cfg_list = uid("cfglist", "Rex")
    test_cfg_list = uid("cfglist", "RexTests")
    project_debug = uid("cfg", "project", "Debug")
    project_release = uid("cfg", "project", "Release")
    target_debug = uid("cfg", "Rex", "Debug")
    target_release = uid("cfg", "Rex", "Release")
    test_debug = uid("cfg", "RexTests", "Debug")
    test_release = uid("cfg", "RexTests", "Release")

    pbxproj = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n\n"
    pbxproj += "/* Begin PBXBuildFile section */\n" + all_build_files + "/* End PBXBuildFile section */\n\n"
    pbxproj += "/* Begin PBXFileReference section */\n" + project.refs_section() + "/* End PBXFileReference section */\n\n"
    pbxproj += "/* Begin PBXGroup section */\n" + "".join(groups_section) + "/* End PBXGroup section */\n\n"

    pbxproj += """/* Begin PBXContainerItemProxy section */
\t\t%s /* PBXContainerItemProxy */ = {
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = %s /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = %s;
\t\t\tremoteInfo = Rex;
\t\t};
/* End PBXContainerItemProxy section */

/* Begin PBXNativeTarget section */
\t\t%s /* Rex */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget "Rex" */;
\t\t\tbuildPhases = (
\t\t\t\t%s /* Sources */,
\t\t\t\t%s /* Frameworks */,
\t\t\t\t%s /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = Rex;
\t\t\tproductName = Rex;
\t\t\tproductReference = %s /* Rex.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t};
\t\t%s /* RexTests */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget "RexTests" */;
\t\t\tbuildPhases = (
\t\t\t\t%s /* Sources */,
\t\t\t\t%s /* Frameworks */,
\t\t\t\t%s /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t\t%s /* PBXTargetDependency */,
\t\t\t);
\t\t\tname = RexTests;
\t\t\tproductName = RexTests;
\t\t\tproductReference = %s /* RexTests.xctest */;
\t\t\tproductType = "com.apple.product-type.bundle.unit-test";
\t\t};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t%s /* Project object */ = {
\t\t\tisa = PBXProject;
\t\t\tattributes = {
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 1500;
\t\t\t\tLastUpgradeCheck = 1500;
\t\t\t\tTargetAttributes = {
\t\t\t\t\t%s = {
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t};
\t\t\t\t\t%s = {
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t\tTestTargetID = %s;
\t\t\t\t\t};
\t\t\t\t};
\t\t\t};
\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject "Rex" */;
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = "zh-Hans";
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t\t"zh-Hans",
\t\t\t\t"zh-Hant",
\t\t\t\tja,
\t\t\t);
\t\t\tmainGroup = %s;
\t\t\tproductRefGroup = %s /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t%s /* Rex */,
\t\t\t\t%s /* RexTests */,
\t\t\t);
\t\t};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t%s /* Resources */ = {
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
%s\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t%s /* Resources */ = {
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t%s /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
%s\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t%s /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
%s\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXSourcesBuildPhase section */

/* Begin PBXFrameworksBuildPhase section */
\t\t%s /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
\t\t%s /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXTargetDependency section */
\t\t%s /* PBXTargetDependency */ = {
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = %s /* Rex */;
\t\t\ttargetProxy = %s /* PBXContainerItemProxy */;
\t\t};
/* End PBXTargetDependency section */
""" % (
        proxy, uid("project", "object"), app_target,
        app_target, target_cfg_list, sources_phase, frameworks_phase, resources_phase, app_product,
        test_target, test_cfg_list, test_sources_phase, test_frameworks_phase, test_resources_phase, dependency, test_product,
        uid("project", "object"), app_target, test_target, app_target, project_build_config_list,
        group_ids["main"], group_ids["products"], app_target, test_target,
        resources_phase, res_phase_files, test_resources_phase,
        sources_phase, src_phase_files, test_sources_phase, test_src_phase_files,
        frameworks_phase, test_frameworks_phase,
        dependency, app_target, proxy
    )

    project_debug_settings = """\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu11;
\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (
\t\t\t\t\t"DEBUG=1",
\t\t\t\t\t"$(inherited)",
\t\t\t\t);
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_STRICT_CONCURRENCY = minimal;
\t\t\t\tSWIFT_VERSION = 5.0;"""
    project_release_settings = """\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tCOPY_PHASE_STRIP = NO;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tENABLE_NS_ASSERTIONS = NO;
\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu11;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tMTL_ENABLE_DEBUG_INFO = NO;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t\tSWIFT_STRICT_CONCURRENCY = minimal;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tVALIDATE_PRODUCT = YES;"""
    target_common = """\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 7;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tENABLE_USER_SCRIPT_SANDBOXING = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = Resources/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = "$(inherited) @executable_path/Frameworks";
\t\t\t\tMARKETING_VERSION = 1.0.1;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = tv.rexnow.app.rebuild;
\t\t\t\tPRODUCT_NAME = Rex;
\t\t\t\tSUPPORTS_MACCATALYST = NO;
\t\t\t\tSWIFT_EMIT_LOC_STRINGS = NO;
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";"""
    test_common = """\t\t\t\tBUNDLE_LOADER = "$(TEST_HOST)";
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tDEVELOPMENT_TEAM = "";
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = tv.rexnow.app.rebuild.tests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTEST_HOST = "$(BUILT_PRODUCTS_DIR)/Rex.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Rex";"""

    configs = []
    configs.append("""\t\t%s /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t%s /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Release;
\t\t};
""" % (project_debug, project_debug_settings, project_release, project_release_settings))
    configs.append("""\t\t%s /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t%s /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Release;
\t\t};
""" % (target_debug, target_common, target_release, target_common))
    configs.append("""\t\t%s /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\t%s /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
%s
\t\t\t};
\t\t\tname = Release;
\t\t};
""" % (test_debug, test_common, test_release, test_common))

    pbxproj += "/* Begin XCBuildConfiguration section */\n" + "".join(configs) + "/* End XCBuildConfiguration section */\n\n"
    pbxproj += """/* Begin XCConfigurationList section */
\t\t%s /* Build configuration list for PBXProject "Rex" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t%s /* Debug */,
\t\t\t\t%s /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
\t\t%s /* Build configuration list for PBXNativeTarget "Rex" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t%s /* Debug */,
\t\t\t\t%s /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
\t\t%s /* Build configuration list for PBXNativeTarget "RexTests" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t%s /* Debug */,
\t\t\t\t%s /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};
/* End XCConfigurationList section */
\t};\n\trootObject = %s /* Project object */;\n}\n""" % (
        project_build_config_list, project_debug, project_release,
        target_cfg_list, target_debug, target_release,
        test_cfg_list, test_debug, test_release,
        uid("project", "object")
    )

    proj_dir = os.path.join(ROOT, PROJECT + ".xcodeproj")
    os.makedirs(proj_dir, exist_ok=True)
    with open(os.path.join(proj_dir, "project.pbxproj"), "w") as f:
        f.write(pbxproj)
    # Shared scheme so `xcodebuild -scheme Rex` works out of the box
    scheme_dir = os.path.join(proj_dir, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)
    scheme = """<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1500" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "%s" BuildableName = "Rex.app" BlueprintName = "Rex" ReferencedContainer = "container:Rex.xcodeproj"></BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "%s" BuildableName = "RexTests.xctest" BlueprintName = "RexTests" ReferencedContainer = "container:Rex.xcodeproj"></BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "%s" BuildableName = "Rex.app" BlueprintName = "Rex" ReferencedContainer = "container:Rex.xcodeproj"></BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "%s" BuildableName = "Rex.app" BlueprintName = "Rex" ReferencedContainer = "container:Rex.xcodeproj"></BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
""" % (app_target, test_target, app_target, app_target)
    with open(os.path.join(scheme_dir, "Rex.xcscheme"), "w") as f:
        f.write(scheme)
    print("Generated", proj_dir)


if __name__ == "__main__":
    main()
