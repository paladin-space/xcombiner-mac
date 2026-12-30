#!/usr/bin/env python3
"""Generate a minimal Xcode project for XCombiner."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP_SOURCES = sorted((ROOT / "XCombiner").rglob("*.swift"))
TEST_SOURCES = sorted((ROOT / "XCombinerTests").rglob("*.swift"))

def uid(n: int) -> str:
    return f"{n:024X}"

ids = {
    "project": uid(1),
    "app_target": uid(2),
    "test_target": uid(3),
    "app_product": uid(4),
    "test_product": uid(5),
    "app_sources": uid(6),
    "test_sources": uid(7),
    "app_resources": uid(8),
    "app_frameworks": uid(9),
    "test_frameworks": uid(10),
    "main_group": uid(11),
    "app_group": uid(12),
    "test_group": uid(13),
    "products": uid(14),
    "project_configs": uid(15),
    "app_configs": uid(16),
    "test_configs": uid(17),
    "project_debug": uid(18),
    "project_release": uid(19),
    "app_debug": uid(20),
    "app_release": uid(21),
    "test_debug": uid(22),
    "test_release": uid(23),
    "helper_script": uid(24),
    "helper_ref": uid(25),
    "test_dependency": uid(26),
    "test_proxy": uid(27),
    "node_script": uid(28),
    "entitlements_ref": uid(29),
    "swiftterm_package": uid(30),
    "swiftterm_product": uid(31),
    "swiftterm_build": uid(32),
    "highlighter_package": uid(33),
    "highlighter_product": uid(34),
    "highlighter_build": uid(35),
}

file_ids = {}
build_ids = {}
next_id = 100
for path in APP_SOURCES + TEST_SOURCES:
    file_ids[path] = uid(next_id)
    next_id += 1
    build_ids[path] = uid(next_id)
    next_id += 1

def rel(path: Path) -> str:
    return str(path.relative_to(ROOT))

def pbx(value: str) -> str:
    if value and all(char.isalnum() or char in "._/" for char in value):
        return value
    return '"' + value.replace('"', '\\"') + '"'

objects = []

objects.append(f"""
		{ids['project']} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 2700;
				LastUpgradeCheck = 2700;
			}};
			buildConfigurationList = {ids['project_configs']} /* Build configuration list for PBXProject "XCombiner" */;
			compatibilityVersion = "Xcode 15.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (en, Base);
			mainGroup = {ids['main_group']};
			productRefGroup = {ids['products']} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			packageReferences = (
				{ids['swiftterm_package']} /* XCRemoteSwiftPackageReference "SwiftTerm" */,
				{ids['highlighter_package']} /* XCRemoteSwiftPackageReference "HighlighterSwift" */,
			);
			targets = (
				{ids['app_target']} /* XCombiner */,
				{ids['test_target']} /* XCombinerTests */,
			);
		}};
