# make install: builds c2c and links it into ~/.local/bin, it keeps using this folder
# make app: builds code2CAD.app in .build, which also keeps using this folder; drag it to Applications
PREFIX ?= $(HOME)/.local
APP = .build/code2CAD.app

.PHONY: install uninstall app

install:
	swift build --configuration release --product c2c
	mkdir -p "$(PREFIX)/bin"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/c2c"
	@echo "c2c installed in $(PREFIX)/bin, run it in a project folder"

uninstall:
	rm -f "$(PREFIX)/bin/c2c"

# the app runs .build/release/c2c from this folder, so c2c keeps itself as the command the browser's Open comes back to
app:
	swift build --configuration release --product c2c
	swift build --configuration release --product code2CADApp
	rm -rf "$(APP)"
	mkdir -p "$(APP)/Contents/MacOS"
	cp Sources/App/Info.plist "$(APP)/Contents/Info.plist"
	cp .build/release/code2CADApp "$(APP)/Contents/MacOS/"
	codesign --force --sign - "$(APP)"
	@echo "Built $(APP): open it, or drag it to Applications"
