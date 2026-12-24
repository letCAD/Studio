# make install: builds c2c and links it into ~/.local/bin as letcad, and as c2c, its first name. It keeps using this folder
# make launcher: puts the letCAD Studio app in ~/Applications, which opens the browser viewer without a terminal and also keeps using this folder
# make app: builds code2CAD.app in .build, which also keeps using this folder; drag it to Applications
PREFIX ?= $(HOME)/.local
APP = .build/code2CAD.app
APPLICATIONS ?= $(HOME)/Applications
LAUNCHER = $(APPLICATIONS)/letCAD Studio.app

.PHONY: install uninstall launcher app simulation-tools gmsh-tool calculix-tool

install:
	swift build --configuration release --product c2c
	mkdir -p "$(PREFIX)/bin"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/c2c"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/letcad"
	@echo "letcad installed in $(PREFIX)/bin, run it in a project folder"

uninstall:
	rm -f "$(PREFIX)/bin/c2c" "$(PREFIX)/bin/letcad"
	rm -rf "$(LAUNCHER)"

# built on this Mac, so macOS opens it without asking whether to trust it
launcher:
	swift build --configuration release --product StudioLauncher
	rm -rf "$(LAUNCHER)"
	mkdir -p "$(LAUNCHER)/Contents/MacOS" "$(LAUNCHER)/Contents/Resources"
	cp Sources/Launcher/Info.plist "$(LAUNCHER)/Contents/Info.plist"
	cp Sources/Launcher/icon.icns "$(LAUNCHER)/Contents/Resources/"
	cp .build/release/StudioLauncher "$(LAUNCHER)/Contents/MacOS/"
	codesign --force --sign - "$(LAUNCHER)"
	@echo "letCAD Studio is in $(APPLICATIONS)"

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

# Gmsh and CalculiX, which test how far a part bends, in a folder of their own: the viewer finds them there, and makes
# these targets itself when a test is run without them and the person agrees. They are programs under the GPL that Studio
# starts and doesn't contain. Gmsh is its makers' package on PyPI, CalculiX is from conda-forge through micromamba, which
# is removed after; about 160 MB. Each is put in place when it is whole and works. Delete the folder to remove them
TOOLS = $(HOME)/Library/Application Support/code2CAD/tools
MAMBA = https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-osx-$(if $(filter arm64,$(shell uname -m)),arm64,64)

simulation-tools: gmsh-tool calculix-tool
	@echo "Installed in $(TOOLS)"

gmsh-tool:
	@echo "PROGRESS	Installing Gmsh"
	mkdir -p "$(TOOLS)"
	python3 -m venv --clear "$(TOOLS)/gmsh.part"
	"$(TOOLS)/gmsh.part/bin/python" -m pip install --quiet --disable-pip-version-check "gmsh>=4.13,<6"
	"$(TOOLS)/gmsh.part/bin/python" -c "import gmsh; print('Gmsh', gmsh.__version__)"
	rm -rf "$(TOOLS)/gmsh"
	mv "$(TOOLS)/gmsh.part" "$(TOOLS)/gmsh"

calculix-tool:
	@echo "PROGRESS	Installing CalculiX"
	rm -rf "$(TOOLS)/ccx.part"
	mkdir -p "$(TOOLS)/ccx.part"
	curl -fsSL -o "$(TOOLS)/ccx.part/micromamba" "$(MAMBA)"
	chmod +x "$(TOOLS)/ccx.part/micromamba"
	"$(TOOLS)/ccx.part/micromamba" create --yes --quiet --root-prefix "$(TOOLS)/ccx.part/mamba" --prefix "$(TOOLS)/ccx.part/ccx" --channel conda-forge --override-channels calculix
	"$(TOOLS)/ccx.part/ccx/bin/ccx" -v | grep Version  # it ends with an error after saying its version
	rm -rf "$(TOOLS)/ccx"
	mv "$(TOOLS)/ccx.part/ccx" "$(TOOLS)/ccx"
	rm -rf "$(TOOLS)/ccx.part"
