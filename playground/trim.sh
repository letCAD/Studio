#!/bin/sh
# Leaves out what is only needed to build Studio itself, so a visitor's machine is smaller
set -eu
cd /studio/.build
rm -rf repositories artifacts prebuilts Tests ./*-unknown-linux-gnu/release/ModuleCache
find ./*-unknown-linux-gnu/release -name '*.build' -type d -prune -exec rm -rf {} +
rm -rf checkouts/swift-syntax ./*-unknown-linux-gnu/release/libOCCT.a checkouts/OCCTSwift/Scripts checkouts/OCCTSwift/docs checkouts/OCCTSwift/Tests
cd /opt/swift/usr
rm -rf bin/*lldb* bin/docc bin/swift-format bin/wasm* bin/clangd bin/swift-build-sdk-interfaces lib/liblldb* lib/swift_static lib/swift/embedded share/doc share/docc
# what editors, whole-program optimizing and the sanitizers need
rm -rf bin/sourcekit-lsp lib/libsourcekitdInProc.so lib/libclang.so* lib/libLTO.so* lib/clang/*/lib/linux/*san* lib/clang/*/lib/linux/*fuzzer* lib/clang/*/lib/linux/*xray* lib/clang/*/lib/linux/*memprof* lib/clang/*/lib/linux/*scudo*
strip bin/swift-package bin/swift-driver
