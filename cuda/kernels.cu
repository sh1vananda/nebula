/*
 * NEBULA – High-Entropy Abstract Swarm Engine
 */
#include "cuda_bridge.h"
#include "events.h"
#include <curand_kernel.h>
#include <math.h>
#include <float.h>

#define MAX_DIST 150.0f

__global__ void volume_kernel(Radiance* pixels, int w, int h, int samples, uint64_t seed, int first, int rows, int event) {
    int x = blockIdx.x * blockDim.x + threadIdx.x;
    int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x < w && y < rows)
        pixels[y*w+x] = volumePixel(x,y+first,w,h,samples,seed,event);
}

// Bound the work per launch on a GPU that also drives the desktop.
static int renderVolume(float* output, int w, int h, int samples, uint64_t seed, int event) {
    double budget = event == 9 ? 524288.0 : 2097152.0;
    int batch = (int)fmin(64.0, fmax(1.0, budget / w / samples));
    Radiance* pixels = nullptr;
    size_t rowBytes = (size_t)w*sizeof(Radiance);
    if (cudaMalloc(&pixels, rowBytes*batch) != cudaSuccess) return 0;
    bool success = true;
    for (int first=0; first<h && success; first+=batch) {
        int rows = min(batch,h-first);
        dim3 block(16,8), grid((w+15)/16,(rows+7)/8);
        volume_kernel<<<grid,block>>>(pixels,w,h,samples,seed,first,rows,event);
        success = cudaGetLastError() == cudaSuccess &&
            cudaMemcpy(output+(size_t)first*w*3,pixels,rows*rowBytes,cudaMemcpyDeviceToHost) == cudaSuccess;
    }
    cudaFree(pixels);
    return success;
}

extern "C" __declspec(dllexport) int nebula_deep_gpu(float* output, int w, int h, int samples, uint64_t seed, int event) {
    return event == 8 && renderVolume(output,w,h,samples,seed,event);
}

extern "C" __declspec(dllexport) int nebula_devil_gpu(float* output, int w, int h, int samples, uint64_t seed, int event) {
    return event == 9 && renderVolume(output,w,h,samples,seed,event);
}

__global__ void event_kernel(Radiance* pixels, int w, int h, int samples, uint64_t seed, int event) {
    int x = blockIdx.x * blockDim.x + threadIdx.x;
    int y = blockIdx.y * blockDim.y + threadIdx.y;
    if (x < w && y < h)
        pixels[y*w+x] = eventPixel(x,y,w,h,samples,seed,event);
}

extern "C" __declspec(dllexport) int nebula_event_gpu(float* output, int w, int h, int samples, uint64_t seed, int event) {
    Radiance* pixels = nullptr;
    size_t bytes = (size_t)w*h*sizeof(Radiance);
    if (cudaMalloc(&pixels, bytes) != cudaSuccess) return 0;
    dim3 block(16,16), grid((w+15)/16, (h+15)/16);
    event_kernel<<<grid,block>>>(pixels,w,h,samples,seed,event);
    bool success = cudaGetLastError() == cudaSuccess &&
        cudaMemcpy(output,pixels,bytes,cudaMemcpyDeviceToHost) == cudaSuccess;
    cudaFree(pixels);
    return success;
}

// Separate entry point so an older DLL cannot interpret evolution as chemistry.
extern "C" __declspec(dllexport) int nebula_evolve_gpu(float* output, int w, int h, int samples, uint64_t seed, int event) {
    return nebula_event_gpu(output,w,h,samples,seed,event);
}

struct Vec3 { float x, y, z; };
struct Ray { Vec3 origin, dir; };

