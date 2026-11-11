#!/bin/bash
# Rebuilds every mouse drawing: trace each *-source.png, then combine it with its *.labels.json.
#   scripts/mouse-art/build-all.sh
set -e
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
swiftc -O -o "$work/vectorize" scripts/vectorize-line-art.swift
for labels in scripts/mouse-art/*.labels.json; do
  name=$(basename "$labels" .labels.json)
  gap=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1])).get('gap', 2))" "$labels")
  simplify=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1])).get('simplify', 0.45))" "$labels")
  "$work/vectorize" "scripts/mouse-art/$name-source.png" "$work/$name.json" "$work/$name-debug.png" "$gap" "$simplify" > /dev/null
  python3 scripts/mouse-art/build-art.py "$work/$name.json" "$labels" "App/Resources/MouseArt/$name.json" | sed "s/^/$name: /"
done
