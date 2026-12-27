#!/bin/bash
# Build and install locally, without needing administrator privileges.
set -euo pipefail
cd "$(dirname "$0")"
destination="$HOME/Applications/Paste64.app"
if [[ -e "$destination" || -L "$destination" ]]; then
    echo "Paste64 is already installed at $destination." >&2
    echo "Quit and move the existing app to Trash before reinstalling." >&2
    exit 1
fi
bash build.sh
mkdir -p "$HOME/Applications"
ditto "$PWD/build/Paste64.app" "$destination"
codesign --verify --strict "$destination"
open "$destination"
printf '\nInstalled and opened: %s\n' "$destination"
