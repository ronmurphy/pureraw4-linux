#!/usr/bin/env bash
# Installs DxO PureRAW 4 (Windows version) on Linux Mint 22 / 27 and other Ubuntu relatives.
#
#   ./install.sh                         find the DxO installer and set everything up
#   ./install.sh /path/to/installer.exe  use this DxO installer
#   ./install.sh --no-cuda               NVIDIA: skip the large AI download
#   ./install.sh --ignore-nvidia         use the other card if the NVIDIA one has no driver
#
# Safe to run again: finished steps are skipped and an installed PureRAW is kept.
set -Eeuo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=bin/common.sh
source "$HERE/bin/common.sh"

WANT_CUDA=1 IGNORE_NVIDIA=0 EXE=''
for arg in "$@"; do
    case "$arg" in
        --no-cuda) WANT_CUDA=0 ;;
        --ignore-nvidia) IGNORE_NVIDIA=1 ;;
        --help|-h) sed -n '2,9s/^# \{0,1\}//p' "$0"; exit 0 ;;
        -*)        echo "Unknown option: $arg" >&2; exit 2 ;;
        *)         EXE="$arg" ;;
    esac
done

LOG="$PR_LOGS/install.log"; : > "$LOG"
step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; echo "==> $*" >> "$LOG"; }
note() { printf '    %s\n' "$*"; echo "    $*" >> "$LOG"; }
warn() { printf '\033[1;33m    Note: %s\033[0m\n' "$*"; echo "WARN $*" >> "$LOG"; }
hold() { if [ -t 0 ]; then read -rp $'\nPress Enter to close. ' _ || true; fi; }
die()  { trap - ERR; printf '\n\033[1;31mStopped: %s\033[0m\n' "$*" >&2; echo "FAIL $*" >> "$LOG"; hold; exit 1; }
trap '[ "$BASH_SUBSHELL" -gt 0 ] || die "something failed on line $LINENO. Details are in $LOG"' ERR
reg()  { "$WINE" reg add "$@" /f >> "$LOG" 2>&1; }
settle() { timeout 120 "$WINESERVER" -w || true; }

# fetch URL SHA256 FILE: download once, and refuse a file that is not exactly as expected.
fetch() {
    local url="$1" sum="$2" out="$3"
    if [ -f "$out" ] && echo "$sum  $out" | sha256sum -c --status; then return 0; fi
    note "Downloading $(basename "$out")"
    curl -fL --retry 3 --progress-bar -o "$out.part" "$url" || die "could not download $url"
    echo "$sum  $out.part" | sha256sum -c --status || die "$(basename "$out") is damaged or has changed. Try again later."
    mv -f "$out.part" "$out"
}

[ "$(id -u)" -ne 0 ] || [ -n "${PR_ALLOW_ROOT:-}" ] || die "please run this as your normal user, without sudo."
[ "$(uname -m)" = x86_64 ] || die "this needs a 64-bit Intel or AMD computer."
[ -n "${DISPLAY:-}" ] || die "please run this from the desktop, not a text console."
if pr_running; then die "PureRAW is running. Close it first."; fi

# ------------------------------------------------------------------ 1. DxO's installer
step "Looking for the DxO PureRAW 4 installer"
pr_find_dir
if [ -z "$EXE" ] && [ ! -f "$PR_DIR/$PR_EXE" ]; then
    downloads="$(xdg-user-dir DOWNLOAD 2>/dev/null || echo "$HOME/Downloads")"
    desktop="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"
    for d in "$HERE" "$HERE/.." "$downloads" "$desktop"; do
        [ -d "$d" ] || continue
        EXE="$(find "$d" -maxdepth 1 -type f -iname '*pureraw*4*.exe' -print -quit)"
        if [ -n "$EXE" ]; then break; fi
    done
    if [ -z "$EXE" ] && command -v zenity >/dev/null; then
        EXE="$(zenity --file-selection --title='Choose DxO_PureRaw_v4.exe' --file-filter='*.exe *.EXE' 2>/dev/null || true)"
    fi
    [ -n "$EXE" ] || die "put DxO_PureRaw_v4.exe in your Downloads folder and run this again."
