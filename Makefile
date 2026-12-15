APP := build/Emberglow.app
SOURCES := Sources Tests Package.swift scripts

.DEFAULT_GOAL := help
.PHONY: help build test app run install selftest lint format screenshots icon clean

help: ## List the available targets
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

build: ## Compile a debug build
	swift build

test: ## Run the unit tests
	swift test

app: ## Build build/Emberglow.app
	./scripts/build-app.sh

run: app ## Build the app and launch it
	open $(APP)

install: app ## Build the app and copy it to /Applications
	rm -rf /Applications/Emberglow.app
	cp -R $(APP) /Applications/Emberglow.app

selftest: ## Check the display round trip on this Mac (changes the screen for a moment)
	swift run Emberglow --selftest --dithering --backlight --hold

lint: ## Check formatting
	swift format lint --strict --recursive $(SOURCES)

format: ## Reformat the sources in place
	swift format format --in-place --recursive $(SOURCES)

screenshots: ## Re-render the panel images in docs/
	swift run Emberglow --snapshot docs/panel.png --kelvin 2700 --brightness 0.8 --can-hold
	swift run Emberglow --snapshot docs/panel-schedule.png --schedule --time 21:30 --can-hold
	swift run Emberglow --snapshot docs/panel-flicker-free.png --kelvin 1900 --held 0.6

icon: ## Regenerate Resources/AppIcon.icns
	./scripts/make-icon.sh

clean: ## Remove build output
	swift package clean
	rm -rf build
