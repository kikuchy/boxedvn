# PaintTool SAI 2 validation

This is the 32-bit, no-JIT path. It is separate from the x86-64 FEX build, and
the Linux tests do not validate the iPad or Apple Pencil hardware.

Use SYSTEMAX's [SAI 2 development room](https://www.systemax.jp/en/sai/devdept.html)
and extract the **2026-07-02b 32-bit English technical preview** to a disposable
folder. The 2026-12-06 renovated preview instead requires SSE 4.1
and stops at its CPU requirement dialog in the tested IA-32 interpreter. The official English ZIP used for the Linux checks has SHA-256
`2db5483d66fbbce40eb68ce818714b9245e44b5c0d9c6b7b584cb0e3eac83419`.
Do not commit the ZIP, SAI files, Wine prefixes, license certificates, or
any artwork. Restricted mode is enough to test a disposable canvas.
SAI's own file saving, reopening, and editing of saved files require
a valid license and count as untested unless performed with one.

## On Linux

Build the host with `BOXEDVN_INTERPRETER=ON` and `BOXEDWIN_TEST_INPUT=ON`,
then use the Wine 11.0 IA-32 root filesystem ZIP and a Python 3 interpreter
with Pillow. Set `PYTHON` or `MINGW_CC` if the appropriate programs are not
on `PATH`.

```sh
# Self-contained PE32 test fixture; no SAI files or license needed.
scripts/test-boxedwin.sh build/boxedwin TinyCore15Wine11.0.zip 100

# Optional: use the official SYSTEMAX ZIP downloaded separately.
scripts/test-sai.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-en.zip pressure
scripts/test-sai.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-en.zip grid
```

The SAI runs use separate temporary Wine prefixes and discard their test
canvases. `pressure` compares the rendered width of two light and two firm
strokes; `grid` checks 100 separate canvas cells. Both require process exit.
A failed or intermittent SAI run cannot be replaced by a passing fixture run.

### Check WinTab dispatch while the guest is busy

`scripts/test-tablet-owner.sh build/boxedwin TinyCore15Wine11.0.zip` runs a
separate self-authored Windows GUI fixture. The fixture continuously requests
paint through an ordinary Win32 message loop, and the Linux driver waits for
every normal held mouse move. It verifies that real WinTab contact reaches
the busy UI during a stroke, an unrelated window's pointer event does not
trigger delivery, queued pen data is still read when the UI becomes idle,
and a retained timer message does not invoke the library after close and unload.
The test checks WinTab and native mouse delivery separately; it does not
assert that SAI drew the stroke.

The tablet-owner test also queues a full stroke while its UI thread is
paused. Windows may coalesce the held moves. The test requires the canvas
to receive the press before the WinTab release and verifies all pressure
samples and the final hover in order. This checks input ordering after a
stall, not the cause of a pause in any particular application.

### Japanese preview: check the New Canvas path

The **2026-07-02b 32-bit Japanese** ZIP from the same SYSTEMAX release
has SHA-256 `cdf50af7740a5a0d7b13b2a9d48b837de9937382f29c99513ab290183d9cb355`.
For a Linux interpreter with test input enabled, run:

```sh
scripts/test-sai-new-canvas.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-ja.zip native
scripts/test-sai-new-canvas.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-ja.zip builtin
```

The fresh 1024×768 fixtures click File → New and then OK, verify the white
canvas and new ink, open a second New dialog and cancel it, then verify
normal discard and shutdown. Each run checks Wine's module-load trace to
distinguish the native BoxedVN WinTab DLL from Wine's built-in DLL rather
than inferring the driver from a setting or filename. Here the built-in
DLL is the no-BoxedVN-WinTab control, not a hardware input test. Missing
Japanese glyphs in an unmodified prefix do not invalidate this geometry
test. Use the separately captured Simulator session log for symptoms that
do not reproduce in Linux; its UIKit and Metal rendering paths are not
exercised here.

### Reproduce input losses without waiting between strokes

The two burst modes send the same timed gestures as `grid`, but never wait
for the app to render one mark before beginning the next. They measure the
actual time to emit the strokes; this is still scripted input, not a hardware
latency benchmark. Run the mouse control under comparable load.

```sh
scripts/test-sai.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-en.zip grid-burst
scripts/test-sai.sh build/boxedwin TinyCore15Wine11.0.zip sai2-20260702b-32bit-en.zip grid-burst-mouse
```

A burst leaves the final frame and `grid-cells.json` with each cell's screen
coordinates, widths and failure reason(s): blank, partial coverage, excessive
width or ink touching the cell border. A failed run remains a failure even
if both processes exit normally. Older frames of this same grid can be
scored offline with `python3 tools/boxedwin/sai.py --classify-frame IMAGE`.
Do not treat a successful gated `grid` as a burst pass.

