# make install: builds c2c and links it into ~/.local/bin as letcad, and as c2c, its first name. It keeps using this folder
# make launcher: puts the letCAD Studio app in ~/Applications, or among the applications on Linux, which opens the browser viewer without a terminal and also keeps using this folder
# make app: builds the Mac app, also called letCAD Studio, in .build. It too keeps using this folder; drag it to Applications
PREFIX ?= $(HOME)/.local
APP = .build/letCAD Studio.app
APPLICATIONS ?= $(HOME)/Applications
LAUNCHER = $(APPLICATIONS)/letCAD Studio.app
# the Mac app has the same name: one that was dragged there isn't the launcher, and stays
MAC_APP = $(LAUNCHER)/Contents/MacOS/code2CADApp

# $(call same-swift,app): the app is told where this Swift is. With another one, such as Xcode's beside swift.org's, the first
# project opened would build OpenCascade and the viewer again. Homebrew's is a stand-in for while it installs
SWIFT = $(shell command -v swift)
define same-swift
	case "$(SWIFT)" in */Homebrew/shims/*) ;; *) plutil -insert StudioSwift -string "$(dir $(SWIFT))" "$(1)/Contents/Info.plist" ;; esac
endef

.PHONY: install publish-examples playground example-pictures uninstall launcher launcher-app app simulation-tools gmsh-tool calculix-tool

install:
	swift build --configuration release --product c2c
	mkdir -p "$(PREFIX)/bin"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/c2c"
	ln -sf "$(CURDIR)/.build/release/c2c" "$(PREFIX)/bin/letcad"
	.build/release/c2c prepare
	.build/release/c2c fetch-examples
	@echo "letcad installed in $(PREFIX)/bin, run it in a project folder"

# Makes the examples ready to open, for this version of Studio and this system, and puts them in the release Studio
# downloads them from, as GitHub does after a merge. It needs `gh`, signed in with access to the repository, and a few
# minutes. What it compiles stays in .build/ready-examples, so the next time is faster
READY = .build/ready-examples
publish-examples:
	swift build --configuration release --product c2c
	mkdir -p $(READY)
	.build/release/c2c make-examples $(READY)
	gh release view examples --repo letCAD/Studio >/dev/null 2>&1 || gh release create examples --repo letCAD/Studio --prerelease --title "Examples, ready to open" --notes "Studio downloads the one for its version by itself. There is nothing to install here."
	gh release upload examples "$$(ls -t $(READY)/*.tar.xz | head -n 1)" --clobber --repo letCAD/Studio
	.build/release/c2c fetch-examples

# Makes the machine of the online playground and publishes it, in a file named after the code it is made from: Vercel takes
# the one of the code it deploys, see playground/README.md. It is for arm64, as a Mac is. It needs Apple's `container`, from
# https://github.com/apple/container/releases, and `gh`, signed in with access to the repository. The last three are kept
playground: MACHINE = .build/$(shell playground/version.sh).tar.gz
playground:
	mkdir -p .build
	container system start
	container builder stop  # one that runs keeps its size, 2 GB at first, which is too little for Swift
	container build --cpus 8 --memory 8G --platform linux/arm64 -f playground/Dockerfile -t letcad-playground .
# not with `container export`: unpacked, its folders would be newer than what is compiled, and Studio would compile it again
	container run --rm --cpus 4 --platform linux/arm64 letcad-playground tar cz --one-file-system -C / . > $(MACHINE)
	gh release view playground --repo letCAD/Studio >/dev/null 2>&1 || gh release create playground --repo letCAD/Studio --prerelease --title "The online playground's machine" --notes "The online playground takes this by itself. There is nothing to install here."
	gh release upload playground $(MACHINE) --clobber --repo letCAD/Studio
	gh release view playground --repo letCAD/Studio --json assets --jq '.assets | sort_by(.createdAt) | reverse | .[3:][].name' | \
	  while read -r old; do gh release delete-asset playground "$$old" --yes --repo letCAD/Studio; done
	rm -f $(MACHINE)

# the examples' pictures on the start page, after one is added or looks different: all, or one with EXAMPLE=cube
example-pictures:
	mkdir -p Sources/StudioServer/viewer/examples
	set -e; for example in $(or $(EXAMPLE),$(notdir $(wildcard Examples/*))); do \
	  .build/release/c2c build Examples/$$example .build/picture-of-$$example --draft; \
	  .build/release/c2c picture Examples/$$example .build/picture-of-$$example Sources/StudioServer/viewer/examples/$$example.png; \
	  rm -rf .build/picture-of-$$example; \
	done

uninstall:
	rm -f "$(PREFIX)/bin/c2c" "$(PREFIX)/bin/letcad"
	[ -e "$(MAC_APP)" ] || rm -rf "$(LAUNCHER)"
	$(if $(ENTRY),rm -f "$(ENTRY)")

ifeq ($(shell uname -s),Linux)
# an entry among the desktop's applications, which opens a terminal: closing it stops Studio. A desktop doesn't know the
# PATH a terminal has, so Swift's folder goes along
ENTRY = $(or $(XDG_DATA_HOME),$(HOME)/.local/share)/applications/letcad-studio.desktop
launcher:
	mkdir -p "$(dir $(ENTRY))"
	printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=letCAD Studio' 'Comment=Write parts in Swift and see them change' \
	    'Exec=env "PATH=$(dir $(shell command -v swift)):/usr/local/bin:/usr/bin:/bin" "$(CURDIR)/.build/release/c2c" view --choose --from "$(CURDIR)/Examples"' \
	    'Icon=$(CURDIR)/docs/icon.svg' 'Terminal=true' 'Categories=Graphics;Engineering;' > "$(ENTRY)"
	@echo "letCAD Studio is among your applications"
else
# built on this Mac, so macOS opens it without asking whether to trust it. Homebrew, which has a sandbox of its own, sets STUDIO_SWIFT_FLAGS
launcher:
	@if [ -e "$(MAC_APP)" ]; then echo "letCAD Studio in $(APPLICATIONS) is the Mac app, it stays"; else $(MAKE) launcher-app; fi

launcher-app:
	swift build $(STUDIO_SWIFT_FLAGS) --configuration release --product StudioLauncher
	rm -rf "$(LAUNCHER)"
	mkdir -p "$(LAUNCHER)/Contents/MacOS" "$(LAUNCHER)/Contents/Resources"
	cp Sources/Launcher/Info.plist "$(LAUNCHER)/Contents/Info.plist"
	$(call same-swift,$(LAUNCHER))
	cp Sources/Launcher/icon.icns "$(LAUNCHER)/Contents/Resources/"
	cp .build/release/StudioLauncher "$(LAUNCHER)/Contents/MacOS/"
	codesign --force --sign - "$(LAUNCHER)"
	@echo "letCAD Studio is in $(APPLICATIONS)"
endif

# the app runs .build/release/c2c from this folder, so c2c keeps itself as the command the browser's Open comes back to
app:
	swift build --configuration release --product c2c
	swift build --configuration release --product code2CADApp
	.build/release/c2c prepare
	rm -rf "$(APP)" .build/code2CAD.app  # its first name
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Sources/App/Info.plist "$(APP)/Contents/Info.plist"
	$(call same-swift,$(APP))
	cp Sources/Launcher/icon.icns "$(APP)/Contents/Resources/"
	cp .build/release/code2CADApp "$(APP)/Contents/MacOS/"
	codesign --force --sign - "$(APP)"
	@echo "Built $(APP): open it, or drag it to Applications"

# Gmsh and CalculiX, which test how far a part bends, in a folder of their own: the viewer finds them there, and makes
# these targets itself when a test is run without them and the person agrees. They are programs under the GPL that Studio
# starts and doesn't contain. Gmsh is its makers' package on PyPI, CalculiX is from conda-forge through micromamba, which
# is removed after; about 160 MB, and 400 MB on Linux. Each is put in place when it is whole and works. Delete the folder to remove them
ifeq ($(shell uname -s),Linux)
TOOLS = $(or $(XDG_DATA_HOME),$(HOME)/.local/share)/code2CAD/tools
MAMBA_FOR = linux-$(if $(filter aarch64,$(shell uname -m)),aarch64,64)
else
TOOLS = $(HOME)/Library/Application Support/code2CAD/tools
MAMBA_FOR = osx-$(if $(filter arm64,$(shell uname -m)),arm64,64)
endif
MAMBA = https://github.com/mamba-org/micromamba-releases/releases/latest/download/micromamba-$(MAMBA_FOR)

simulation-tools: gmsh-tool calculix-tool
	@echo "Installed in $(TOOLS)"

# $(call conda,gmsh,package): the package from conda-forge, in the tool's folder.part
define conda
	rm -rf "$(TOOLS)/$(1).part"
	mkdir -p "$(TOOLS)/$(1).part"
	curl -fsSL -o "$(TOOLS)/$(1).part/micromamba" "$(MAMBA)"
	chmod +x "$(TOOLS)/$(1).part/micromamba"
	"$(TOOLS)/$(1).part/micromamba" create --yes --quiet --root-prefix "$(TOOLS)/$(1).part/mamba" --prefix "$(TOOLS)/$(1).part/$(1)" --channel conda-forge --override-channels $(2)
endef
# $(call place,gmsh): in its place, now that it is whole
define place
	rm -rf "$(TOOLS)/$(1)"
	mv "$(TOOLS)/$(1).part/$(1)" "$(TOOLS)/$(1)"
	rm -rf "$(TOOLS)/$(1).part"
endef

ifeq ($(shell uname -s),Linux)
ifeq ($(shell uname -m),x86_64)
# the same package, with the desktop's libraries it needs and a python of its own; conda-forge's own Gmsh takes 2.6 GB
gmsh-tool:
	@echo "PROGRESS	Installing Gmsh"
	$(call conda,gmsh,python=3.13 pip libglu libgl xorg-libxrender xorg-libxcursor xorg-libxft xorg-libxinerama xorg-libxfixes fontconfig)
	"$(TOOLS)/gmsh.part/gmsh/bin/python" -m pip install --quiet --disable-pip-version-check --root-user-action=ignore "gmsh>=4.13,<6"
	PATH="$(TOOLS)/gmsh.part/gmsh/bin:$$PATH" gmsh -version
	$(call place,gmsh)
else
# its makers have none for arm64, and Linux's own does as well
gmsh-tool:
	@command -v gmsh || { echo "Install Gmsh with your system's packages, such as: sudo apt install gmsh"; exit 1; }
endif
else
gmsh-tool:
	@echo "PROGRESS	Installing Gmsh"
	mkdir -p "$(TOOLS)"
	python3 -m venv --clear "$(TOOLS)/gmsh.part"
	"$(TOOLS)/gmsh.part/bin/python" -m pip install --quiet --disable-pip-version-check "gmsh>=4.13,<6"
	"$(TOOLS)/gmsh.part/bin/python" -c "import gmsh; print('Gmsh', gmsh.__version__)"
	rm -rf "$(TOOLS)/gmsh"
	mv "$(TOOLS)/gmsh.part" "$(TOOLS)/gmsh"
endif

calculix-tool:
	@echo "PROGRESS	Installing CalculiX"
	$(call conda,ccx,calculix)
	"$(TOOLS)/ccx.part/ccx/bin/ccx" -v | grep Version  # it ends with an error after saying its version
	$(call place,ccx)
