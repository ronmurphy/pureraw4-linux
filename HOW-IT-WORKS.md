# How DxO PureRAW 4 runs on Linux

There is no emulator or virtual machine. **Wine** provides Linux versions of the Windows
functions a program calls, so PureRAW's own code runs directly on the processor. The installer
fills the gaps around it.

## The pieces

1. **Its own Windows environment.** A private copy of Wine, plus Microsoft's .NET and Visual C++
   components, kept apart from the rest of the system.
2. **Graphics.** PureRAW uses Direct3D, which Linux doesn't have. DXVK and vkd3d-proton, best
   known for running Windows games on Linux, translate it to Vulkan.
3. **Missing Windows pieces.** Small helper DLLs cover a colour profile lookup and a file-loading
   function used by Windows' AI system.
4. **AI on NVIDIA cards.** A stand-in for Microsoft's Windows ML library passes the AI work to a
   native Linux program that uses NVIDIA's CUDA. It is only enabled if a test on the card gives
   the same answer as the processor. Other cards use DxO's own engine through DirectML.

## The crash, and the one-line fix

PureRAW's welcome window is see-through. To draw it, Qt (PureRAW's interface toolkit) asks for a
kind of Direct3D window that DXVK does not support. The request fails with `0x80004001`, "Not
implemented", and PureRAW closes.

The fix, in `bin/common.sh`, tells Qt to draw the interface with OpenGL instead:

    export QSG_RHI_BACKEND="${QSG_RHI_BACKEND:-opengl}"

Photo processing is not affected.

## What has been confirmed

On Linux Mint 22.2 with an NVIDIA RTX 4070 Ti SUPER:

| | |
|---|---|
| Installation and start-up | Works |
| CUDA test against the processor | Passed |
| PureRAW's own neural network loads into CUDA | Yes, seen in the log |
| DeepPRIME and DeepPRIME XD2 photos | Free of artifacts, checked by eye |
| Side-by-side comparison with Windows | Not yet |
| AMD and Intel cards | Not yet tried with PureRAW |

To check yours, process a photo with DeepPRIME, then run:

    grep rewrote ~/.cache/pureraw4/logs/dxo-inferd.log

A line such as `CUDA: rewrote 4 ConvTranspose node(s)` means PureRAW has loaded a network into
CUDA. `ConvTranspose` is a layer that scales an image up. The helper rewrites how its padding is
described, because CUDA does not handle DxO's form directly. The `self-test on cuda passed` line
is only the start-up check and appears even if no photo is processed.

## What is not changed

DxO's own program files are not modified. Two helper DLLs are added beside them, and on NVIDIA
cards Microsoft's `Microsoft.AI.MachineLearning.dll` is swapped for the stand-in, with the
original kept. Licensing works as normal: you need your own copy and licence.

## For DxO

The only fix that was specific to PureRAW was for the welcome window. A solid window, or a
fallback when the see-through one fails, would remove that obstacle.

## Credit

Based on [dxo-linux](https://github.com/significantwear395/dxo-linux) by significantwear395, which
did the groundwork for PhotoLab 8. Not affiliated with DxO.
