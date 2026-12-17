// Linux fixture only: a private, single-controller mailbox for SDL's dummy
// display. No network, system keyboard, desktop capture, or guest file mount.
#pragma once
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>

namespace SDLFixture {
static std::string dir() {
    const char *path = std::getenv("BOXEDWIN_TEST_DIR");
    const char *driver = SDL_GetCurrentVideoDriver();
    return path && *path && driver && !std::strcmp(driver, "dummy")
        ? std::string(path) + "/" : "";
}
static bool enabled() {
    static const bool active = !dir().empty();
    return active;
}

// SDL_PushEvent does not update SDL_GetMouseState. Keep polling clients
// (e.g. the Wine X11 driver's XQueryPointer) in sync with delivered events.
static std::atomic<int> x, y;
static std::atomic<bool> pressed;
static Uint32 windowID = 1;

static bool capture(const std::string& path) {
    SDL_Window *window = SDL_GetWindowFromID(windowID);
    SDL_Renderer *renderer = window ? SDL_GetRenderer(window) : nullptr;
    int w, h;
    if (!renderer || SDL_GetRendererOutputSize(renderer, &w, &h)) return false;
    SDL_Surface *surface = SDL_CreateRGBSurfaceWithFormat(0, w, h, 32, SDL_PIXELFORMAT_ARGB8888);
    if (!surface) return false;
    const bool ok = SDL_RenderReadPixels(renderer, nullptr, surface->format->format,
                                         surface->pixels, surface->pitch) == 0 &&
                    SDL_SaveBMP(surface, path.c_str()) == 0;
    SDL_FreeSurface(surface);
    return ok;
}

static bool dispatch(KNativeInputSDL& input, std::ifstream& request, const std::string& path) {
    std::string op;
    request >> op;
    SDL_Event ev{};
    if (op == "snap") return capture(path + "frame.bmp");
    if (op == "resize-monitor") {
        U32 width = 0, height = 0;
        if (!(request >> width >> height)) return false;
        XServer* server = XServer::getServer(true);
        return server && server->resizeLiveWineMonitor(width, height);
    }
    if (op == "close-window") {
        XServer* server = XServer::getServer(true);
        return server && server->requestCloseFocusedWindow();
    }
    if (op == "move" || op == "down" || op == "up") {
        int px, py;
        if (!(request >> px >> py)) return false;
        x = px;
        y = py;
        if (op == "move") {
            ev.type = SDL_MOUSEMOTION;
            ev.motion.x = px;
            ev.motion.y = py;
            ev.motion.state = pressed ? SDL_BUTTON_LMASK : 0;
        } else {
            ev.type = op == "down" ? SDL_MOUSEBUTTONDOWN : SDL_MOUSEBUTTONUP;
            ev.button.x = px;
            ev.button.y = py;
            ev.button.button = SDL_BUTTON_LEFT;
            ev.button.state = op == "down" ? SDL_PRESSED : SDL_RELEASED;
            if (op == "down") pressed = true;
        }
    } else if (op == "keydown" || op == "keyup") {
        std::string name;
        std::getline(request >> std::ws, name);
        const SDL_Keycode key = SDL_GetKeyFromName(name.c_str());
        if (key == SDLK_UNKNOWN) return false;
        ev.type = op == "keydown" ? SDL_KEYDOWN : SDL_KEYUP;
        ev.key.keysym.sym = key;
        ev.key.keysym.scancode = SDL_GetScancodeFromKey(key);
        ev.key.state = op == "keydown" ? SDL_PRESSED : SDL_RELEASED;
        // SDL's eight modifier scancodes form a contiguous group.
        const int mod = ev.key.keysym.scancode - SDL_SCANCODE_LCTRL;
        const SDL_Keymod masks[] = { KMOD_LCTRL, KMOD_LSHIFT, KMOD_LALT, KMOD_LGUI,
                                    KMOD_RCTRL, KMOD_RSHIFT, KMOD_RALT, KMOD_RGUI };
        if (mod >= 0 && mod < 8) {
            int old = SDL_GetModState();
            SDL_SetModState((SDL_Keymod)(op == "keydown" ? old | masks[mod] : old & ~masks[mod]));
        }
        ev.key.keysym.mod = SDL_GetModState();
    } else if (op == "wheel") {
        ev.type = SDL_MOUSEWHEEL;
        if (!(request >> ev.wheel.y) || !ev.wheel.y) return false;
    } else {
        return false;
    }
    // Use the same handler that converts native SDL events into WinTab and
    // ordinary pointer events; do not post directly to the test application.
    const bool ok = input.handlSdlEvent(&ev);
    if (op == "up") pressed = false;
    return ok;
}

static void poll(KNativeInputSDL& input) {
    static const std::string path = dir();
    static const std::string cmd = path + "command";
    std::ifstream request(cmd);
    if (!request) return;
    if (!dispatch(input, request, path)) {
        std::ofstream(path + "error") << "Invalid command or capture error: " << SDL_GetError();
    }
    // Removal acknowledges completion, including all writes to frame.bmp.
    std::remove(cmd.c_str());
}
}
