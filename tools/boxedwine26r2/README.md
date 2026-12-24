# Experimental Boxedwine 26R2 Web pen bridge

This is an independent, opt-in single-threaded browser experiment. It does not
change the native iPad app or replace its Wine runtime.

## Reproduce

1. Prepare a clean upstream Boxedwine checkout at
   `531d0ae1e4968150dc808c3f957176c6c78996a6` (26R2).
2. Run `bash tools/boxedwine26r2/apply.sh /path/to/upstream-checkout`.
3. With Emscripten 5.0.7, build `make jit` in the upstream
   `project/emscripten` directory. Define `EMCC_CFLAGS=-DBOXEDWINE_WEB_PEN_TEST`
   only when running the deterministic test below.
4. Run `bash tools/boxedwine26r2/test.sh /path/to/upstream-checkout /path/to/TinyCore15Wine11.0-web.zip`
   with the official release Wine filesystem, Python 3.11+, a 32-bit MinGW
   compiler, Node and Playwright Chromium. `MINGW_CC` and `CHROMIUM_PATH`
   allow alternate installed executable paths.

The experiment pairs its processor with the repository's WinTab DLL. Set
`webpen=1` to enable the pen stream. The additional
`webpen-virtual-hover=1` option supplies a zero-pressure noncontact packet
one browser animation frame before contact if there was no recent physical
pen hover. This lets the guest consume the noncontact sample separately. Early
movement is buffered; an unstarted contact is dropped on cancellation. The
guest DLL must be installed in the chosen Wine prefix or selected with an explicit native
Wine override and kept alongside the isolated fixture executable.

The tests do not require or distribute PaintTool SAI, Wine modifications,
licenses, artwork or other user data. They check fixed guest records and
browser-origin WinTab pressure and release, including the virtual-hover path.
The pressure bridge has been evaluated off-device, not certified on physical
iPad Safari.

## Optional touch input for a private browser pilot

On a single-thread player, load `pilot-touch.js` before the asynchronous
`boxedwine.js` script and give both guest canvases `touch-action: none`. The
script sends each finger gesture through the existing mouse bridge once and
leaves stylus events to the core WinTab path. It does not change native input.
Use `?inkTiming=1` on the player to show local input age, synchronous dispatch
and animation-frame intervals. It does not collect coordinates or send
telemetry and does not measure when the ink becomes visible on the display.

Run `node tools/boxedwine26r2/pilot-touch.test.cjs` for the standalone routing
and diagnostics regression test.

## Guest rename regression

The WKWebView experiment also applies `rename-parent-link.patch`. This corrects
the renamed file's guest directory entry when the destination parent is a
symbolic link, as in Wine's drive aliases. It does not change Wine or the
native BoxedVN target.

After `make jit`, run `bash tools/boxedwine26r2/test-rename.sh /path/to/upstream-checkout`
with a Linux i386-capable GCC, zip, Python and Playwright Chromium. The test
uses a tiny synthetic guest and does not require Wine or SAI. It checks
replacement and immediate reopen through both a regular directory and its
alias, Japanese names, and the no-op case where both aliases name one file.
