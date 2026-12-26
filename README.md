# DxO PureRAW 4 on Linux Mint

Runs the Windows version of DxO PureRAW 4 on Linux Mint 22 or 27. You need your own copy of
DxO's installer and your own licence.

> **Early version:** on Mint 22.2 with an NVIDIA RTX 4070 Ti SUPER, PureRAW installs, starts and
> loads its DeepPRIME network into CUDA. Finished photos have not been compared with Windows yet,
> and AMD and Intel cards are untried. Check your results and keep your originals backed up.

Curious how it works? See [HOW-IT-WORKS.md](HOW-IT-WORKS.md).

## Updating from an earlier version

Close PureRAW, extract the new version and run its `install.sh`. It keeps PureRAW and your
licence, and does not download everything again.

## Install

1. **Update Mint** with Update Manager. If you have an NVIDIA card, open **Driver Manager**,
   choose the driver marked *recommended*, and restart.
2. Put **`DxO_PureRaw_v4.exe`** in your **Downloads** folder.
3. Right-click the `pureraw4-linux.tar.gz` file and choose **Extract Here**.
4. Open the new folder, double-click **`install.sh`** and choose **Run in Terminal**.
5. When DxO's own installer appears, click through it as on Windows. If the last page offers
   to start PureRAW, untick that box.
6. Open **DxO PureRAW 4** from the Mint menu, under Graphics.

It needs 12 GB of free space, or 20 GB with an NVIDIA card. The Microsoft .NET step is slow
and can look stuck. Let it finish.

## What it does with your graphics card

| Card | AI engine for DeepPRIME |
|---|---|
| NVIDIA | CUDA, if a real test on the card passes; otherwise DirectML |
| AMD or Intel | DirectML (DxO's own engine, translated to Vulkan) |

With two cards it uses the separate one. If you change the card, run `install.sh` again.

## If something goes wrong

Right-click **DxO PureRAW 4** in the menu:

- **Start in safe mode** uses DxO's own AI engine and draws the interface in software. Try this
  if processing fails on NVIDIA, or if windows look wrong or the program closes by itself.
- **Force PureRAW to close** if it freezes.
- **Create a problem report** puts `pureraw4-report.tar.gz` on the Desktop. It holds logs,
  which can include your user name, PC details and photo file names. Send it privately; do not
  post it in a public GitHub issue.

If a photo still fails in safe mode, choose *CPU only* in PureRAW's own preferences. It is
slow, but it shows whether the graphics card is the problem.

For more detail in the report, first run this in a terminal and repeat the problem:

    ~/.local/share/pureraw4/bin/pureraw4 --debug

## Good to know

- **Licence:** this counts as a new computer. Deactivate PureRAW on the old Windows PC first
  if you still can. Running `install.sh` again keeps the activation.
- **Files:** everything is in `~/.local/share/pureraw4` and `~/.cache/pureraw4`. Once it all
  works, you can delete `~/.cache/pureraw4/downloads` to save space.
- **Remove it:** deactivate the licence in PureRAW, then run `uninstall.sh` in a terminal. It
  moves everything to the Trash.
- PureRAW's start-with-Windows option is switched off, as it would start a hidden second copy.

## Changes

- **v0.2:** fixed PureRAW closing when its welcome window opens.
- **v0.1:** first version.

## For the curious

| File | Job |
|---|---|
| `install.sh` | The whole installation, in numbered sections |
| `bin/common.sh` | Settings, card detection and the AI engine choice |
| `bin/pureraw4` | Starts PureRAW |
| `prebuilt/` | Small helper DLLs and the CUDA helper, built from `src/` |
| `src/` | Their source code; each folder has a `build.sh` |

Downloads come from GitHub (portable Wine by Kron4ek, DXVK, vkd3d-proton, winetricks, ONNX
Runtime), PyPI (NVIDIA's libraries) and, through winetricks, Microsoft. All but the winetricks
components are checked against fixed SHA-256 values in `install.sh`.

Based on [dxo-linux](https://github.com/significantwear395/dxo-linux) (MIT licence, see
`LICENSE`), made for DxO PhotoLab 8. Not affiliated with DxO.