fi
if [ -n "$EXE" ]; then
    [ -f "$EXE" ] || die "file not found: $EXE"
    EXE="$(readlink -f "$EXE")"
    [ "$(head -c2 "$EXE" | tr -d '\0')" = MZ ] || die "$EXE is not a Windows program (incomplete download?)."
    note "Using $EXE"
else
    note "PureRAW 4 is already installed; refreshing the parts around it."
fi

# ------------------------------------------------------------------ 2. Mint packages
step "Checking for the system tools this needs"
if command -v apt-get >/dev/null; then
    missing=()
    for p in curl zstd xz-utils unzip cabextract zenity icoutils pciutils vulkan-tools mesa-vulkan-drivers \
             libvulkan1 libxkbregistry0 x11-xserver-utils desktop-file-utils procps; do
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'ok installed' || missing+=("$p")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        note "Installing: ${missing[*]}"
        note "Mint will ask for your password. Nothing appears while you type it; that is normal."
        sudo apt-get update || warn "apt update reported a problem; carrying on."
        sudo apt-get install -y "${missing[@]}" || die "the system tools could not be installed."
    fi
else
    for c in curl zstd xz unzip cabextract vulkaninfo wrestool xrdb lspci; do
        command -v "$c" >/dev/null || die "'$c' is missing. Install it with your package manager."
    done
fi

# ------------------------------------------------------------------ 3. Graphics card
step "Looking at your graphics card"
pr_detect_gpu
pci="$(lspci 2>/dev/null | grep -Ei 'vga|3d controller|display' || true)"
echo "$pci" >> "$LOG"
if [ "$IGNORE_NVIDIA" = 0 ] && grep -qi nvidia <<<"$pci" &&
   { [ "$GPU_VENDOR" != nvidia ] || [ "$GPU_DRIVER" != DRIVER_ID_NVIDIA_PROPRIETARY ]; }; then
    die "there is an NVIDIA card, but NVIDIA's own driver is not active.
Open Menu > Driver Manager, choose the driver marked 'recommended', restart the
computer, then run this installer again."
fi
if [ "$GPU_VENDOR" = none ]; then
    die "no usable graphics card was found. Install all updates in Update Manager, restart, and try again."
fi
note "Found: $GPU_NAME ($GPU_VENDOR)"
# DXVK 3 refuses to start on drivers without this feature, so check before going further.
if ! vulkaninfo 2>/dev/null | awk -v want="GPU$GPU_INDEX:" '
        /^GPU[0-9]+:/ { here = ($1 == want) } here && /VK_KHR_maintenance6/ { ok = 1 } END { exit !ok }'; then
    if [ "$GPU_VENDOR" = nvidia ]; then
        die "the NVIDIA driver is too old. Open Menu > Driver Manager, choose the newest
driver offered there, restart, and run this again."
    fi
    die "the graphics driver is too old. Install all updates in Update Manager, restart, and run this again."
fi
USE_CUDA=0
if [ "$GPU_VENDOR" = nvidia ] && [ "$WANT_CUDA" = 1 ]; then
    USE_CUDA=1; note "AI engine: NVIDIA CUDA (fastest), with DirectML as the backup."
else
    note "AI engine: DirectML, DxO's own engine."
fi

need=12; if [ "$USE_CUDA" = 1 ]; then need=20; fi
free_gb=$(( $(df -Pk "$PR_HOME" | awk 'NR==2 {print $4}') / 1048576 ))
[ "$free_gb" -ge "$need" ] || die "about $need GB of free disk space is needed, and only $free_gb GB is free."

# ------------------------------------------------------------------ 4. Wine + graphics
# Everything downloaded is kept here, so running this again does not download it twice.
DL="$PR_CACHE/downloads"; mkdir -p "$DL/unpacked"
GH=https://github.com
step "Wine and graphics layers (about 110 MB)"
if [ ! -f "$PR_WINE/.complete" ]; then
    fetch "$GH/Kron4ek/Wine-Builds/releases/download/11.21/wine-$PR_WINE_VER-amd64-wow64.tar.xz" \
          a70a9691c42e35f32bab8a8a2deb8f0321aa3081b393c73575727ca76fa503ab "$DL/wine-$PR_WINE_VER.tar.xz"
    mkdir -p "$PR_WINE"
    tar xJf "$DL/wine-$PR_WINE_VER.tar.xz" -C "$PR_WINE" --strip-components=1
    touch "$PR_WINE/.complete"
