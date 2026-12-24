# Measuring SAI on iPad

Use a 32-bit SAI shortcut with the software renderer. Enable **Performance**
in the guest menu. FPS counts submissions to the renderer, not the display
refresh rate. **Updates** counts submissions with new X11 texture uploads,
so a cached redraw can raise FPS without making a stroke appear sooner.

Use the same resolution, canvas, brush, zoom and stabilizer setting for
comparisons. Open a fresh canvas, pause for five seconds, then draw
continuously for ten seconds. Test finger and Pencil separately. On a
blank canvas, the **Touch→update** estimate pairs the oldest pending
touch with the next SDL submission that uploaded guest pixels. It
does not identify which paint operation produced those pixels or measure
when the panel displayed them.

The session log emits `BOXEDVN_X11_SDL` in five-second windows while pixels
are changing. Compare the input delivery and touch-to-update times, X11
updates per second, texture upload volume, and host render duration on frames
with an upload. `present_mean_ms` times SDL submission within that render
duration; the remainder also includes CPU texture staging. `xflush_wall_mean_ms`
is the guest's elapsed time in a software XFlush that requested a draw,
including the wait for the UI thread and any render work. These may overlap:
do not add flush and present time together. The `paired_*` means all use
the same `paired_flush_frames` cohort, counting only XFlush-driven submissions
with a texture upload. The phases are time from dispatch to the UI callback,
time spent there before the SDL batch flush, and the combined batch flush and
present duration. On paired frames, `paired_batch_flush_mean_ms` and
`paired_submit_mean_ms` split that last duration using SDL's existing batch
flush and present operations. A Metal batch flush may include both drawable
acquisition and command encoding. With the patched iOS SDL2, the
`paired_drawable_calls` counter and `paired_drawable_total_per_frame_ms` isolate
time in the existing `nextDrawable` call, averaged over all paired frames.
Zero calls means there is no drawable timing to interpret.
`BOXEDVN_X11_DISPLAY` samples Metal's `presentedTime` on at most eight
matched frames per second. It estimates oldest pending touch to drawable
presentation and logs request-to-presentation separately. It does not prove
which specific pixel the touch caused, nor measure panel scanout or photons.
Zero/invalid presentation timestamps are counted as skipped. The iOS
Simulator SDK does not expose this callback; the display samples are
therefore only available on physical devices.
Neither phase
nor a completed SDL call measures when the panel showed the frame. Zero paired
frames means no matched samples; do not interpret the placeholder means as
measured zero. The CPU percentages measure the whole app and its main
thread; 100% is one core. A high worker-thread CPU load can justify recording
a Time Profiler trace while drawing, but does not by itself prove the
interpreter is the hotspot. Look for time in NormalCPU instruction handlers
versus Wine's emulated system calls, waits and native rendering. A USB
connection can help if Instruments cannot attach over Wi-Fi.

The first texture upload (including resize or cache recreation), low-bit-depth
conversion and missing or invalid damage still use a complete image. A
subsequent 32-bit update uses the accumulated X11 rectangle and source row
pitch. Measure upload bytes **and** observed delay: a large Wine repaint can
cover the whole window, and smaller transfers alone do not make x86 code run
faster.

The iOS software X11 redraw pacing candidate keeps dirty draws and explicit
XFlush immediate (the existing 16 ms limit only applies to periodic dirty
draws), but uses the popup recovery redraw after 100 ms with no submission
instead of forcing it for each poll. Verify menu, palette and popup opening
and dismissal, canvas changes, rotation and resume alongside stroke tests.
Lower raw FPS is expected while the picture is unchanged; compare updates,
input-to-update latency and matched drawable waiting while drawing.
