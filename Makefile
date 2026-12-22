# make install: builds c2c and links it into ~/.local/bin, it keeps using this folder
# make app: builds code2CAD.app in .build, which also keeps using this folder; drag it to Applications
PREFIX ?= $(HOME)/.local
APP = .build/code2CAD.app

.PHONY: install uninstall app simulation-tools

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

# Gmsh and CalculiX, which test how far a part bends, in a folder of their own: the viewer finds them there. They are
# programs under the GPL that Studio starts and doesn't contain. Gmsh is from PyPI, CalculiX from conda-forge through
# micromamba, which is removed after; about 160 MB. Delete the folder to remove them
TOOLS = $(HOME)/Library/Application Support/code2CAD/tools
MAMBA = https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-osx-$(if $(filter arm64,$(shell uname -m)),arm64,64)

simulation-tools:
	mkdir -p "$(TOOLS)"
	python3 -m venv --clear "$(TOOLS)/gmsh"
	"$(TOOLS)/gmsh/bin/pip" install --quiet --disable-pip-version-check "gmsh>=4.13,<6"
	curl -fsSL -o "$(TOOLS)/micromamba" "$(MAMBA)"
	chmod +x "$(TOOLS)/micromamba"
	rm -rf "$(TOOLS)/ccx"
	"$(TOOLS)/micromamba" create --yes --quiet --root-prefix "$(TOOLS)/mamba" --prefix "$(TOOLS)/ccx" --channel conda-forge --override-channels calculix
	rm -rf "$(TOOLS)/mamba" "$(TOOLS)/micromamba"
	"$(TOOLS)/gmsh/bin/python" -c "import gmsh; print('Gmsh', gmsh.__version__)"
	"$(TOOLS)/ccx/bin/ccx" -v || true  # it ends with an error after saying its version
	@echo "Installed in $(TOOLS)"
