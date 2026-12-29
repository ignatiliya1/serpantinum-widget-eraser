#!/bin/sh
# Installs what auto mode needs (rembg, about 400 MB) into its own folder, in the versions it was tested
# with. Needs uv.
set -e
command -v uv >/dev/null || { echo "uv is missing, install it first (Arch: pacman -S uv)"; exit 1; }
env="${XDG_DATA_HOME:-$HOME/.local/share}/serpantinum/plugin-data/ignatiliya.widget-eraser/env"
[ -x "$env/bin/python" ] || uv venv -q --python 3.12 "$env"
VIRTUAL_ENV="$env" uv pip install -q -r "$(dirname "$0")/requirements.txt"
echo "done, auto mode works now (models download on first use)"