""")

app_children = "\n".join(f"\t\t\t\t{file_ids[p]} /* {p.name} */," for p in APP_SOURCES)
test_children = "\n".join(f"\t\t\t\t{file_ids[p]} /* {p.name} */," for p in TEST_SOURCES)

objects.append(f"""
		{ids['main_group']} = {{
			isa = PBXGroup;
			children = (
				{ids['app_group']} /* XCombiner */,
				{ids['test_group']} /* XCombinerTests */,
				{ids['helper_ref']} /* Helper */,
				{ids['entitlements_ref']} /* XCombiner.entitlements */,
				{ids['products']} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{ids['app_group']} /* XCombiner */ = {{
			isa = PBXGroup;
			children = (
{app_children}
			);
			name = XCombiner;
			sourceTree = "<group>";
		}};
		{ids['test_group']} /* XCombinerTests */ = {{
			isa = PBXGroup;
			children = (
{test_children}
			);
			name = XCombinerTests;
			sourceTree = "<group>";
		}};
		{ids['products']} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{ids['app_product']} /* XCombiner.app */,
				{ids['test_product']} /* XCombinerTests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
		{ids['helper_ref']} /* Helper */ = {{
			isa = PBXFileReference;
			lastKnownFileType = folder;
			path = Helper;
			sourceTree = "<group>";
		}};
		{ids['entitlements_ref']} /* XCombiner.entitlements */ = {{
			isa = PBXFileReference;
			lastKnownFileType = text.plist.entitlements;
			path = XCombiner/XCombiner.entitlements;
			sourceTree = "<group>";
		}};
		{ids['app_product']} /* XCombiner.app */ = {{
			isa = PBXFileReference;
			explicitFileType = wrapper.application;
			includeInIndex = 0;
			path = XCombiner.app;
			sourceTree = BUILT_PRODUCTS_DIR;
		}};
		{ids['test_product']} /* XCombinerTests.xctest */ = {{
			isa = PBXFileReference;
			explicitFileType = wrapper.cfbundle;
			includeInIndex = 0;
			path = XCombinerTests.xctest;
			sourceTree = BUILT_PRODUCTS_DIR;
		}};
""")

for path in APP_SOURCES + TEST_SOURCES:
    objects.append(f"""
		{file_ids[path]} /* {path.name} */ = {{
			isa = PBXFileReference;
			lastKnownFileType = sourcecode.swift;
			name = {pbx(path.name)};
			path = {pbx(rel(path))};
			sourceTree = "<group>";
		}};
		{build_ids[path]} /* {path.name} in Sources */ = {{
			isa = PBXBuildFile;
			fileRef = {file_ids[path]} /* {path.name} */;
		}};
""")

app_source_entries = "\n".join(f"\t\t\t\t{build_ids[p]} /* {p.name} in Sources */," for p in APP_SOURCES)
test_source_entries = "\n".join(f"\t\t\t\t{build_ids[p]} /* {p.name} in Sources */," for p in TEST_SOURCES)

objects.append(f"""
		{ids['app_sources']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{app_source_entries}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['test_sources']} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{test_source_entries}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['app_resources']} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['app_frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ids['swiftterm_build']} /* SwiftTerm in Frameworks */,
				{ids['highlighter_build']} /* Highlighter in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['test_frameworks']} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{ids['helper_script']} /* Copy Helper */ = {{
			isa = PBXShellScriptBuildPhase;
			alwaysOutOfDate = 1;
			buildActionMask = 2147483647;
			files = (
			);
			inputFileListPaths = (
			);
			inputPaths = (
			);
			name = "Copy Helper";
			outputFileListPaths = (
			);
			outputPaths = (
			);
			runOnlyForDeploymentPostprocessing = 0;
			shellPath = /bin/sh;
			shellScript = "set -euo pipefail\\nDEST=\\"$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/Helper\\"\\nmkdir -p \\"$DEST\\"\\nrsync -a --delete --exclude node_modules --exclude package-lock.json \\"$SRCROOT/Helper/\\" \\"$DEST/\\"\\nif [ -d \\"$SRCROOT/Helper/node_modules\\" ]; then rsync -a \\"$SRCROOT/Helper/node_modules\\" \\"$DEST/\\"; fi\\n";
		}};
		{ids['node_script']} /* Copy Node */ = {{
			isa = PBXShellScriptBuildPhase;
			alwaysOutOfDate = 1;
			buildActionMask = 2147483647;
			files = (
			);
			inputFileListPaths = (
			);
			inputPaths = (
			);
			name = "Copy Node";
			outputFileListPaths = (
			);
			outputPaths = (
			);
			runOnlyForDeploymentPostprocessing = 0;
			shellPath = /bin/sh;
			shellScript = "set -euo pipefail\\nSRC=\\"$SRCROOT/Vendor/node\\"\\nDEST=\\"$TARGET_BUILD_DIR/$EXECUTABLE_FOLDER_PATH/node\\"\\nif [ -x \\"$SRC\\" ]; then\\n  mkdir -p \\"$(dirname \\"$DEST\\")\\"\\n  if [ -e \\"$DEST\\" ]; then\\n    pids=$(/usr/sbin/lsof -t \\"$DEST\\" 2>/dev/null || true)\\n    if [ -n \\"$pids\\" ]; then kill $pids || true; sleep 0.2; fi\\n  fi\\n  cp \\"$SRC\\" \\"$DEST\\"\\n  chmod +x \\"$DEST\\"\\nfi\\n";
		}};
""")

objects.append(f"""
		{ids['app_target']} /* XCombiner */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['app_configs']} /* Build configuration list for PBXNativeTarget "XCombiner" */;
			buildPhases = (
				{ids['app_sources']} /* Sources */,
				{ids['app_frameworks']} /* Frameworks */,
				{ids['app_resources']} /* Resources */,
				{ids['helper_script']} /* Copy Helper */,
				{ids['node_script']} /* Copy Node */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = XCombiner;
			packageProductDependencies = (
				{ids['swiftterm_product']} /* SwiftTerm */,
				{ids['highlighter_product']} /* Highlighter */,
			);
			productName = XCombiner;
			productReference = {ids['app_product']} /* XCombiner.app */;
			productType = "com.apple.product-type.application";
		}};
		{ids['test_target']} /* XCombinerTests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {ids['test_configs']} /* Build configuration list for PBXNativeTarget "XCombinerTests" */;
			buildPhases = (
				{ids['test_sources']} /* Sources */,
				{ids['test_frameworks']} /* Frameworks */,
			);
			buildRules = (
			);
			dependencies = (
				{ids['test_dependency']} /* PBXTargetDependency */,
			);
			name = XCombinerTests;
			productName = XCombinerTests;
			productReference = {ids['test_product']} /* XCombinerTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		}};
""")

common_project = """
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				COPY_PHASE_STRIP = NO;
				ARCHS = arm64;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				SDKROOT = macosx;
				SWIFT_VERSION = 6.0;
"""

app_settings = """
				CODE_SIGN_ENTITLEMENTS = XCombiner/XCombiner.entitlements;
				CODE_SIGN_IDENTITY = "-";
				CODE_SIGN_STYLE = Manual;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_APP_SANDBOX = NO;
				ENABLE_HARDENED_RUNTIME = YES;
				GENERATE_INFOPLIST_FILE = YES;
				INFOPLIST_KEY_CFBundleDisplayName = XCombiner;
				MARKETING_VERSION = 0.1.0;
				INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.developer-tools";
				INFOPLIST_KEY_LSMinimumSystemVersion = "14.0";
				INFOPLIST_KEY_NSHumanReadableCopyright = "MIT License";
				LD_RUNPATH_SEARCH_PATHS = "@executable_path/../Frameworks";
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.xcombiner.macos;
				PRODUCT_NAME = XCombiner;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_STRICT_CONCURRENCY = complete;
				SWIFT_VERSION = 6.0;
				ENABLE_TESTABILITY = YES;
"""

test_settings = """
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGN_IDENTITY = "-";
				CODE_SIGN_STYLE = Manual;
				GENERATE_INFOPLIST_FILE = YES;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.xcombiner.macos.tests;
				PRODUCT_NAME = XCombinerTests;
				SWIFT_STRICT_CONCURRENCY = complete;
				SWIFT_VERSION = 6.0;
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/XCombiner.app/Contents/MacOS/XCombiner";
"""

def config_block(ident, name, settings):
    return f"""
		{ident} /* {name} */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{{settings}
			}};
			name = {name};
		}};
