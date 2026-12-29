#!/bin/sh
# Leaves out what is only needed to build Studio itself, so a visitor's machine is smaller
set -eu
cd /studio/.build
rm -rf repositories artifacts prebuilts Tests ./*-unknown-linux-gnu/release/ModuleCache
find ./*-unknown-linux-gnu/release -name '*.build' -type d -prune -exec rm -rf {} +
rm -rf checkouts/swift-syntax
cd /opt/swift/usr
rm -rf bin/*lldb* bin/docc bin/swift-format bin/wasm* bin/clangd bin/swift-build-sdk-interfaces lib/liblldb* lib/swift_static lib/swift/embedded share/doc share/docc
