# Glyo developer commands. Run from the repo root.
APP_BUILD_DIR := build/DerivedData/Build/Products/Debug
APP := build/Glyo.app

.PHONY: project build run test verify-signing clean signing release release-dry

signing:
	@test -f Config/Signing.xcconfig || scripts/setup-signing.sh

project: signing
	xcodegen generate --quiet

build: project
	xcodebuild -project Glyo.xcodeproj -scheme Glyo -configuration Debug \
		-destination "platform=macOS,arch=$$(uname -m)" \
		-derivedDataPath build/DerivedData -quiet build
	@rm -rf $(APP) && ditto $(APP_BUILD_DIR)/Glyo.app $(APP)
	@echo "Built $(APP)"

# Always launches the copy at build/Glyo.app, signed with the same identity,
# so macOS keeps the Accessibility and Input Monitoring grants between builds.
run: build
	@pkill -x Glyo || true
	@sleep 0.3
	open $(APP)

# Unit tests, plus an optimized build of GlyoKit: that's where the compiler's @_noLocks check
# proves the event-tap hot path never allocates or locks (upgrade 1).
test:
	swift test --package-path Packages/GlyoKit
	swift build -c release --package-path Packages/GlyoKit
	@echo "Hot path check passed (@_noLocks)"

verify-signing:
	@codesign --verify --strict $(APP) && echo "Signature OK"
	@codesign -dv --verbose=2 $(APP) 2>&1 | grep -E "Identifier=|TeamIdentifier=|Authority=Apple Development|Runtime"

# Notarized DMG + update feed in build/release (docs/releasing.md). Never uploads anything.
release: signing
	scripts/release.sh

# Same build and checks, signed with Apple Development, no notarizing: runs on this Mac only.
release-dry: signing
	scripts/release.sh --dry

clean:
	rm -rf build Glyo.xcodeproj Packages/GlyoKit/.build
