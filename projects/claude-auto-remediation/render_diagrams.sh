#!/usr/bin/env bash
# Render the flow diagrams (flow_*.puml, shared look in style.iuml) to .svg
# with PlantUML in Docker (xero has no Java). GitHub does not render .puml, so
# the README embeds the SVGs - commit them after an edit.
#   projects/claude-auto-remediation/render_diagrams.sh        # svg
#   projects/claude-auto-remediation/render_diagrams.sh png    # to look at
set -euo pipefail
cd "$(dirname "$0")"
fmt="${1:-svg}"
docker run --rm -u "$(id -u):$(id -g)" -e JAVA_TOOL_OPTIONS=-Duser.home=/tmp -v "$PWD:/data" -w /data \
  plantuml/plantuml:1.2024.7 "-t$fmt" ./flow_*.puml 2>&1 | grep -v JAVA_TOOL_OPTIONS || true
ls -la ./flow_*."$fmt"