fi
fetch "$GH/doitsujin/dxvk/releases/download/v3.1.1/dxvk-3.1.1.tar.gz" \
      40565b4a724aadc4433fa4e010b4b23916d9b1f1baeee64e17186db94f54e608 "$DL/dxvk-3.1.1.tar.gz"
fetch "$GH/HansKristian-Work/vkd3d-proton/releases/download/v3.1/vkd3d-proton-3.1.tar.zst" \
      b85ea8219b71093a3924913dd7aae6172333dc0c069983ed510816d67f02120b "$DL/vkd3d-proton-3.1.tar.zst"
fetch https://raw.githubusercontent.com/Winetricks/winetricks/20260125/src/winetricks \
      431f82fc74000e6c864409f1d8fb495d696c03928808e3e8acffc45179312a7b "$DL/winetricks"

step "Installing the launcher"
mkdir -p "$PR_HOME/bin" "$PR_HOME/shims"
cp -f "$HERE/bin/common.sh" "$HERE/bin/pureraw4" "$HERE/uninstall.sh" "$PR_HOME/bin/"
cp -f "$HERE"/prebuilt/* "$PR_HOME/shims/"
chmod +x "$PR_HOME/bin/pureraw4" "$PR_HOME/bin/uninstall.sh" "$PR_HOME/shims/dxo-inferd"

step "Creating the Windows environment"
if [ ! -f "$WINEPREFIX/system.reg" ]; then
    # Skip Wine's own .NET and HTML engines: Microsoft's .NET goes in below.
    WINEDLLOVERRIDES="mscoree,mshtml=;$WINEDLLOVERRIDES" "$WINE" wineboot -i >> "$LOG" 2>&1
    settle
fi
# Optional Microsoft parts. One failing is not fatal, so report it and carry on.
for verb in dotnet48 vcrun2022 d3dcompiler_47 corefonts; do
    if [ -f "$PR_HOME/.done-$verb" ]; then continue; fi
    note "Adding Microsoft component: $verb"
    if [ "$verb" = dotnet48 ]; then note "(this one is slow and may look stuck; let it finish)"; fi
    if bash "$DL/winetricks" --unattended "$verb" >> "$LOG" 2>&1; then touch "$PR_HOME/.done-$verb"
    else warn "$verb did not install. PureRAW may still work; run this installer again to retry."; fi
done
"$WINE" winecfg -v win10 >> "$LOG" 2>&1      # the .NET step lowers the Windows version
settle

note "Graphics layers"
tar xzf "$DL/dxvk-3.1.1.tar.gz" -C "$DL/unpacked"
tar --zstd -xf "$DL/vkd3d-proton-3.1.tar.zst" -C "$DL/unpacked"
SYS="$WINEPREFIX/drive_c/windows"            # system32 = 64-bit, syswow64 = 32-bit (yes, really)
for f in d3d9 dxgi d3d11 d3d10core; do
    cp -f "$DL/unpacked/dxvk-3.1.1/x64/$f.dll" "$SYS/system32/"
    cp -f "$DL/unpacked/dxvk-3.1.1/x32/$f.dll" "$SYS/syswow64/"
done
for f in d3d12 d3d12core; do
    cp -f "$DL/unpacked/vkd3d-proton-3.1/x64/$f.dll" "$SYS/system32/"
    cp -f "$DL/unpacked/vkd3d-proton-3.1/x86/$f.dll" "$SYS/syswow64/"
done
for f in d3d9 dxgi d3d11 d3d10core d3d12 d3d12core; do reg 'HKCU\Software\Wine\DllOverrides' /v "$f" /d native; done
reg 'HKCU\Software\Microsoft\Avalon.Graphics' /v DisableHWAcceleration /t REG_DWORD /d 0
reg 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0
# Wine lacks one Windows function that the AI engine uses to load its networks.
cp -f "$PR_HOME/shims/dxo-winrt-streamref.dll" "$SYS/system32/"
reg 'HKLM\Software\Microsoft\WindowsRuntime\ActivatableClassId\Windows.Storage.Streams.RandomAccessStreamReference' \
    /v DllPath /d 'C:\windows\system32\dxo-winrt-streamref.dll'
# Use our colour-profile helper, in PureRAW only.
reg "HKCU\\Software\\Wine\\AppDefaults\\$PR_EXE\\DllOverrides" /v mscms /d native,builtin

# ------------------------------------------------------------------ 5. NVIDIA AI engine
PYPI=https://files.pythonhosted.org/packages
if [ "$USE_CUDA" = 1 ]; then
    step "NVIDIA AI engine (about 1.8 GB, first time only)"
    if [ ! -f "$PR_CUDA/.complete" ]; then
        mkdir -p "$PR_CUDA/lib"
        fetch "$GH/microsoft/onnxruntime/releases/download/v1.29.0/onnxruntime-linux-x64-gpu_cuda12-1.29.0.tgz" \
              4ca594a0da83927befbd73fe020d7f569be151d70bb4fe9741ad405f4882e2ad "$DL/onnxruntime.tgz"
        tar xzf "$DL/onnxruntime.tgz" -C "$PR_CUDA/lib" --strip-components=2 --wildcards \
            '*/lib/libonnxruntime.so*' '*/lib/libonnxruntime_providers_cuda.so' '*/lib/libonnxruntime_providers_shared.so'
        while read -r name sum path; do
            fetch "$PYPI/$path" "$sum" "$DL/nvidia-$name.zip" </dev/null
            unzip -qjo "$DL/nvidia-$name.zip" '*.so*' -d "$PR_CUDA/lib" </dev/null
        done <<'LIST'