To inspect border-only failures without changing the gate, run
`python3 tools/boxedwin/sai_border.py IMAGE` on a saved 100-cell grid.
This lists affected sides and the darkness of each border pixel, and checks
which stroke interiors it reaches through 8-connected pixels, including
between cells. An isolated dot, one extended stroke, and a bridge between
strokes remain distinct. None turns a failing cell into a pass.

### Reading the results

Keep the tests separate. The PE32 fixture checks whether our queue, UI
and WinTab bridge behave as expected. The SAI tests require measurable
pixels in the official app and validate the Wine guest status separately
from host shutdown. A successful pressure run does not establish that
every stroke was reliably rendered or that the iPad build works.

When following up on a dropped stroke, retain the failed image and
`sai.log` for that run. Do not redraw missed cells and count the repaired
grid as a continuous 100-stroke pass. When verifying the app's other
controls, distinguish successful operation from a later failure on close.

For an instrumented Linux run, the offline order checker can join an
existing development trace with the visual result:

```sh
python3 tools/boxedwin/sai_order.py grid-cells.json tablet-order.csv
```

This is a diagnostic, not a runtime dependency. The development trace CSV
has columns `tag,when,a,b,c,d,e,f` in observed order. `when` is the
guest's millisecond tick count. Tags `p` (tablet queue ingress) and `g`
(successful guest read) contain serial, raw X/Y, contact, pressure and
sample time. `t` records a retrieved WinTab notification with its serial
in `a`. `m` contains the retrieved Win32 mouse message ID, its translated
screen X/Y, message time and the message's reported screen X/Y; this is
not proof the app acted on the message. The checker preserves absent or
ambiguous edges as null. It does not infer a missing mouse event from a
missed drawing, or a drawing from a successfully read WinTab packet.

## On an iPad

1. On a Mac, check that the full Xcode iPhoneOS SDK, CMake, Ninja and an
   IA-32 MinGW compiler are available. The default compiler is
   `i686-w64-mingw32-gcc` (Homebrew formula: `mingw-w64`). Set `MINGW_CC`
   if your compiler is in a different location.

   Run the optional setup check from the checkout:

   ```sh
   scripts/bootstrap-macos.sh
   scripts/build-ios.sh --no-bundled-rootfs --require-tablet --preflight
   ```

   This prepares pinned dependencies and WinTab, checks the generated
   Xcode Resources phase, and configures CMake. It does not compile or link
   the BoxedVN app, sign it, or produce an IPA.

2. When you are ready to build and install, rerun without `--preflight`:

   ```sh
   scripts/build-ios.sh --no-bundled-rootfs --require-tablet
   scripts/package-ipa.sh \
     --app build/ios-Release/DerivedData/Build/Products/Release-iphoneos/BoxedVN.app
   ```

   Sign and install the unsigned IPA using your normal workflow. Do not add
   `--enable-fex64`. This interpreter path does not require a JIT enabler or
   debugger. A passed preflight is not a link, installation, or device test.
3. Import the Wine 11.0 IA-32 root filesystem ZIP in BoxedVN Settings.
   Import the extracted SAI folder as a separate app and select `sai2.exe`.
   Apply **SAI drawing settings**, leave network/shared files off, and choose
   WinTab if SAI's pen tablet settings offer an input API choice. After setup,
   disconnect any debugger and verify a cold launch offline.
4. In a blank document on one layer, draw two separate horizontal lines
   with the same brush/size/zoom, one light and one firm. On a screenshot,
   compare the widths in the middle of each line, not the tapered ends.
   Repeat in the opposite order to rule out a changed brush size.
5. Draw 100 short strokes in a 10×10 grid without changing tools. Check each
   cell (not just a total), then undo and redo the last stroke and verify that
   only that cell changes. Add a second layer, draw on it, then hide and show
   it: the first layer should remain visible and unchanged.
6. Switch brush, erase a distinct patch, zoom, and pan. Check the canvas
   changes as intended and that pan/zoom were not painted as strokes.
   Close through SAI, discard the disposable canvas, and confirm the emulator
   returns to its library. Record any result as untested if not observed.

Record the BoxedVN revision and iPad/iPadOS/Pencil model with the results.
Keep Linux synthetic pressure, real SAI rendering under Linux, and physical
Pencil input on iPad as separate acceptance results.

### Native X11 mouse hit-test regression (no Wine)

On Linux with a `BOXEDWIN_TEST_INPUT=ON` interpreter build, a 32-bit-capable
C compiler and Python/Pillow, run:

```sh
python3 -B tools/boxedwin/x11_hit.py build/boxedwin
```

The test drives the real SDL→X11 guest input route. It checks that a mapped
popup gets clicks within its own rectangle, including the area outside its
logical owner, but doesn't catch outside clicks unless it explicitly grabs the
pointer. It also checks ordinary child clipping, sibling stacking and pointer
queries. It does not require a Wine or SAI archive or an X server.
