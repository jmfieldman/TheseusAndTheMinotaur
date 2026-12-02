# Theseus build orchestration. Mirrors WeatherShmeather's Makefile; see
# docs/engineering/ARCHITECTURE.md for when to run each target.

# Run `make` after every pull or branch switch.
dynamic:
	@$(MAKE) pulldeps
	@$(MAKE) format
	@$(MAKE) project

# Once per machine: tools, git hooks, then a normal `make`.
bootstrap:
	@git config --local core.hooksPath .githooks
	@brew install --quiet mint
	@mint bootstrap --link
	@ln -sf ~/.mint/bin/swiftformat /opt/homebrew/bin/swiftformat-mint
	@$(MAKE) modules
	@$(MAKE) dynamic

# Close the open project in Xcode, regenerate, and reopen.
project:
	@test $(shell osascript bin/kill-xcode.applescript "$(xcodeproj_path)" 2>/dev/null) && ($(MAKE) xcodegen && sleep 1 && open -g "$(xcodeproj_path)") || $(MAKE) xcodegen

xcodegen:
	@mint run xcodegen
	@mkdir -p Theseus.xcodeproj/project.xcworkspace/xcshareddata
	@cp bin/settings/WorkspaceSettings.xcsettings Theseus.xcodeproj/project.xcworkspace/xcshareddata/.

format:
	@echo "🔧 Formatting Swift files..."
	@git status -s --porcelain '*.swift' | grep -v -E '^(D.|.D) ' | sed s/^...// | sed 's/.* -> //' | grep -v -E '^(SDL|research|local)/' | tr '\n' '\0' | xargs -0 -r mint run swiftformat --quiet --config .swiftformat

formatAll:
	@echo "🔧 Formatting all Swift files..."
	@mint run swiftformat --quiet --config .swiftformat .

pulldeps:
	@mint run velocity pull-dependencies --abort-if-unchanged --verbose
	@mint run velocity generate-xcodegen-deps \
		--dependency-output-path local \
		--output-filename .project-dependencies.yml \
		--verbose

package:
	@mint run velocity generate-package \
		--regen-imports \
		--warnings-as-errors \
		--root-path Modules \
		--platforms ".iOS(.v26), .tvOS(.v26), .macCatalyst(.v26), .macOS(.v26)" \
		--swift-tools-version 6.2 \
		--dependency-output-path local \
		--verbose
	@mint run swiftformat --quiet Modules/Package.swift

imports:
	@mint run velocity generate-imports \
		--search-path Modules

injection:
	@mint run velocity generate-inject \
		--modules-path Modules \
		--output-file Modules/Injection/Injection/Injection.swift \
		--inject-main-actor \
		--verbose
	@mint run swiftformat --quiet Modules/Injection/Injection/Injection.swift

modules:
	@$(MAKE) imports
	@$(MAKE) injection
	@$(MAKE) resources
	@$(MAKE) package

resources:
	@mint run velocity generate-resources \
		--modules-path Modules \
		--swift-package Modules \
		--output-resource-manifest .cache/resource_manifest.txt
	@$(MAKE) format

# Run every module test target natively as Mac Catalyst (fast; no simulator).
# Override TEST_DESTINATION to run on a simulator instead.
# A watchdog kills the whole run after TEST_TIMEOUT seconds, and each test
# gets an execution-time allowance, so a hang fails fast instead of stalling.
test:
	@cd Modules && perl -e 'alarm shift; exec @ARGV' $(TEST_TIMEOUT) xcodebuild test -quiet \
		-scheme Modules-Package \
		-destination '$(TEST_DESTINATION)' \
		-collect-test-diagnostics never \
		-test-timeouts-enabled YES \
		-default-test-execution-time-allowance 60 \
		-maximum-test-execution-time-allowance 120 \
		CODE_SIGNING_ALLOWED=NO || (pkill -x xctest; exit 1)

# Engine performance benchmarks, built optimized (Release).
# Save each level's voxel scenery (Levels/<id>.voxels) after editing levels.
voxels:
	@for dir in "$(CURDIR)/Levels" "$(CURDIR)/Campaigns"; do \
		(cd Modules && TEST_RUNNER_THESEUS_VOXEL_EXPORT="$$dir" xcodebuild test -quiet \
			-scheme Modules-Package \
			-destination '$(TEST_DESTINATION)' \
			-only-testing:VoxelBoardTests/VoxelBoardExport \
			CODE_SIGNING_ALLOWED=NO) || exit 1; \
	done

# Build the climb's map segments that are missing or stale (Campaigns/<slug>/<zone>/map/).
# Force a rebuild with: bin/theseus-level maps Campaigns/<slug> --force [--preview DIR]
maps:
	@for dir in "$(CURDIR)"/Campaigns/*/; do \
		[ -f "$$dir/campaign.json" ] && bin/theseus-level maps "$$dir" || true; \
	done
	@$(MAKE) climb-images

# Bake the climb's browsing images that are missing or stale (Campaigns/<slug>/climb/),
# through the game's own scene on the Mac. FORCE=1 rebakes them all.
climb-images:
	@cd Modules && TEST_RUNNER_THESEUS_CLIMB_BAKE="$(CURDIR)/Campaigns" TEST_RUNNER_THESEUS_CLIMB_BAKE_FORCE="$(FORCE)" xcodebuild test -quiet \
		-scheme Modules-Package \
		-destination '$(TEST_DESTINATION)' \
		-only-testing:OverworldUITests/ClimbImageExport \
		CODE_SIGNING_ALLOWED=NO

# Score the climb's look against the artist mockups (docs/design/look-scorecard.md):
# image statistics of baked browsing strips, checked against bands measured on
# research/look-score/reference. STRIPS picks the zone's strips (default: the
# test campaign's stone zone). Run after `make climb-images`. SIM=<simulator id>
# scores a screenshot of the running app instead (what the player sees).
CAMPAIGN ?= test
STRIPS ?= 005 006 007 008
LOOK_TMP := $(CURDIR)/.build/look
look:
	@mkdir -p "$(LOOK_TMP)"
	@swiftc -O research/look-score/look.swift -o "$(LOOK_TMP)/look"
	@if [ -n "$(SIM)" ]; then \
		xcrun simctl io "$(SIM)" screenshot "$(LOOK_TMP)/screen.png" > /dev/null 2>&1; \
		"$(LOOK_TMP)/look" --tile 60 --targets "$(LOOK_TMP)/screen.png@0,420,1206,2560"; \
	else \
		files=""; for i in $(STRIPS); do \
			sips -s format png "Campaigns/$(CAMPAIGN)/climb/strip-$$i.heic" --out "$(LOOK_TMP)/strip-$$i.png" > /dev/null; \
			files="$$files $(LOOK_TMP)/strip-$$i.png"; \
		done; "$(LOOK_TMP)/look" --tile 64 --targets $$files; \
	fi

bench:
	@cd Modules && xcodebuild test -quiet \
		-scheme Modules-Package \
		-configuration Release \
		-destination '$(TEST_DESTINATION)' \
		-only-testing:LevelGeneratorTests/EngineBenchmarkTests \
		CODE_SIGNING_ALLOWED=NO

.PHONY: project xcodegen format formatAll modules package imports injection voxels maps look \
		resources test bench climb-images pulldeps dynamic bootstrap

xcodeproj_file := "Theseus.xcodeproj"
xcodeproj_path := $(abspath $(xcodeproj_file))
TEST_DESTINATION ?= platform=macOS,variant=Mac Catalyst
TEST_TIMEOUT ?= 300