cudnn 0a4aa3a7d2264256506c6857fc41fc0c499982f78d70195b1cfcc9055c1957cd 65/e4/c5a205d48ff00ed8b27882bb45d338d8138e976c76385f328a326bbfaeda/nvidia_cudnn_cu12-9.27.0.42-py3-none-manylinux_2_27_x86_64.whl
cublas 453611eb21a7c1f2c2156ed9f3a45b691deda0440ec550860290dc901af5b4c2 77/3c/aa88abe01f3be3d1f8f787d1d33dc83e76fec05945f9a28fbb41cfb99cd5/nvidia_cublas_cu12-12.9.1.4-py3-none-manylinux_2_27_x86_64.whl
runtime 25bba2dfb01d48a9b59ca474a1ac43c6ebf7011f1b0b8cc44f54eb6ac48a96c3 bc/46/a92db19b8309581092a3add7e6fceb4c301a3fd233969856a8cbf042cd3c/nvidia_cuda_runtime_cu12-12.9.79-py3-none-manylinux2014_x86_64.manylinux_2_17_x86_64.whl
curand 49b274db4780d421bd2ccd362e1415c13887c53c214f0d4b761752b8f9f6aa1e 31/44/193a0e171750ca9f8320626e8a1f2381e4077a65e69e2fb9708bd479e34a/nvidia_curand_cu12-10.3.10.19-py3-none-manylinux_2_27_x86_64.whl
nvrtc 210cf05005a447e29214e9ce50851e83fc5f4358df8b453155d5e1918094dcb4 b8/85/e4af82cc9202023862090bfca4ea827d533329e925c758f0cde964cb54b7/nvidia_cuda_nvrtc_cu12-12.9.86-py3-none-manylinux2010_x86_64.manylinux_2_12_x86_64.whl
LIST
        touch "$PR_CUDA/.complete"
    fi
    # Run a small neural network on the card and compare the answer with the processor's.
    # Only if they agree does the launcher use CUDA.
    : > "$PR_CUDA/verified"
    if LD_LIBRARY_PATH="$PR_CUDA/lib" timeout 180 "$PR_HOME/shims/dxo-inferd" check \
            --backend "${PURERAW_CUDA_BACKEND:-cuda}" --model "$PR_HOME/shims/conv-test.onnx" >> "$LOG" 2>&1; then
        echo "$GPU_NAME" > "$PR_CUDA/verified"; note "AI test passed on $GPU_NAME."
    else
        warn "the NVIDIA AI test did not pass, so PureRAW will use DirectML instead (slower)."
    fi
