SHELL := /bin/bash

# Parvitar - macOS Virtual Camera Avatar Application
# Makefile with standard targets

SCHEME = Parvitar
PROJECT = Parvitar.xcodeproj
BUILD_DIR = build
CONFIGURATION = Debug
TEAM_ID = QMLVG482FY
EXTENSION_BUNDLE_ID = dev.probello.Parvitar.Extension

.PHONY: all build test lint fmt typecheck checkall clean pre-commit pre-commit-update generate install uninstall run extension-status extension-uninstall uninstall-extension extension-reset reset-extensions validate-extension-layout

# Default target
all: build

# Generate Xcode project from project.yml
generate:
	xcodegen generate

# Build the project
build: generate
	set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) \
		-derivedDataPath $(BUILD_DIR) build \
		-allowProvisioningUpdates 2>&1 | tail -20

# Build release
build-release: generate
	set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release \
		-derivedDataPath $(BUILD_DIR) build \
		-allowProvisioningUpdates 2>&1 | tail -20

# Run tests
test: generate
	set -o pipefail; xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) \
		-derivedDataPath $(BUILD_DIR) test \
		-allowProvisioningUpdates 2>&1 | tail -30

# Lint Swift code (install swiftlint first: brew install swiftlint)
lint:
	@if command -v swiftlint >/dev/null 2>&1; then \
		if [ -f .swiftlint.yml ]; then \
			swiftlint lint --config .swiftlint.yml; \
		else \
			swiftlint lint; \
		fi; \
	else \
		echo "swiftlint not installed. Run: brew install swiftlint"; \
	fi

# Format Swift code (install swiftformat first: brew install swiftformat)
fmt:
	@if command -v swiftformat >/dev/null 2>&1; then \
		swiftformat . --config .swiftformat 2>/dev/null || swiftformat .; \
	else \
		echo "swiftformat not installed. Run: brew install swiftformat"; \
	fi

# Type check (via build)
typecheck: build

# Validate that the extension is embedded in both legacy and macOS 26+ paths.
validate-extension-layout:
	@APP="$(BUILD_DIR)/Build/Products/$(CONFIGURATION)/Parvitar.app"; \
	LEGACY_DIR="$$APP/Contents/Library/SystemExtensions"; \
	NEW_DIR="$$APP/Contents/Extensions"; \
	if [ ! -d "$$APP" ]; then \
		echo "Built app not found at $$APP"; \
		exit 1; \
	fi; \
	LEGACY_EXT="$$(find "$$LEGACY_DIR" -maxdepth 1 -name '*.systemextension' -print -quit 2>/dev/null)"; \
	NEW_EXT="$$(find "$$NEW_DIR" -maxdepth 1 -name '*.systemextension' -print -quit 2>/dev/null)"; \
	if [ -z "$$LEGACY_EXT" ]; then \
		echo "Missing embedded extension in $$LEGACY_DIR"; \
		exit 1; \
	fi; \
	if [ -z "$$NEW_EXT" ]; then \
		echo "Missing embedded extension in $$NEW_DIR"; \
		exit 1; \
	fi; \
	echo "Extension embedding validated"; \
	echo " - Legacy: $$LEGACY_EXT"; \
	echo " - macOS 26+: $$NEW_EXT"

# Run all checks
checkall: fmt lint build validate-extension-layout test

# Run all pre-commit hooks against the whole tree
pre-commit:
	pre-commit run --all-files

# Update pinned pre-commit hook revisions
pre-commit-update:
	pre-commit autoupdate

# Clean build artifacts
clean:
	rm -rf $(BUILD_DIR)
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) clean 2>/dev/null || true

# Copy built app to /Applications (required for camera extension to work)
install: build
	@echo "Copying Parvitar.app to /Applications..."
	rm -rf "/Applications/Parvitar.app"
	ditto "$(BUILD_DIR)/Build/Products/$(CONFIGURATION)/Parvitar.app" "/Applications/Parvitar.app"
	xattr -cr "/Applications/Parvitar.app"
	@echo "Installed. You may need to approve the system extension in System Settings."

# Remove app from /Applications
uninstall:
	@echo "Removing Parvitar.app from /Applications..."
	rm -rf "/Applications/Parvitar.app"
	@echo "Uninstalled."

# Run the app (from /Applications so extension install works)
run: install
	@echo "Stopping any existing Parvitar processes..."
	pkill -x Parvitar 2>/dev/null || true
	@echo "Launching fresh instance from /Applications..."
	open -n "/Applications/Parvitar.app"

# Check extension status
extension-status:
	systemextensionsctl list 2>&1 | grep -i parvitar || echo "No Parvitar extension found"

# Uninstall (deactivate) the system extension
extension-uninstall:
	@echo "Requesting uninstall for $(EXTENSION_BUNDLE_ID)..."
	@if [ "$$(id -u)" -ne 0 ]; then \
		echo "Note: this may require admin rights. If uninstall fails, run: sudo make extension-uninstall"; \
	fi
	systemextensionsctl uninstall $(TEAM_ID) $(EXTENSION_BUNDLE_ID) || true
	@$(MAKE) extension-status

# Alias
uninstall-extension: extension-uninstall

# Reset system extension state (global) when install is stuck awaiting reboot
extension-reset:
	@echo "Resetting macOS system extension state..."
	@echo "Warning: this is global and affects all system extensions, not only Parvitar."
	@if [ "$$(id -u)" -ne 0 ]; then \
		echo "Note: this usually requires admin rights. If it fails, run: sudo make extension-reset"; \
	fi
	systemextensionsctl reset || true
	@$(MAKE) extension-status

# Alias
reset-extensions: extension-reset

# Open in Xcode
xcode: generate
	open $(PROJECT)
