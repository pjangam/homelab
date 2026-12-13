#!/usr/bin/env bash
# Render this folder's PlantUML diagrams to .svg with PlantUML in Docker (xero
# has no Java). GitHub does not render .puml, so docs embed the SVG - commit
# the output after an edit.
#   projects/spotifyd/render_diagrams.sh
set -euo pipefail
cd "$(dirname "$0")"
docker run --rm -u "$(id -u):$(id -g)" -e JAVA_TOOL_OPTIONS=-Duser.home=/tmp -v "$PWD:/data" -w /data \
  plantuml/plantuml:1.2024.7 -tsvg ./*.puml 2>&1 | grep -v JAVA_TOOL_OPTIONS || true
ls -la ./*.svg
