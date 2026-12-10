#!/usr/bin/env bash
# Resolve the active webview_cef plugin macos/ directory from Flutter's
# .flutter-plugins-dependencies, expose a stable symlink inside Flutter/ephemeral
# for SwiftPM + Xcode build phases, and ensure CEF binaries/headers are prepared.
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_DIR="$(cd "${MACOS_DIR}/.." && pwd)"
DEPS_JSON="${APP_DIR}/.flutter-plugins-dependencies"

PLUGIN_MACOS=""
if [ -f "${DEPS_JSON}" ]; then
  PLUGIN_MACOS="$(/usr/bin/python3 -c '
import json, os, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
for p in data.get("plugins", {}).get("macos", []):
    if p.get("name") == "webview_cef":
        print(os.path.normpath(os.path.join(p["path"], "macos")))
        break
' "${DEPS_JSON}")"
fi

if [ -z "${PLUGIN_MACOS}" ] || [ ! -d "${PLUGIN_MACOS}" ]; then
  echo "error: could not locate webview_cef macos plugin directory from ${DEPS_JSON}" >&2
  exit 1
fi

EPHEMERAL_DIR="${MACOS_DIR}/Flutter/ephemeral"
mkdir -p "${EPHEMERAL_DIR}"
ln -sfn "${PLUGIN_MACOS}" "${EPHEMERAL_DIR}/webview_cef_dir"

bash "${PLUGIN_MACOS}/scripts/download_cef.sh"
