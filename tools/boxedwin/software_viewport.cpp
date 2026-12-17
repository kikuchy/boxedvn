// Prove the real SDL renderer and pointer mapping share an in-session fit.
#include "software_viewport.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

using boxedvn::SoftwareViewport;
using Update = boxedvn::SoftwareViewportUpdate;

static void check(bool ok, const char* label) {
    if (!ok) {
        std::fprintf(stderr, "%s: %s\n", label, SDL_GetError());
        std::exit(1);
    }
}

int main() {
    check(SDL_Init(SDL_INIT_VIDEO) == 0, "SDL_Init");
    SDL_Window* window = SDL_CreateWindow("viewport test", 0, 0, 640, 480,
                                          SDL_WINDOW_HIDDEN | SDL_WINDOW_RESIZABLE);
    check(window != nullptr, "SDL_CreateWindow");
    SDL_Renderer* renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE);
    check(renderer != nullptr, "SDL_CreateRenderer");
    SDL_Texture* image = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888,
                                           SDL_TEXTUREACCESS_STATIC, 320, 240);
    check(image != nullptr, "cached guest texture");
    const std::vector<Uint32> source(320 * 240, 0xffff0000);
    check(SDL_UpdateTexture(image, nullptr, source.data(), 320 * 4) == 0, "copy guest pixels once");

    SoftwareViewport viewport;
    const auto fit = [&](int width, int height, SDL_Rect expected) {
        check(viewport.refresh(window, renderer, 320, 240, width, height) == Update::Refitted, "resize");
        int outWidth = 0, outHeight = 0, logicalWidth = 0, logicalHeight = 0;
        SDL_RenderGetLogicalSize(renderer, &logicalWidth, &logicalHeight);
        check(logicalWidth == 320 && logicalHeight == 240, "stable guest logical size");
        check(SDL_GetRendererOutputSize(renderer, &outWidth, &outHeight) == 0 &&
              outWidth == width && outHeight == height, "live drawable size");
        check(SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255) == 0 &&
              SDL_RenderClear(renderer) == 0 &&
              SDL_RenderCopy(renderer, image, nullptr, nullptr) == 0, "redraw cached guest pixels");
        for (const SDL_Point guest : {SDL_Point{16, 24}, SDL_Point{160, 120}, SDL_Point{304, 216}}) {
            int x = 0, y = 0;
            float gx = 0, gy = 0;
            SDL_RenderLogicalToWindow(renderer, (float)guest.x, (float)guest.y, &x, &y);
            check(x == expected.x + guest.x * expected.w / 320 &&
                  y == expected.y + guest.y * expected.h / 240, "pointer uses the rendered viewport");
            SDL_RenderWindowToLogical(renderer, (float)x, (float)y, &gx, &gy);
            check(std::fabs(gx - guest.x) < 0.1 && std::fabs(gy - guest.y) < 0.1,
                  "guest pointer round trip");
        }
        if (expected.x || expected.y) {
            float x = 0, y = 0;
            SDL_RenderWindowToLogical(renderer, 0, 0, &x, &y);
            check(x < 0 || y < 0, "black bars are outside guest input");
        }
        check(viewport.refresh(window, renderer, 320, 240, width, height) == Update::Unchanged,
              "no redraw for identical geometry");
        // SDL_RenderReadPixels clips to the active viewport. Read the whole
        // already-drawn target, including black bars, with it temporarily off.
        check(SDL_RenderFlush(renderer) == 0 &&
              SDL_RenderSetLogicalSize(renderer, 0, 0) == 0, "inspect full target");
        std::vector<Uint32> pixels(width * height);
        check(SDL_RenderReadPixels(renderer, nullptr, SDL_PIXELFORMAT_ARGB8888,
                                   pixels.data(), width * 4) == 0, "read fitted output");
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                const SDL_Point pt{x, y};
                const bool imageExpected = SDL_PointInRect(&pt, &expected);
                check((pixels[y * width + x] & 0x00ffffff) ==
                    (imageExpected ? 0x00ff0000u : 0u), "image fills only the fitted rectangle");
            }
        }
        check(SDL_RenderSetLogicalSize(renderer, 320, 240) == 0, "restore the tested fit");
        std::printf("%dx%d -> image %d,%d %dx%d, guest 320x240\n",
                    width, height, expected.x, expected.y, expected.w, expected.h);
    };

    fit(640, 480, {0, 0, 640, 480});
    fit(480, 640, {0, 140, 480, 360});
    fit(800, 360, {160, 0, 480, 360});
    fit(320, 640, {0, 200, 320, 240});
    fit(640, 480, {0, 0, 640, 480});
    check(viewport.refresh(window, renderer, 320, 240, 0, 0) == Update::Unchanged,
          "ignore detached view size");
    SDL_DestroyTexture(image);
    SDL_DestroyRenderer(renderer);
    SDL_DestroyWindow(window);
    SDL_Quit();
    std::puts("SDL software viewport PASS");
}
