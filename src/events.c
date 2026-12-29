#include "../cuda/events.h"

void nebula_event_row(Radiance* pixels, int y, int w, int h, int samples, uint64_t seed, int event) {
    for (int x = 0; x < w; ++x)
        pixels[x] = event >= 8 ? volumePixel(x,y,w,h,samples,seed,event) : eventPixel(x,y,w,h,samples,seed,event);
}
