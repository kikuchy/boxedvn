// BoxedVN - SDL software presentation geometry. GPLv2; see license.txt.
#pragma once

#include <SDL.h>

namespace boxedvn {

enum class SoftwareViewportUpdate { Unchanged, Refitted, Failed };

// Keep SDL's logical presentation and inverse input mapping consistent
// when the host view resizes. This never changes the guest monitor.
class SoftwareViewport {
public:
    SoftwareViewportUpdate refresh(SDL_Window* window, SDL_Renderer* renderer,
                                   int guestWidth, int guestHeight,
                                   int hostWidth = 0, int hostHeight = 0) {
        if (!window || !renderer || guestWidth <= 0 || guestHeight <= 0) {
            return SoftwareViewportUpdate::Unchanged;
        }

        SDL_Point windowSize = {};
        SDL_GetWindowSize(window, &windowSize.x, &windowSize.y);
        if (hostWidth > 0 && hostHeight > 0 &&
            (hostWidth != windowSize.x || hostHeight != windowSize.y)) {
            // On UIKit the view already resized. Update SDL's window size
            // when its reparented view controller missed that callback.
            SDL_SetWindowSize(window, hostWidth, hostHeight);
            SDL_GetWindowSize(window, &windowSize.x, &windowSize.y);
        }
        SDL_Point output = {};
        if (SDL_GetRendererOutputSize(renderer, &output.x, &output.y) != 0) {
            return SoftwareViewportUpdate::Failed;
        }
        if (output.x <= 0 || output.y <= 0 ||
            windowSize.x <= 0 || windowSize.y <= 0) {
            return SoftwareViewportUpdate::Unchanged;
        }
        if (windowSize.x == window_.x && windowSize.y == window_.y &&
            output.x == output_.x && output.y == output_.y &&
            guestWidth == logical_.x && guestHeight == logical_.y) {
            return SoftwareViewportUpdate::Unchanged;
        }

        if (SDL_RenderSetLogicalSize(renderer, guestWidth, guestHeight) != 0) {
            return SoftwareViewportUpdate::Failed;
        }
        window_ = windowSize;
        output_ = output;
        logical_ = {guestWidth, guestHeight};
        return SoftwareViewportUpdate::Refitted;
    }

private:
    SDL_Point window_ = {};
    SDL_Point output_ = {};
    SDL_Point logical_ = {};
};

}  // namespace boxedvn
