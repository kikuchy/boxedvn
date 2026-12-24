# BoxedVN on the iPad Simulator

Use Apple Silicon with Xcode and a booted iPad Simulator. Build with
`./scripts/build-ios-simulator.sh --run <SIMULATOR-UDID>`
(`xcrun simctl list devices booted` lists the IDs). No IPA or Developer Team
is needed. This build runs 32-bit Windows programs through the IA-32
interpreter, not Wine64 or DXMT.

To build an app for your own use with Wine 11 and Noto Sans CJK JP included,
add `--bundle-local-runtime`. Add `--require-tablet` as well if testing
WinTab. The app then needs neither a root filesystem import nor a manual
font copy. It still needs a separately obtained SAI. The flag does not
publish anything or change the default release inputs. See
[local assets and redistribution](BUILD_IOS.md#local-use-runtime-assets).

To require both Wine patches for SAI history and rotation, add
`--require-patched-wine` to `--bundle-local-runtime`. See the
[patched Wine inputs and regression](TESTING_WINE_MONITOR.md).

1. If Wine was not bundled or already installed, choose **Download Wine 11**
   in the first-launch wizard. If you skipped it, reopen it in **Settings →
   Root filesystem → Set Up Wine 11…**. Manual ZIP import remains available.
2. Extract the official [SAI2 32-bit 2026-07-02b](https://www.systemax.jp/ja/sai/devdept.html)
   archive in full. Create a container and copy the extracted folder into
   that container's `Files` directory. Use **Programs → Scan again →
   sai2.exe → Add to Home**. Open that shortcut from the home screen.
   The container's upper **Run program…** button uses Wine64 instead.
3. In the shortcut's **Launch settings → Virtual desktop**, select **Match
   iPad display**, then **Launch**. BoxedVN measures the iPad window after
   its orientation settles and reports that virtual monitor size to Wine.
   Maximize SAI with its Windows title-bar button. Keep BoxedVN's overlay
   display setting at **Fit** for an uncropped workspace. Turn off BoxedVN's
   **Settings → Display → Orientation lock** to rotate the running session.
   Once the window size settles, the Windows monitor changes resolution without
   restarting Wine. The patched Wine 11 window manager also resizes an already
   maximized SAI window. With stock Wine, restore and maximize it again to use
   the new work area without closing the canvas. Fixed virtual desktop sizes do not
   follow the host window.

If iPadOS grabs the top corner, use **BoxedVN menu → Close Windows app**.
On iPad the draggable menu initially sits near the bottom centre. This sends
a normal window close request to SAI, so the usual save/discard prompt can
appear; it does not force
the Wine session to stop. The Linux SAI regression's `close-window` mode
exercises the same close request with an unsaved stroke.

The Linux `scripts/test-wine-monitor-size.sh` probe checks that Win32 sees
the full monitor **and** work area for a custom portrait resolution,
not just the root size reported by Boxedwine.

If the font was not bundled, for Japanese labels add
[Noto Sans CJK JP Regular](https://github.com/notofonts/noto-cjk/blob/main/Sans/OTF/Japanese/NotoSansCJKjp-Regular.otf)
(`.otf`) to BoxedVN's `Documents/Fonts` folder and restart the Windows
session. BoxedVN copies these fonts into the guest Wine prefix. To find
the Simulator's files from the Mac:

```sh
open "$(xcrun simctl get_app_container booted org.boxedwine.boxedvn.simulator data)/Documents"
```

## WinTab smoke test

Install the IA-32 MinGW compiler (`brew install mingw-w64`, or set
`MINGW_CC` to an existing compiler). Run:

```sh
./scripts/build-ios-simulator.sh --require-tablet --run <SIMULATOR-UDID>
```

The script fails if the built `wintab32.dll` is missing or the app's copy
differs. Use `--run` to install the new app rather than opening a previously
installed copy. In the SAI shortcut, turn on **Input and access → Apple Pencil
via WinTab** and relaunch SAI. BoxedVN puts its driver in the active 32-bit
Wine prefix's `C:/windows/system32`, not beside `sai2.exe`. Older builds placed
a copy beside the EXE. If you know it is that old copy, you can remove just that
file. When its contents differ from the current driver, **Back Up and Launch**
renames it so Wine cannot load it and leaves the original bytes in place.
A backup is not required by WinTab; it preserves files of unknown origin.
Turning the option off selects Wine's built-in WinTab without changing any DLL
files, even if a native DLL is still beside the EXE. Restart SAI after changing
this setting. With the option on, check whether SAI's WinTab warning disappears
with its tablet API set to WinTab. Simulator pointer input is not a test of
real Apple Pencil force. Physical pressure and pen accuracy require an
iPad and Pencil; enabling the DLL alone does not simulate that hardware.

## Capture a freeze without restarting

While BoxedVN is still stuck in the Simulator, run
`./scripts/capture-ios-simulator-hang.sh` on the Mac. Pass the same Simulator
UDID as `--run` if there is more than one booted Simulator. It saves a short
stack sample and the last part of the BoxedVN session log locally, without
changing the app or Wine prefix. Review the files for private paths or filenames
before sharing. Note which button you pressed and whether the guest dialog or
BoxedVN's own floating menu still responds.
