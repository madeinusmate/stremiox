#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc SourcesShared/{Theme,ThemeManager,ChipButtonStyle}.swift SourcesiOS/{BrowseLayout,FeaturedHeroView}.swift \
    Tests/BrowseLayoutChecks.swift -o "$work/browse-layout-checks"
"$work/browse-layout-checks"
