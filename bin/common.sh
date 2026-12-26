# Settings and helper functions shared by install.sh, uninstall.sh and bin/pureraw4.
# This file is "sourced" (loaded into another script), it is not run by itself.
#
# Based on https://github.com/significantwear395/dxo-linux (MIT licence), which does the
# same job for DxO PhotoLab 8.
# shellcheck shell=bash disable=SC2034

# ---- Where everything lives. Nothing is written outside your home folder. ------------
PR_HOME="${PR_HOME:-${XDG_DATA_HOME:-$HOME/.local/share}/pureraw4}"
PR_CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/pureraw4"
PR_LOGS="$PR_CACHE/logs"
PR_CUDA="$PR_HOME/cuda"                       # NVIDIA AI libraries (NVIDIA cards only)
PR_WINE_VER=11.21-staging
PR_WINE="$PR_HOME/wine-$PR_WINE_VER"
PR_EXE=PureRawv4.exe
PR_DIR_DEFAULT="$PR_HOME/prefix/drive_c/Program Files/DxO/DxO PureRAW 4"
mkdir -p "$PR_HOME" "$PR_LOGS" "$PR_CACHE/vkd3d" "$PR_CACHE/dxvk"

# ---- Wine: a private copy, separate from any Wine already on the system. -------------
export WINEPREFIX="$PR_HOME/prefix"           # the pretend "C: drive" lives in here
export WINEARCH=win64
export WINE="$PR_WINE/bin/wine"
export WINESERVER="$PR_WINE/bin/wineserver"
export PATH="$PR_WINE/bin:$PATH"
export WINEDEBUG="${WINEDEBUG:--all}"         # "-all" means: print no debug messages
# Stop Wine creating its own duplicate menu entries.
export WINEDLLOVERRIDES="winemenubuilder.exe=d"

# ---- Graphics translation layers (DXVK = Direct3D 9-11, vkd3d-proton = Direct3D 12) ---
export DXVK_LOG_LEVEL="${DXVK_LOG_LEVEL:-none}" DXVK_LOG_PATH="${DXVK_LOG_PATH:-none}"
export VKD3D_DEBUG="${VKD3D_DEBUG:-none}" VKD3D_SHADER_DEBUG="${VKD3D_SHADER_DEBUG:-none}"
export VKD3D_SHADER_CACHE_PATH="$PR_CACHE/vkd3d" DXVK_STATE_CACHE_PATH="$PR_CACHE/dxvk"
# Stops pop-up menus turning black.
export DXVK_CONFIG="d3d9.deferSurfaceCreation = True"
# DxO's built-in web pages (the "DxO Hub") stay blank under Wine without these.
export QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox --disable-gpu"
# PureRAW's welcome window is see-through. DXVK cannot draw see-through Direct3D windows and
# PureRAW crashes, so have Qt (its interface toolkit) draw with OpenGL instead. This affects
# the interface only; photo processing still uses Direct3D 12 or CUDA.
export QSG_RHI_BACKEND="${QSG_RHI_BACKEND:-opengl}"

# Folder PureRAW was installed to. Normally the default; otherwise search for it.
pr_find_dir() {
    PR_DIR="$PR_DIR_DEFAULT"
    [ -f "$PR_DIR/$PR_EXE" ] && return 0
    [ -d "$WINEPREFIX/drive_c" ] || return 0
    local hit
    hit="$(find "$WINEPREFIX/drive_c" -iname "$PR_EXE" -not -path '*/Temp/*' -print -quit 2>/dev/null)"
    if [ -n "$hit" ]; then PR_DIR="$(dirname "$hit")"; fi
    return 0
}

# Is PureRAW itself running? (Matches the Windows program, not a file that has its name.)
pr_running() { pgrep -u "$(id -u)" -f '^"?([A-Za-z]:\\.*\\)?PureRawv4\.exe' >/dev/null; }

# ---- Which graphics card is this? ----------------------------------------------------
# Sets GPU_VENDOR (nvidia | amd | intel | other | none), GPU_NAME, GPU_DRIVER, GPU_INDEX.
# "vulkaninfo --summary" prints one block per card. A separate (discrete) card beats a
# built-in one, so a laptop or a Ryzen desktop with two GPUs uses the powerful one.
pr_detect_gpu() {
    local line
    GPU_VENDOR=none GPU_NAME='' GPU_DRIVER='' GPU_INDEX=''
    line="$(vulkaninfo --summary 2>/dev/null | awk '
        function value(s) { sub(/^[^=]*= */, "", s); sub(/[ \t\r]+$/, "", s); return s }
        function finish(   score) {
            if (idx == "") return
            score = (type ~ /DISCRETE/) ? 3 : (type ~ /INTEGRATED/) ? 2 : (type ~ /CPU/) ? 0 : 1
            if (score > 0 && vendor == "0x10de") score += 0.5      # tie: prefer NVIDIA
            if (score > best) { best = score; out = idx "|" vendor "|" driver "|" name }
        }
        /^GPU[0-9]+:/              { finish(); idx = $1; gsub(/[^0-9]/, "", idx); type = vendor = driver = name = "" }
        /^[ \t]*vendorID[ \t]*=/   { vendor = value($0) }
        /^[ \t]*deviceType[ \t]*=/ { type = value($0) }
        /^[ \t]*deviceName[ \t]*=/ { name = value($0) }
        /^[ \t]*driverID[ \t]*=/   { driver = value($0) }
        END { finish(); print out }')" || true
    [ -n "$line" ] || return 0
    IFS='|' read -r GPU_INDEX GPU_VENDOR GPU_DRIVER GPU_NAME <<<"$line"
    case "$GPU_VENDOR" in
        0x10de) GPU_VENDOR=nvidia ;;
        0x1002) GPU_VENDOR=amd ;;
        0x8086) GPU_VENDOR=intel ;;
        *)      GPU_VENDOR=other ;;
    esac
}

