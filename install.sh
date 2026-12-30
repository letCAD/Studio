#!/bin/sh
# Installs letCAD Studio and its examples on a Mac or on Linux:
#   curl -fsSL https://raw.githubusercontent.com/letCAD/Studio/main/install.sh | sh
# Run it again to update. STUDIO_DIR is the folder to install in, ~/letCAD-Studio by default.
# Nothing needs sudo. To remove it, run `make uninstall` in that folder, then delete it
set -eu

say() { printf '\n%s\n' "$*"; }
fail() { printf '\nFAILED: %s\n' "$*" >&2; exit 1; }

# Studio compiles each model, so it needs Swift and git. xcode-select is asked first: on a new Mac
# /usr/bin/swift and git only open Apple's installer
apple_tools() {
    if ! xcode-select -p >/dev/null 2>&1; then
        say "Studio needs Apple's command line tools, which are free. Click Install in the window that opens."
        echo "This goes on when they are installed. To stop, press Ctrl+C: you can run the same command again later."
        xcode-select --install >/dev/null 2>&1 || true  # it fails when its window is already open
        tries=0
        until xcode-select -p >/dev/null 2>&1 && swift --version >/dev/null 2>&1 && git --version >/dev/null 2>&1; do
            tries=$((tries + 1))
            [ "$tries" -le 720 ] || fail "Apple's command line tools are still not installed after an hour. Install them with: xcode-select --install"
            sleep 5
        done
    fi
    if older_than 2; then
        fail "Studio needs Swift 6.2 or later, and this Mac has $number in $(xcode-select -p). Update Xcode or its command line tools to version 26 or later in System Settings > General > Software Update or the App Store, then run this again."
    fi
}

# Swift 6.2 for Linux makes programs that crash on parts that hold others, so it has to be 6.3
linux_tools() {
    case "$(uname -m)" in x86_64 | aarch64) ;; *) fail "Studio needs a 64-bit Intel, AMD or ARM processor, and this is $(uname -m)." ;; esac
    missing=""
    for tool in git make curl; do command -v "$tool" >/dev/null 2>&1 || missing="$missing $tool"; done
    # for the 3MF files
    [ -f /usr/include/zlib.h ] || missing="$missing zlib1g-dev"
    [ -z "$missing" ] || fail "Studio needs$missing. On Ubuntu and Debian: sudo apt install$missing"
    how="https://www.swift.org/install/linux has the few commands to install it, about 1 GB. Then open a new terminal and run this again."
    command -v swift >/dev/null 2>&1 || fail "Studio compiles each model, so it needs Swift. $how"
    if older_than 3; then fail "Studio needs Swift 6.3 or later on Linux, and this computer has $number. $how"; fi
}

# whether Swift is older than 6.$1; its version is in $number
older_than() {
    # it can fail to start, such as with an Xcode whose licence isn't accepted yet
    version=$(swift --version 2>&1) || fail "Swift doesn't start: $version"
    number=$(printf '%s\n' "$version" | sed -n 's/.*Swift version \([0-9]*\.[0-9]*\).*/\1/p' | head -n 1)
    major=${number%%.*} minor=${number#*.}
    [ -n "$number" ] || fail "can't read Swift's version from: $version"
    [ "$major" -lt 6 ] || { [ "$major" -eq 6 ] && [ "$minor" -lt "$1" ]; }
}

download() {
    if [ -d "$dir/.git" ]; then
        say "Updating Studio in $dir"
        # main's history was replaced once, so an older copy can't fast-forward. It moves to the new one if its
        # commit was published, not made there. Both ways stop at an edited file that the update changes too
        git -C "$dir" fetch origin main || fail "couldn't download the update."
        if git -C "$dir" merge-base --is-ancestor HEAD origin/main || ! grep -q "$(git -C "$dir" rev-parse HEAD)" "$dir/.git/logs/refs/remotes/origin/main"; then
            git -C "$dir" merge --ff-only origin/main
        else
            git -C "$dir" reset --keep origin/main
        fi || fail "couldn't update $dir. If you changed the examples there, set your changes aside with: git -C \"$dir\" stash -u
Then run this again, and bring them back with: git -C \"$dir\" stash pop"
    elif [ -e "$dir" ]; then
        fail "$dir already exists and isn't Studio. Choose another folder: curl … | STUDIO_DIR=~/another-folder sh"
    else
        say "Downloading Studio and its examples to $dir"
        git clone --depth 1 "$repo" "$dir"
    fi
}

# a new computer doesn't look for commands in ~/.local/bin
add_to_path() {
    case ":$PATH:" in *":$HOME/.local/bin:"*) return ;; esac
    case "${SHELL:-}" in
        */zsh) profile="${ZDOTDIR:-$HOME}/.zshrc" ;;
        */bash) if [ "$system" = Linux ]; then profile="$HOME/.bashrc"; else profile="$HOME/.bash_profile"; fi ;;
        *) say "Add $HOME/.local/bin to your PATH to run letcad from any folder."; return ;;
    esac
    # shellcheck disable=SC2016  # written as it is, for the shell that reads the file
    line='export PATH="$HOME/.local/bin:$PATH"'
    grep -qxF "$line" "$profile" 2>/dev/null && return
    printf '\n# letCAD Studio'\''s letcad command\n%s\n' "$line" >>"$profile"
    say "Added ~/.local/bin to your PATH in $profile, for new terminal windows."
}

# the script goes on without the app: the letcad command does the same
add_app() {
    if make -C "$dir" launcher; then
        if [ "$system" = Linux ]; then app="or open letCAD Studio from your applications"; else app="or open letCAD Studio in the Applications folder of your home folder"; fi
    else
        app="the letCAD Studio app couldn't be built, but it isn't needed"
    fi
}

main() {
    repo="${STUDIO_REPO:-https://github.com/letCAD/Studio.git}"
    dir="${STUDIO_DIR:-$HOME/letCAD-Studio}"
    system=$(uname -s)
    case "$system" in Darwin | Linux) ;; *) fail "Studio runs on a Mac or on Linux. On Windows, run this in WSL." ;; esac
    # the name of the folder is how Swift tells Studio from the packages it uses
    case "$(basename "$dir" | tr '[:upper:]' '[:lower:]')" in
        letcad | occtswift | swift-syntax) fail "Studio's folder can't be called $(basename "$dir"), choose another name with STUDIO_DIR" ;;
    esac
    if [ "$system" = Linux ]; then linux_tools; else apple_tools; fi
    download
    dir=$(cd "$dir" && pwd)
    say "Building Studio. The first time takes several minutes and downloads OpenCascade, about 150 MB."
    make -C "$dir" install PREFIX="$HOME/.local"
    add_app
    add_to_path
    say "Studio is installed. Open your first model:"
    printf '\n    "%s" "%s"\n\n' "$HOME/.local/bin/letcad" "$dir/Examples/cube"
    echo "($app)"
    echo "In a new terminal window, letcad is enough. The other examples are in $dir/Examples."
}

# at the end, so a download that stops halfway runs nothing
main "$@"
