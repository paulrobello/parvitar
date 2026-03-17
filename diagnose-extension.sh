#!/bin/bash

# SPDX-License-Identifier: MIT
# Diagnostic script to check if the extension is properly embedded in the app bundle

echo "🔍 Parvitar Extension Bundle Diagnostic"
echo "========================================"
echo ""

# Find the app bundle
APP_PATH=$(find ~/Library/Developer/Xcode/DerivedData -name "Parvitar.app" -type d 2>/dev/null | head -1)

if [ -z "$APP_PATH" ]; then
    echo "❌ Could not find Parvitar.app in DerivedData"
    echo "   Try building the app first (⌘B in Xcode)"
    exit 1
fi

echo "✅ Found app at:"
echo "   $APP_PATH"
echo ""

# Check for SystemExtensions directory
SYSEXT_DIR="$APP_PATH/Contents/Library/SystemExtensions"

if [ ! -d "$SYSEXT_DIR" ]; then
    echo "❌ SystemExtensions directory does not exist!"
    echo "   Expected: $SYSEXT_DIR"
    echo ""
    echo "🔧 Fix: You need to add a Copy Files build phase to embed the extension"
    echo "   1. Select main app target → Build Phases"
    echo "   2. Add Copy Files phase"
    echo "   3. Set Destination: Wrapper"
    echo "   4. Set Subpath: Contents/Library/SystemExtensions"
    echo "   5. Add Extension target to the file list"
    exit 1
fi

echo "✅ SystemExtensions directory exists"
echo ""

# List contents
echo "📁 Contents of SystemExtensions:"
ls -la "$SYSEXT_DIR" 2>/dev/null || echo "   (empty)"
echo ""

# Check for extension bundle
EXT_BUNDLE=$(find "$SYSEXT_DIR" -name "*.systemextension" -type d 2>/dev/null | head -1)

if [ -z "$EXT_BUNDLE" ]; then
    echo "❌ No .systemextension bundle found in SystemExtensions directory!"
    echo ""
    echo "🔧 Possible causes:"
    echo "   1. Extension target is not being built"
    echo "   2. Extension target is not being copied to the app"
    echo "   3. Extension target has wrong package type"
    echo ""
    echo "Check Xcode:"
    echo "   1. Make sure Extension target exists and builds successfully"
    echo "   2. Extension Build Settings → Packaging → Product Name should be 'Extension'"
    echo "   3. Copy Files phase includes the Extension target"
    exit 1
fi

echo "✅ Found extension bundle:"
echo "   $EXT_BUNDLE"
echo ""

# Check Info.plist in extension
EXT_INFO_PLIST="$EXT_BUNDLE/Contents/Info.plist"

if [ ! -f "$EXT_INFO_PLIST" ]; then
    echo "❌ Extension Info.plist not found!"
    echo "   Expected: $EXT_INFO_PLIST"
    exit 1
fi

echo "✅ Extension Info.plist exists"
echo ""

# Read and display bundle identifier
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$EXT_INFO_PLIST" 2>/dev/null)

if [ -z "$BUNDLE_ID" ]; then
    echo "❌ Could not read CFBundleIdentifier from Info.plist"
    exit 1
fi

echo "📋 Extension Bundle Identifier: $BUNDLE_ID"
echo ""

# Check if it matches expected
EXPECTED_BUNDLE_ID="dev.probello.Parvitar.Extension"

if [ "$BUNDLE_ID" != "$EXPECTED_BUNDLE_ID" ]; then
    echo "❌ Bundle identifier MISMATCH!"
    echo "   Expected: $EXPECTED_BUNDLE_ID"
    echo "   Found:    $BUNDLE_ID"
    echo ""
    echo "🔧 Fix: Update Extension target's Bundle Identifier to match"
    exit 1
fi

echo "✅ Bundle identifier matches!"
echo ""

# Check for NSExtension configuration
NSExtension=$(/usr/libexec/PlistBuddy -c "Print :NSExtension:NSExtensionPointIdentifier" "$EXT_INFO_PLIST" 2>/dev/null)

if [ -z "$NSExtension" ]; then
    echo "❌ NSExtension configuration missing from Info.plist"
    echo ""
    echo "🔧 Fix: Add NSExtension dictionary to Info.plist"
    exit 1
fi

echo "✅ NSExtension point identifier: $NSExtension"
echo ""

# Check for CMIOExtension configuration
CMIOExtension=$(/usr/libexec/PlistBuddy -c "Print :CMIOExtension:CMIOExtensionMachServiceName" "$EXT_INFO_PLIST" 2>/dev/null)

if [ -z "$CMIOExtension" ]; then
    echo "⚠️  Warning: CMIOExtension configuration missing"
    echo "   This is required for camera extensions"
else
    echo "✅ CMIOExtension service name: $CMIOExtension"
fi
echo ""

# Check for executable
EXT_EXECUTABLE_NAME=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$EXT_INFO_PLIST" 2>/dev/null)
EXT_EXECUTABLE="$EXT_BUNDLE/Contents/MacOS/$EXT_EXECUTABLE_NAME"

if [ ! -f "$EXT_EXECUTABLE" ]; then
    echo "❌ Extension executable not found!"
    echo "   Expected: $EXT_EXECUTABLE"
    echo ""
    echo "🔧 Fix: Extension target is not building its executable"
    echo "   1. Check Extension target has Main.swift"
    echo "   2. Main.swift should be in Compile Sources build phase"
    exit 1
fi

echo "✅ Extension executable exists: $EXT_EXECUTABLE_NAME"
echo ""

# Check code signing
echo "🔏 Code Signing Info:"
codesign -dv "$EXT_BUNDLE" 2>&1 | grep -E "(Identifier|Authority|TeamIdentifier)" || echo "Could not read signing info"
echo ""

# Check entitlements
echo "🎫 Entitlements:"
codesign -d --entitlements :- "$EXT_BUNDLE" 2>/dev/null | plutil -p - 2>/dev/null || echo "Could not read entitlements"
echo ""

echo "========================================"
echo "✅ All checks passed!"
echo ""
echo "If installation still fails, check:"
echo "1. System Settings → Privacy & Security for pending approval"
echo "2. Console.app for detailed system logs"
echo "3. Make sure app is code signed with valid Developer ID"
