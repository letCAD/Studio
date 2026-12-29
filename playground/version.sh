#!/bin/sh
# What the machine is made from, as one number: the same files make the same machine, on any branch and any computer.
# `make playground` names the machine after it, and Vercel looks for that name
set -eu
cd "$(dirname "$0")/.."
if command -v sha256sum >/dev/null; then sum=sha256sum; else sum="shasum -a 256"; fi
find Package.swift Package.resolved Sources Examples playground/Dockerfile playground/*.sh -type f \
  ! -name .DS_Store ! -path '*/.build/*' ! -path '*/out/*' ! -path '*/.swiftpm/*' ! -name check.sh | LC_ALL=C sort | tr '\n' '\0' | xargs -0 $sum | $sum | cut -c1-40
