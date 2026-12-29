#!/bin/bash
set -eu
cd "$(dirname "$0")/../SourcesShared"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cat > "$work/Dependencies.swift" <<'SWIFT'
enum StremioServer { static let base = "http://127.0.0.1" }
enum PlaybackSettings { static let torrentsDisabled = false }
SWIFT
swiftc CoreModels.swift DiscoveryFilters.swift "$work/Dependencies.swift" ../Tests/DiscoveryChecks.swift -o "$work/check"
"$work/check"