"""

objects.append(f"""
		{ids['test_proxy']} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {ids['project']} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {ids['app_target']};
			remoteInfo = XCombiner;
		}};
		{ids['test_dependency']} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {ids['app_target']} /* XCombiner */;
			targetProxy = {ids['test_proxy']} /* PBXContainerItemProxy */;
		}};
""")
objects.append(f"""
		{ids['swiftterm_build']} /* SwiftTerm in Frameworks */ = {{
			isa = PBXBuildFile;
			productRef = {ids['swiftterm_product']} /* SwiftTerm */;
		}};
		{ids['swiftterm_package']} /* XCRemoteSwiftPackageReference "SwiftTerm" */ = {{
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/migueldeicaza/SwiftTerm.git";
			requirement = {{
				kind = exactVersion;
				version = 1.99.6;
			}};
		}};
		{ids['swiftterm_product']} /* SwiftTerm */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {ids['swiftterm_package']} /* XCRemoteSwiftPackageReference "SwiftTerm" */;
			productName = SwiftTerm;
		}};
		{ids['highlighter_build']} /* Highlighter in Frameworks */ = {{
			isa = PBXBuildFile;
			productRef = {ids['highlighter_product']} /* Highlighter */;
		}};
		{ids['highlighter_package']} /* XCRemoteSwiftPackageReference "HighlighterSwift" */ = {{
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/smittytone/HighlighterSwift.git";
			requirement = {{
				kind = exactVersion;
				version = 4.0.0;
			}};
		}};
		{ids['highlighter_product']} /* Highlighter */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {ids['highlighter_package']} /* XCRemoteSwiftPackageReference "HighlighterSwift" */;
			productName = Highlighter;
		}};
""")
objects.append(config_block(ids["project_debug"], "Debug", common_project + "\n				SWIFT_OPTIMIZATION_LEVEL = \"-Onone\";\n				DEBUG_INFORMATION_FORMAT = dwarf;"))
objects.append(config_block(ids["project_release"], "Release", common_project + "\n				SWIFT_COMPILATION_MODE = wholemodule;"))
objects.append(config_block(ids["app_debug"], "Debug", app_settings))
objects.append(config_block(ids["app_release"], "Release", app_settings))
objects.append(config_block(ids["test_debug"], "Debug", test_settings))
objects.append(config_block(ids["test_release"], "Release", test_settings))

objects.append(f"""
		{ids['project_configs']} /* Build configuration list for PBXProject "XCombiner" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['project_debug']} /* Debug */,
				{ids['project_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['app_configs']} /* Build configuration list for PBXNativeTarget "XCombiner" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['app_debug']} /* Debug */,
				{ids['app_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{ids['test_configs']} /* Build configuration list for PBXNativeTarget "XCombinerTests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{ids['test_debug']} /* Debug */,
				{ids['test_release']} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
""")

pbx = """// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {
""" + "\n".join(objects) + f"""
	}};
	rootObject = {ids['project']} /* Project object */;
}}
"""

project_dir = ROOT / "XCombiner.xcodeproj"
project_dir.mkdir(exist_ok=True)
(project_dir / "project.pbxproj").write_text(pbx)

scheme_dir = project_dir / "xcshareddata" / "xcschemes"
scheme_dir.mkdir(parents=True, exist_ok=True)
(scheme_dir / "XCombiner.xcscheme").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2700" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{ids['app_target']}" BuildableName = "XCombiner.app" BlueprintName = "XCombiner" ReferencedContainer = "container:XCombiner.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{ids['test_target']}" BuildableName = "XCombinerTests.xctest" BlueprintName = "XCombinerTests" ReferencedContainer = "container:XCombiner.xcodeproj"/>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{ids['app_target']}" BuildableName = "XCombiner.app" BlueprintName = "XCombiner" ReferencedContainer = "container:XCombiner.xcodeproj"/>
   </LaunchAction>
</Scheme>
""")
print(f"Wrote project with {len(APP_SOURCES)} app sources and {len(TEST_SOURCES)} tests")