fi

# ------------------------------------------------------------------ 6. PureRAW itself
pr_use_gpu
if [ -n "$EXE" ]; then
    step "Running DxO's installer"
    note "Click through it as on Windows and keep the suggested folder."
    note "If the last page offers to start PureRAW, untick that box."
    ( cd "$(dirname "$EXE")" && "$WINE" "$(basename "$EXE")" >> "$LOG" 2>&1 ) || warn "DxO's installer reported a problem."
    # Some installers finish in a second process: while one is running, wait for the program to appear.
    for _ in $(seq 300); do
        pr_find_dir
        if [ -f "$PR_DIR/$PR_EXE" ]; then break; fi
        pgrep -u "$(id -u)" -if '[a-z]:\\.*(pureraw|temp).*' >/dev/null || break
        sleep 2
    done
    "$WINE" taskkill /f /im "$PR_EXE" >> "$LOG" 2>&1 || true
fi
pr_find_dir
[ -f "$PR_DIR/$PR_EXE" ] || die "DxO's installer closed without installing PureRAW. Run this again to retry."

step "Final touches"
pr_choose_ai
pr_install_shims
pr_remove_autostart
for s in edgeupdate edgeupdatem; do     # Edge's updater would keep Wine running for ever
    if "$WINE" reg query "HKLM\\System\\CurrentControlSet\\Services\\$s" >/dev/null 2>&1; then
        reg "HKLM\\System\\CurrentControlSet\\Services\\$s" /v Start /t REG_DWORD /d 4 || true
    fi
done

# Take the icon from the program itself, choosing the largest picture inside it.
ICON=camera-photo
ICONS="$PR_CACHE/icons"; mkdir -p "$ICONS"
if wrestool -x -t14 -o "$ICONS/" "$PR_DIR/$PR_EXE" 2>/dev/null; then
    for i in "$ICONS"/*.ico; do
        if [ -f "$i" ]; then icotool -x -o "$ICONS" "$i" 2>/dev/null || true; fi
    done
    big="$(find "$ICONS" -name '*.png' -printf '%s %p\n' | sort -n | tail -n1 | cut -d' ' -f2-)"
    if [ -n "$big" ]; then cp -f "$big" "$PR_HOME/icon.png"; ICON="$PR_HOME/icon.png"; fi
fi

APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"; mkdir -p "$APPS"
cat > "$APPS/dxo-pureraw4.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=DxO PureRAW 4
GenericName=RAW Photo Processor
Comment=Improve RAW photos with DeepPRIME
Exec="$PR_HOME/bin/pureraw4" %F
Icon=$ICON
Terminal=false
Categories=Graphics;Photography;
MimeType=image/x-dcraw;image/x-adobe-dng;image/x-canon-cr2;image/x-canon-cr3;image/x-canon-crw;image/x-nikon-nef;image/x-nikon-nrw;image/x-sony-arw;image/x-sony-sr2;image/x-sony-srf;image/x-fuji-raf;image/x-olympus-orf;image/x-panasonic-rw2;image/x-panasonic-raw;image/x-pentax-pef;image/x-samsung-srw;
StartupNotify=true
StartupWMClass=purerawv4.exe
Actions=safe;stop;report;

[Desktop Action safe]
Name=Start in safe mode (DxO's own AI engine)
Exec="$PR_HOME/bin/pureraw4" --safe

[Desktop Action stop]
Name=Force PureRAW to close
Exec="$PR_HOME/bin/pureraw4" --stop

[Desktop Action report]
Name=Create a problem report
Exec="$PR_HOME/bin/pureraw4" --report
DESKTOP
update-desktop-database "$APPS" 2>/dev/null || true
timeout 60 "$WINESERVER" -w || "$WINESERVER" -k || true

printf '\n\033[1;32mFinished.\033[0m Open "DxO PureRAW 4" from the Mint menu, under Graphics.\n'
note "Card: $GPU_NAME   AI engine: $PR_AI"
note "If something goes wrong: right-click the menu entry > Create a problem report."
hold