__device__ inline Vec3 v3(float x, float y, float z) { return {x, y, z}; }
__device__ inline Vec3 add(Vec3 a, Vec3 b) { return {a.x+b.x, a.y+b.y, a.z+b.z}; }
__device__ inline Vec3 sub(Vec3 a, Vec3 b) { return {a.x-b.x, a.y-b.y, a.z-b.z}; }
__device__ inline Vec3 mul(Vec3 a, Vec3 b) { return {a.x*b.x, a.y*b.y, a.z*b.z}; }
__device__ inline Vec3 scale(Vec3 a, float t) { return {a.x*t, a.y*t, a.z*t}; }
__device__ inline float dot(Vec3 a, Vec3 b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
__device__ inline float lenSq(Vec3 a) { return dot(a,a); }
__device__ inline float len(Vec3 a)   { return sqrtf(lenSq(a)); }
__device__ inline Vec3 norm(Vec3 a)   { float l = len(a); return (l < 1e-7f) ? v3(0,0,0) : scale(a, 1.0f/l); }
__device__ inline Vec3 reflect(Vec3 i, Vec3 n) { return sub(i, scale(n, 2.0f*dot(i,n))); }
__device__ inline Vec3 lerp3(Vec3 a, Vec3 b, float t) { return add(scale(a,1-t), scale(b,t)); }
__device__ inline Vec3 refract(Vec3 uv, Vec3 n, float etai_over_etat) {
    float cos_theta = fminf(dot(scale(uv, -1.0f), n), 1.0f);
    Vec3 r_out_perp = scale(add(uv, scale(n, cos_theta)), etai_over_etat);
    Vec3 r_out_parallel = scale(n, -sqrtf(fabsf(1.0f - lenSq(r_out_perp))));
    return add(r_out_perp, r_out_parallel);
}

__device__ inline float schlick(float cosine, float ref_idx) {
    float r0 = (1.0f - ref_idx) / (1.0f + ref_idx);
    r0 = r0 * r0;
    return r0 + (1.0f - r0) * powf(1.0f - cosine, 5.0f);
}

__device__ inline uint32_t hash_u32(uint64_t x) {
    x ^= x >> 33;
    x *= 0xff51afd7ed558ccdULL;
    x ^= x >> 33;
    x *= 0xc4ceb9fe1a85ec53ULL;
    x ^= x >> 33;
    return (uint32_t)x;
}

__device__ inline float uf01(uint32_t x) {
    return (x & 0x00ffffffu) / 16777216.0f;
}

__device__ inline float seedf(uint64_t seed, uint32_t salt, float lo, float hi) {
    uint32_t h = hash_u32(seed ^ (uint64_t)salt * 0x9e3779b97f4a7c15ULL);
    return lo + (hi - lo) * uf01(h);
}

__device__ void rotY(float& x, float& z, float a){float c=cosf(a),s=sinf(a);float tx=c*x-s*z;z=s*x+c*z;x=tx;}
__device__ void rotX(float& y, float& z, float a){float c=cosf(a),s=sinf(a);float ty=c*y-s*z;z=s*y+c*z;y=ty;}

__device__ float hash13(Vec3 p) {
    p = v3(fmodf(p.x * 0.1031f, 1.0f), fmodf(p.y * 0.1031f, 1.0f), fmodf(p.z * 0.1031f, 1.0f));
    float dot_p = dot(p, v3(p.y + 33.33f, p.z + 33.33f, p.x + 33.33f));
    p = add(p, v3(dot_p, dot_p, dot_p));
    return fmodf((p.x + p.y) * p.z, 1.0f);
}

__device__ Vec3 hash33(Vec3 p) {
    p = v3(fmodf(p.x * 0.1031f, 1.0f), fmodf(p.y * 0.1031f, 1.0f), fmodf(p.z * 0.1031f, 1.0f));
    float dot_p = dot(p, v3(p.y + 33.33f, p.z + 33.33f, p.x + 33.33f));
    p = add(p, v3(dot_p, dot_p, dot_p));
    return v3(fmodf((p.x + p.y) * p.z, 1.0f), fmodf((p.x + p.z) * p.y, 1.0f), fmodf((p.y + p.z) * p.x, 1.0f));
}

__device__ float sdCapsule(Vec3 p, Vec3 a, Vec3 b, float r) {
    Vec3 pa = sub(p, a);
    Vec3 ba = sub(b, a);
    float h = fmaxf(0.0f, fminf(1.0f, dot(pa, ba) / lenSq(ba)));
    return len(sub(pa, scale(ba, h))) - r;
}

__device__ Vec3 palette(uint64_t seed, Vec3 p, float bias) {
    float s0 = seedf(seed, 1, 0.15f, 0.95f);
    float s1 = seedf(seed, 2, 0.15f, 0.95f);
    float s2 = seedf(seed, 3, 0.15f, 0.95f);
    Vec3 a = v3(0.08f + 0.7f * s0, 0.05f + 0.6f * s1, 0.08f + 0.7f * s2);
    Vec3 b = v3(0.95f - 0.4f * s1, 0.3f + 0.5f * s2, 0.2f + 0.6f * s0);
    Vec3 c = v3(0.2f + 0.7f * s2, 0.8f - 0.5f * s0, 0.3f + 0.5f * s1);
    float t = 0.5f + 0.5f * sinf(1.7f * p.x + 1.3f * p.y + 0.9f * p.z + bias);
    return lerp3(lerp3(a, b, t), c, 0.45f);
}

// ─── Primitive SDFs ──────────────────────────────────────────────────────────

__device__ float sdBox(Vec3 p, Vec3 b) {
    Vec3 q = v3(fabsf(p.x) - b.x, fabsf(p.y) - b.y, fabsf(p.z) - b.z);
    return len(v3(fmaxf(q.x, 0.0f), fmaxf(q.y, 0.0f), fmaxf(q.z, 0.0f))) + fminf(fmaxf(q.x, fmaxf(q.y, q.z)), 0.0f);
}

__device__ float sdTorus(Vec3 p, float R, float r) {
    float qx = len(v3(p.x, 0, p.z)) - R;
    return len(v3(qx, p.y, 0)) - r;
}

__device__ float sdOctahedron(Vec3 p, float s) {
    p = v3(fabsf(p.x), fabsf(p.y), fabsf(p.z));
    float m = p.x+p.y+p.z-s;
    Vec3 q;
    if(3.0f*p.x < m) q = p;
    else if(3.0f*p.y < m) q = v3(p.y,p.z,p.x);
    else if(3.0f*p.z < m) q = v3(p.z,p.x,p.y);
    else return m*0.57735027f;
    float k = fminf(fmaxf(0.5f*(q.z-q.y+s), 0.0f), s); 
    return len(v3(q.x,q.y-s+k,q.z-k)); 
}

// ─── Scene Logic ─────────────────────────────────────────────────────────────

struct SDFResult { float dist; Vec3 color; int mat; float emit; };

struct SphereHit {
    float t;
    Vec3 p;
    Vec3 normal;
    Vec3 color;
    int mat;
    float param;
    bool front;
};

__device__ bool hitSphere(const CSphere& s, Ray ray, float t_min, float t_max, SphereHit* out) {
    Vec3 center = v3(s.cx, s.cy, s.cz);
    Vec3 oc = sub(ray.origin, center);
    float a = lenSq(ray.dir);
    float hb = dot(oc, ray.dir);
    float c = lenSq(oc) - s.radius * s.radius;
    float disc = hb * hb - a * c;
    if (disc < 0.0f) return false;
    float sq = sqrtf(disc);
    float root = (-hb - sq) / a;
    if (root < t_min || root > t_max) {
        root = (-hb + sq) / a;
        if (root < t_min || root > t_max) return false;
    }
    Vec3 p = add(ray.origin, scale(ray.dir, root));
    Vec3 outward = scale(sub(p, center), 1.0f / s.radius);
    bool front = dot(ray.dir, outward) < 0.0f;
    out->t = root;
    out->p = p;
    out->normal = front ? outward : scale(outward, -1.0f);
    out->color = v3(s.r, s.g, s.b);
    out->mat = s.mat_type;
    out->param = s.param;
    out->front = front;
    return true;
}

__device__ bool hitSpheres(CSphere* spheres, int ns, Ray ray, float t_min, float t_max, SphereHit* out) {
    bool hit = false;
    float cur_max = t_max;
    SphereHit best;
    for (int i = 0; i < ns; ++i) {
        SphereHit tmp;
        if (hitSphere(spheres[i], ray, t_min, cur_max, &tmp)) {
            hit = true;
            cur_max = tmp.t;
            best = tmp;
        }
    }
    if (hit) *out = best;
    return hit;
}

__device__ SDFResult sceneCellField(Vec3 p, uint64_t seed) {
    float cellSize = seedf(seed, 10, 2.6f, 4.4f);
    Vec3 offset = v3(float(seed & 0xFFFF), float((seed >> 16) & 0xFFFF), float((seed >> 32) & 0xFFFF));
    Vec3 p_off = add(p, offset);

    Vec3 id = v3(floorf(p_off.x / cellSize), floorf(p_off.y / cellSize), floorf(p_off.z / cellSize));
    Vec3 q = v3(fmodf(p_off.x, cellSize) - 0.5f * cellSize,
                fmodf(p_off.y, cellSize) - 0.5f * cellSize,
                fmodf(p_off.z, cellSize) - 0.5f * cellSize);
    Vec3 rnd = hash33(id);
    rotY(q.x, q.z, rnd.z * 6.28f);
    rotX(q.y, q.z, rnd.y * 6.28f);

    float d = 1e10f;
    int type = int(rnd.x * 5.0f) % 5;
    float s = 0.35f + rnd.y * 0.9f;
    if (type == 0) d = len(q) - s;
    else if (type == 1) d = sdBox(q, v3(s*0.8f, s*0.8f, s*0.8f));
    else if (type == 2) d = sdTorus(q, s, s*0.3f);
    else if (type == 3) d = sdOctahedron(q, s);
    else {
        Vec3 z = q;
        float ms = 1.0f;
        for(int i=0; i<3; i++) {
            z.x = fabsf(z.x); z.y = fabsf(z.y); z.z = fabsf(z.z);
            if (z.x<z.y){float t=z.x;z.x=z.y;z.y=t;}
            if (z.x<z.z){float t=z.x;z.x=z.z;z.z=t;}
            if (z.y<z.z){float t=z.y;z.y=z.z;z.z=t;}
            z.x = z.x*3.0f - 2.0f; z.y = z.y*3.0f - 2.0f; z.z = z.z*3.0f;
            if (z.z>1.0f) z.z-=2.0f; ms *= 3.0f;
        }
        d = (len(z) - 1.2f) / ms;
    }

    SDFResult res;
    res.dist = d * 0.85f;
    res.color = palette(seed, p, rnd.x * 8.0f + rnd.y * 3.0f);
    if (rnd.z > 0.85f) {
        res.mat = 2; res.emit = 0;
    } else if (rnd.z > 0.70f) {
        res.mat = 0; res.emit = 3.0f + rnd.x * 10.0f;
    } else if (rnd.z > 0.40f) {
        res.mat = 1; res.emit = 0;
    } else {
        res.mat = 0; res.emit = 0;
    }
    return res;
}

__device__ SDFResult sceneKnotField(Vec3 p, uint64_t seed) {
    float twist = seedf(seed, 20, 1.3f, 3.1f);
    float major = seedf(seed, 21, 1.0f, 2.8f);
    float minor = seedf(seed, 22, 0.18f, 0.62f);
    float curve_r = seedf(seed, 23, 0.14f, 0.36f);
    Vec3 q = p;
    rotY(q.x, q.z, twist * 0.45f * q.y);
    float best = 1e10f;
    for (int i = 0; i < 24; ++i) {
        float u = (2.0f * 3.14159265f) * (float(i) / 24.0f);
        float cu = cosf(u);
        float su = sinf(u);
        float ru = major + minor * cosf(twist * u);
        Vec3 c = v3(
            ru * cosf(u),
            minor * 0.9f * sinf(twist * u) + 0.25f * sinf(2.0f * u),
            ru * su
        );
        best = fminf(best, len(sub(q, c)) - curve_r);
    }
    float shell = sdTorus(v3(q.x, q.y, q.z), major * 0.9f, minor * 0.7f);
    SDFResult res;
    res.dist = fminf(best, shell) * 0.92f;
    res.color = palette(seed, p, twist + major);
    res.mat = (hash_u32(seed ^ 0xA5A5A5A5u) & 1u) ? 1 : 2;
    res.emit = (fabsf(sinf(q.x + q.y + q.z + twist)) > 0.86f) ? seedf(seed, 24, 2.0f, 8.0f) : 0.0f;
    return res;
}

__device__ SDFResult sceneWaveField(Vec3 p, uint64_t seed) {
    float sx = seedf(seed, 30, 0.7f, 2.4f);
    float sy = seedf(seed, 31, 0.7f, 2.4f);
    float sz = seedf(seed, 32, 0.7f, 2.4f);
    float ph = seedf(seed, 33, 0.0f, 6.2831853f);
    float v = 0.0f;
    v += sinf(p.x * sx + ph);
    v += sinf(p.y * sy + ph * 1.37f);
    v += sinf(p.z * sz + ph * 1.73f);
    v += sinf((p.x + p.z) * 0.55f * sx - p.y * 0.35f);
    v += 0.5f * sinf((p.x - p.y + p.z) * 0.4f);
    float d = fabsf(v) - seedf(seed, 34, 0.6f, 1.4f);
    SDFResult res;
    res.dist = d * 0.7f;
    res.color = palette(seed, p, v);
    res.mat = 0;
    res.emit = fmaxf(0.0f, v - 1.8f) * seedf(seed, 35, 0.5f, 2.0f);
    return res;
}

__device__ SDFResult sceneMetaField(Vec3 p, uint64_t seed) {
    Vec3 q = p;
    float radius = seedf(seed, 40, 2.0f, 5.5f);
    float blend = seedf(seed, 41, 0.8f, 1.7f);
    float field = 0.0f;
    for (int i = 0; i < 6; ++i) {
        uint64_t salt = seed ^ (uint64_t)(i + 1) * 0x9e3779b97f4a7c15ULL;
        Vec3 c = v3(
            seedf(salt, 1, -1.0f, 1.0f),
            seedf(salt, 2, -1.0f, 1.0f),
            seedf(salt, 3, -1.0f, 1.0f)
        );
        Vec3 r = sub(q, scale(c, radius));
        float d2 = lenSq(r) + 0.15f;
        field += (radius * radius) / d2;
    }
    float d = blend - field;
    SDFResult res;
    res.dist = d * 0.9f;
    res.color = palette(seed, p, field);
    res.mat = 0;
    res.emit = fmaxf(0.0f, field - blend * 0.9f) * seedf(seed, 42, 1.2f, 4.0f);
    return res;
}

__device__ SDFResult sceneReactionField(Vec3 p, uint64_t seed) {
    float field_scale = seedf(seed, 50, 0.22f, 0.58f);
    Vec3 q = scale(p, field_scale);
    float field = 0.0f;
    for (int i = 0; i < 7; ++i) {
        uint64_t salt = seed ^ (uint64_t)(i + 11) * 0x94d049bb133111ebULL;
        Vec3 c = v3(
            seedf(salt, 1, -2.2f, 2.2f),
            seedf(salt, 2, -1.6f, 1.6f),
            seedf(salt, 3, -2.2f, 2.2f)
        );
        Vec3 d = sub(q, c);
        float falloff = seedf(salt, 4, 0.5f, 1.4f);
        float blob = expf(-lenSq(d) * falloff);
        float ripple = 0.5f + 0.5f * sinf(dot(q, c) * seedf(salt, 5, 0.8f, 2.3f));
        field += blob * ripple;
    }
    float waves = 0.0f;
    waves += 0.35f * sinf(q.x * seedf(seed, 51, 1.1f, 3.4f) + q.y * 0.6f);
    waves += 0.35f * sinf(q.y * seedf(seed, 52, 1.0f, 3.1f) + q.z * 0.7f);
    waves += 0.25f * sinf((q.x + q.z) * seedf(seed, 53, 0.9f, 2.6f));
    field += waves * 0.35f + 0.12f;

    float d = 0.34f - field;
    SDFResult res;
    res.dist = d / fmaxf(field_scale, 0.001f);
    res.color = palette(seed, p, field * 7.0f);
    res.mat = (field > 0.42f) ? 0 : ((field > 0.24f) ? 1 : 2);
    res.emit = fmaxf(0.0f, field - 0.5f) * seedf(seed, 54, 1.5f, 5.5f);
    return res;
}

__device__ SDFResult sceneMap(Vec3 p, uint64_t seed) {
    uint32_t mode = hash_u32(seed ^ 0x6b5d39f7u) % 5u;
    if (mode == 0u) return sceneCellField(p, seed);
    if (mode == 1u) return sceneKnotField(p, seed);
    if (mode == 2u) return sceneWaveField(p, seed);
    if (mode == 3u) return sceneMetaField(p, seed);
    return sceneReactionField(p, seed);
}

__device__ Vec3 calcNormal(Vec3 p, uint64_t seed) {
    const float e = 0.001f;
    #define D(X,Y,Z) sceneMap(add(p, v3(X,Y,Z)), seed).dist
    return norm(v3(D(e,0,0)-D(-e,0,0), D(0,e,0)-D(0,-e,0), D(0,0,e)-D(0,0,-e)));
    #undef D
}

__device__ float calcAO(Vec3 p, Vec3 n, uint64_t seed) {
    float occ = 0.0f, sca = 1.0f;
    for(int i=0; i<5; i++) {
        float h = 0.01f + 0.15f * float(i)/4.0f;
        float d = sceneMap(add(p, scale(n, h)), seed).dist;
        occ += (h - d) * sca; sca *= 0.95f;
    }
    return fmaxf(0.0f, 1.0f - 2.0f * occ);
}

__device__ Vec3 randUnitSphere(curandState* st) {
    Vec3 v;
    do { v = v3(curand_uniform(st)*2-1, curand_uniform(st)*2-1, curand_uniform(st)*2-1); } while (lenSq(v) >= 1.0f);
    return norm(v);
}

__device__ Vec3 shadeSpheres(Ray ray, CSphere* spheres, int ns, Vec3 bg, curandState* st) {
    Vec3 finalCol = v3(0,0,0), attenuation = v3(1,1,1);
    for (int bounce = 0; bounce < 5; ++bounce) {
        SphereHit hit;
        if (!hitSpheres(spheres, ns, ray, 0.001f, MAX_DIST, &hit)) {
            finalCol = add(finalCol, mul(attenuation, lerp3(bg, add(bg, v3(0.3f, 0.3f, 0.35f)), 0.5f * (ray.dir.y + 1.0f))));
            break;
        }

        if (hit.mat == 3) {
            finalCol = add(finalCol, mul(attenuation, scale(hit.color, hit.param)));
            break;
        }

        if (hit.mat == 2) {
            float ref_idx = hit.param;
            float ri = hit.front ? (1.0f / ref_idx) : ref_idx;
            Vec3 unit = norm(ray.dir);
            float cos_theta = fminf(dot(scale(unit, -1.0f), hit.normal), 1.0f);
            float sin_theta = sqrtf(fmaxf(0.0f, 1.0f - cos_theta * cos_theta));
            bool cannot_refract = ri * sin_theta > 1.0f;
            Vec3 dir = (cannot_refract || schlick(cos_theta, ri) > curand_uniform(st))
                ? reflect(unit, hit.normal)
                : refract(unit, hit.normal, ri);
            attenuation = mul(attenuation, v3(0.98f, 0.98f, 1.0f));
            ray.origin = add(hit.p, scale(hit.normal, 0.01f));
            ray.dir = norm(dir);
            continue;
        }

        if (hit.mat == 1) {
            Vec3 reflected = reflect(norm(ray.dir), hit.normal);
            Vec3 dir = add(reflected, scale(randUnitSphere(st), hit.param));
            if (dot(dir, hit.normal) <= 0.0f) break;
            attenuation = mul(attenuation, hit.color);
            ray.origin = add(hit.p, scale(hit.normal, 0.01f));
            ray.dir = norm(dir);
            continue;
        }

        if (hit.mat == 4) {
            Vec3 lightDir = norm(v3(1, 2, -1));
            float diff = fmaxf(0.0f, dot(hit.normal, lightDir));
            float band = floorf(diff * fmaxf(hit.param, 1.0f)) / fmaxf(hit.param, 1.0f);
            finalCol = add(finalCol, mul(attenuation, scale(hit.color, 0.15f + 0.85f * band)));
            attenuation = mul(attenuation, v3(0.95f, 0.95f, 0.95f));
            ray.origin = add(hit.p, scale(hit.normal, 0.01f));
            ray.dir = norm(add(hit.normal, randUnitSphere(st)));
            continue;
        }

        Vec3 dir = add(hit.normal, randUnitSphere(st));
        if (lenSq(dir) < 1e-6f) dir = hit.normal;
        attenuation = mul(attenuation, hit.color);
        ray.origin = add(hit.p, scale(hit.normal, 0.01f));
        ray.dir = norm(dir);
    }
    return finalCol;
}

__device__ Vec3 shadeField(Ray ray, uint64_t seed, curandState* st, Vec3 bg) {
    Vec3 finalCol = v3(0,0,0), attenuation = v3(1,1,1);
    for (int bounce = 0; bounce < 4; bounce++) {
        float t = 0.02f; bool hit = false; SDFResult res;
        for (int i = 0; i < 200; i++) {
            res = sceneMap(add(ray.origin, scale(ray.dir, t)), seed);
            if (res.dist < 0.001f * t) { hit = true; break; }
            t += res.dist; if (t > MAX_DIST) break;
        }
        if (!hit) {
            Vec3 unit = norm(ray.dir);
            float bands = 0.5f + 0.5f * sinf(unit.x * 7.0f + unit.y * 11.0f + unit.z * 5.0f);
            float weave = 0.35f + 0.65f * fabsf(sinf(unit.x * 13.0f) * sinf(unit.y * 9.0f) * sinf(unit.z * 7.0f));
            Vec3 tint = lerp3(bg, add(bg, v3(0.35f, 0.35f, 0.35f)), bands);
            finalCol = add(finalCol, mul(attenuation, scale(tint, weave)));
            break;
        }
        Vec3 p = add(ray.origin, scale(ray.dir, t)), n = calcNormal(p, seed);
        if (res.emit > 0.0f) {
            finalCol = add(finalCol, mul(attenuation, scale(res.color, res.emit))); break;
        }
        float ao = calcAO(p, n, seed); Vec3 lightDir = norm(v3(1, 2, -1));
        if (res.mat == 2) {
            attenuation = mul(attenuation, v3(0.9, 0.9, 0.95)); ray.origin = add(p, scale(n, 0.01f)); ray.dir = reflect(ray.dir, n);
        } else if (res.mat == 1) {
            finalCol = add(finalCol, mul(attenuation, scale(res.color, 0.1f * ao)));
            attenuation = mul(attenuation, scale(res.color, 0.75f));
            ray.origin = add(p, scale(n, 0.01f)); ray.dir = norm(add(reflect(ray.dir, n), scale(randUnitSphere(st), 0.1f)));
        } else {
            finalCol = add(finalCol, mul(attenuation, scale(res.color, (fmaxf(0.0f, dot(n, lightDir)) + 0.1f) * ao))); break;
        }
    }
    return finalCol;
}

__global__ void render_kernel(float* fb, int w, int h, int samples, CSphere* spheres, int ns, CCamera camera, float bg_r, float bg_g, float bg_b, uint64_t seed) {
    int px = blockIdx.x * blockDim.x + threadIdx.x, py = blockIdx.y * blockDim.y + threadIdx.y;
    if (px >= w || py >= h) return;
    curandState st; curand_init(seed ^ (py * w + px), 0, 0, &st);
    Vec3 origin = v3(camera.origin[0], camera.origin[1], camera.origin[2]);
    Vec3 lower_left = v3(camera.lower_left[0], camera.lower_left[1], camera.lower_left[2]);
    Vec3 horiz = v3(camera.horizontal[0], camera.horizontal[1], camera.horizontal[2]);
    Vec3 vert = v3(camera.vertical[0], camera.vertical[1], camera.vertical[2]);
    Vec3 bg = v3(bg_r, bg_g, bg_b);
    Vec3 acc = v3(0,0,0);
    for (int s = 0; s < samples; s++) {
        float u = (float(px) + curand_uniform(&st)) / float(w), v = (float(py) + curand_uniform(&st)) / float(h);
        Vec3 target = add(lower_left, add(scale(horiz, u), scale(vert, v)));
        Ray ray = { origin, norm(sub(target, origin)) };
        if (spheres && ns > 0) acc = add(acc, shadeSpheres(ray, spheres, ns, bg, &st));
        else acc = add(acc, shadeField(ray, seed, &st, bg));
    }
    int idx = (py * w + px) * 3; fb[idx+0] = acc.x / float(samples); fb[idx+1] = acc.y / float(samples); fb[idx+2] = acc.z / float(samples);
}

extern "C" __declspec(dllexport) void nebula_render_gpu(float* fb, int w, int h, int samples, CSphere* spheres, int ns, CCamera camera, float bg_r, float bg_g, float bg_b, uint64_t seed) {
    float* d_fb; size_t size = w * h * 3 * sizeof(float); cudaMalloc(&d_fb, size);
    CSphere* d_spheres = nullptr;
    if (spheres != nullptr && ns > 0) {
        size_t sphere_size = (size_t)ns * sizeof(CSphere);
        cudaMalloc(&d_spheres, sphere_size);
        cudaMemcpy(d_spheres, spheres, sphere_size, cudaMemcpyHostToDevice);
    }
    dim3 block(16, 16); dim3 grid((w + 15) / 16, (h + 15) / 16);
    render_kernel<<<grid, block>>>(d_fb, w, h, samples, d_spheres, ns, camera, bg_r, bg_g, bg_b, seed);
    cudaDeviceSynchronize(); cudaMemcpy(fb, d_fb, size, cudaMemcpyDeviceToHost); cudaFree(d_fb);
    if (d_spheres) cudaFree(d_spheres);
}
