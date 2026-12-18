# make install: builds c2c and links it into ~/.local/bin, it keeps using this folder
PREFIX ?= $(HOME)/.local

.PHONY: install uninstall

install:
	swift build --configuration release --product c2c
	mkdir -p "$(PREFIX)/bin"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/c2c"
	@echo "c2c installed in $(PREFIX)/bin, run it in a project folder"

uninstall:
	rm -f "$(PREFIX)/bin/c2c"
