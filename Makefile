# Glide developer commands. Run from the repo root.
APP_BUILD_DIR := build/DerivedData/Build/Products/Debug
APP := build/Glide.app

.PHONY: project build run test verify-signing clean signing

signing:
	@test -f Config/Signing.xcconfig || scripts/setup-signing.sh

project: signing
	xcodegen generate --quiet

build: project
	xcodebuild -project Glide.xcodeproj -scheme Glide -configuration Debug \
		-destination "platform=macOS,arch=$$(uname -m)" \
		-derivedDataPath build/DerivedData -quiet build
	@rm -rf $(APP) && ditto $(APP_BUILD_DIR)/Glide.app $(APP)
	@echo "Built $(APP)"

# Always launches the copy at build/Glide.app, signed with the same identity,
# so macOS keeps the Accessibility and Input Monitoring grants between builds.
run: build
	@pkill -x Glide || true
	@sleep 0.3
	open $(APP)

# Unit tests, plus an optimized build of GlideKit: that's where the compiler's @_noLocks check
# proves the event-tap hot path never allocates or locks (upgrade 1).
test:
	swift test --package-path Packages/GlideKit
	swift build -c release --package-path Packages/GlideKit
	@echo "Hot path check passed (@_noLocks)"

verify-signing:
	@codesign --verify --strict $(APP) && echo "Signature OK"
	@codesign -dv --verbose=2 $(APP) 2>&1 | grep -E "Identifier=|TeamIdentifier=|Authority=Apple Development|Runtime"

clean:
	rm -rf build Glide.xcodeproj Packages/GlideKit/.build
