#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    float cx, cy, cz;
    float radius;
    int   mat_type; /* 0=diffuse 1=metal 2=glass 3=emissive 4=toon */
    float r, g, b;
    float param;    /* fuzz | ior | strength | bands */
} CSphere;

typedef struct {
    float origin[3];
    float lower_left[3];
    float horizontal[3];
    float vertical[3];
    float lens_radius;
} CCamera;

/* framebuffer: width*height*3 float, RGB, row-major */
__declspec(dllexport) int nebula_event_gpu(
    float* output, int w, int h, int samples, uint64_t seed, int event
);
__declspec(dllexport) int nebula_evolve_gpu(
    float* output, int w, int h, int samples, uint64_t seed, int event
);
__declspec(dllexport) int nebula_devil_gpu(
    float* output, int w, int h, int samples, uint64_t seed, int event
);
__declspec(dllexport) int nebula_deep_gpu(
    float* output, int w, int h, int samples, uint64_t seed, int event
);

__declspec(dllexport) void nebula_render_gpu(
    float*   framebuffer,
    int      width,
    int      height,
    int      samples,
    CSphere* spheres,
    int      num_spheres,
    CCamera  camera,
    float    bg_r,
    float    bg_g,
    float    bg_b,
    uint64_t seed
);

#ifdef __cplusplus
}
#endif