# Show PureRAW only the card chosen above (it can otherwise pick the slow built-in one).
pr_use_gpu() {
    [ -n "$GPU_NAME" ] || return 0
    export DXVK_FILTER_DEVICE_NAME="${DXVK_FILTER_DEVICE_NAME:-$GPU_NAME}"
    export VKD3D_FILTER_DEVICE_NAME="${VKD3D_FILTER_DEVICE_NAME:-$GPU_NAME}"
}

# ---- Which AI engine runs DeepPRIME? -------------------------------------------------
#   cuda      NVIDIA only: the network runs as a normal Linux program. Fastest.
#   directml  every card: DxO's own engine, translated to Vulkan. Slower but universal.
# PURERAW_AI=directml or PURERAW_AI=cuda overrides the automatic choice.
pr_choose_ai() {
    PR_AI="${PURERAW_AI:-auto}"
    if [ "$PR_AI" = auto ]; then
        PR_AI=directml
        # The installer writes the card's name here once a real test on it has passed.
        # After swapping cards the name differs: run the installer again to re-test.
        if [ "$GPU_VENDOR" = nvidia ] && [ "$(cat "$PR_CUDA/verified" 2>/dev/null)" = "$GPU_NAME" ]; then
            PR_AI=cuda
        fi
    fi
}

# ---- Compatibility DLLs --------------------------------------------------------------
# Called by the installer and before every start, because a DxO update can undo them.
pr_install_shims() {
    local s="$PR_HOME/shims" ai=Microsoft.AI.MachineLearning
    cmp -s "$s/mscms.dll" "$PR_DIR/mscms.dll" || cp -f "$s/mscms.dll" "$PR_DIR/"
    cmp -s "$s/d3d9.dll"  "$PR_DIR/d3d9.dll"  || cp -f "$s/d3d9.dll"  "$PR_DIR/"
    [ -f "$PR_DIR/$ai.dll" ] || return 0
    # A file without our marker text is DxO's original: keep it as .orig.dll.
    if ! grep -qa 'winml-bridge: ' "$PR_DIR/$ai.dll"; then
        [ "$PR_AI" = cuda ] || return 0
        mv -f "$PR_DIR/$ai.dll" "$PR_DIR/$ai.orig.dll"
    fi
    if [ "$PR_AI" = cuda ]; then
        cmp -s "$s/$ai.dll" "$PR_DIR/$ai.dll" || cp -f "$s/$ai.dll" "$PR_DIR/$ai.dll"
    elif [ -f "$PR_DIR/$ai.orig.dll" ]; then
        mv -f "$PR_DIR/$ai.orig.dll" "$PR_DIR/$ai.dll"      # DirectML: put DxO's own file back
    fi
}

# PureRAW 4 can start itself with Windows. Under Wine that would launch a hidden second
# copy every time, so remove those entries.
pr_remove_autostart() {
    local key name
    for key in 'HKCU\Software\Microsoft\Windows\CurrentVersion\Run' \
               'HKLM\Software\Microsoft\Windows\CurrentVersion\Run' \
               'HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; do
        while IFS= read -r name; do
            "$WINE" reg delete "$key" /v "$name" /f >/dev/null 2>&1 </dev/null || true
        done < <("$WINE" reg query "$key" 2>/dev/null | tr -d '\r' | grep -i pureraw |
                 sed -n 's/^ \{4\}\(.*\) \{4\}REG_[A-Z_]* \{4\}.*/\1/p' || true)
    done
}

# Match the size of text and buttons to the desktop's scaling.
pr_sync_dpi() {
    local dpi stamp="$WINEPREFIX/.pureraw-dpi"
    dpi="${PURERAW_DPI:-$(xrdb -query 2>/dev/null | awk '/^Xft\.dpi:/ {printf "%d", $2; exit}')}"
    if [ -z "$dpi" ] || [ "$(cat "$stamp" 2>/dev/null)" = "$dpi" ]; then return 0; fi
    if "$WINE" reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$dpi" /f >/dev/null 2>&1 &&
       "$WINE" reg add 'HKCU\Software\Wine\Fonts' /v LogPixels /t REG_DWORD /d "$dpi" /f >/dev/null 2>&1
    then echo "$dpi" > "$stamp"; fi
}
