#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc SourcesTVTopShelf/TopShelfSnapshot.swift Tests/TopShelfChecks.swift -o "$work/check"
"$work/check"
