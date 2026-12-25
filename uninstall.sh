#!/usr/bin/env bash
# Moves PureRAW 4 and everything install.sh added to the Trash. Photos are not touched.
set -eu
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=bin/common.sh
if [ -f "$HERE/common.sh" ]; then source "$HERE/common.sh"; else source "$HERE/bin/common.sh"; fi
echo "This moves PureRAW 4 to the Trash. It is installed in: $PR_HOME"
echo "First deactivate your licence inside PureRAW, or it may keep using one of your activations."
read -rp "Type yes to go ahead: " answer
[ "$answer" = yes ] || { echo "Nothing was changed."; exit 0; }
"$WINESERVER" -k 2>/dev/null || true
for item in "${XDG_DATA_HOME:-$HOME/.local/share}/applications/dxo-pureraw4.desktop" "$PR_CACHE" "$PR_HOME"; do
    if [ -e "$item" ]; then gio trash "$item"; fi
done
echo "Done. Empty the Trash to get the disk space back."
