/*
 * NEBULA – High-Entropy Abstract Swarm Engine
 */
#include "cuda_bridge.h"
#include <curand_kernel.h>
#include <math.h>
#include <float.h>

#define MAX_DIST 150.0f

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

__device__ SDFResult sceneMap(Vec3 p, uint64_t seed) {
    float cellSize = 3.5f;
    // Offset grid with seed to ensure different structures every run
    Vec3 offset = v3(float(seed & 0xFFFF), float((seed >> 16) & 0xFFFF), float((seed >> 32) & 0xFFFF));
    Vec3 p_off = add(p, offset);
    
    Vec3 id = v3(floorf(p_off.x / cellSize), floorf(p_off.y / cellSize), floorf(p_off.z / cellSize));
    Vec3 q = v3(fmodf(p_off.x, cellSize) - 0.5f * cellSize, 
                fmodf(p_off.y, cellSize) - 0.5f * cellSize, 
                fmodf(p_off.z, cellSize) - 0.5f * cellSize);
    
    Vec3 rnd = hash33(id);
    
    // Add unique rotation per cell
    rotY(q.x, q.z, rnd.z * 6.28f);
    rotX(q.y, q.z, rnd.y * 6.28f);
    
    float d = 1e10f;
    int type = int(rnd.x * 5.0f) % 5;
    float s = 0.4f + rnd.y * 0.8f;
    
    if (type == 0) d = len(q) - s; // Sphere
    else if (type == 1) d = sdBox(q, v3(s*0.8f, s*0.8f, s*0.8f)); // Box
    else if (type == 2) d = sdTorus(q, s, s*0.3f); // Torus
    else if (type == 3) d = sdOctahedron(q, s); // Octahedron
    else {
        // Menger fold hybrid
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
    
    // High-entropy color scheme
    Vec3 c1 = v3(0.1, 0.5, 0.9);
    Vec3 c2 = v3(0.9, 0.1, 0.2);
    Vec3 c3 = v3(0.1, 0.9, 0.4);
    res.color = lerp3(lerp3(c1, c2, rnd.x), c3, rnd.y);
    
    // Materials
    if (rnd.z > 0.85f) {
        res.mat = 2; res.emit = 0; // Mirror
    } else if (rnd.z > 0.70f) {
        res.mat = 0; res.emit = 3.0f + rnd.x * 10.0f; // Glowing Emissive
    } else if (rnd.z > 0.40f) {
        res.mat = 1; res.emit = 0; // Metallic
    } else {
        res.mat = 0; res.emit = 0; // Diffuse
    }
    
    return res;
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

__device__ Vec3 shade(Ray ray, uint64_t seed, curandState* st) {
    Vec3 finalCol = v3(0,0,0), attenuation = v3(1,1,1);
    for (int bounce = 0; bounce < 4; bounce++) {
        float t = 0.02f; bool hit = false; SDFResult res;
        for (int i = 0; i < 200; i++) {
            res = sceneMap(add(ray.origin, scale(ray.dir, t)), seed);
            if (res.dist < 0.001f * t) { hit = true; break; }
            t += res.dist; if (t > MAX_DIST) break;
        }
        if (!hit) {
            finalCol = add(finalCol, mul(attenuation, lerp3(v3(0.02, 0.03, 0.05), v3(0.0, 0.0, 0.01), 0.5f * (ray.dir.y + 1.0f))));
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

__global__ void render_kernel(float* fb, int w, int h, int samples, CCamera camera, uint64_t seed) {
    int px = blockIdx.x * blockDim.x + threadIdx.x, py = blockIdx.y * blockDim.y + threadIdx.y;
    if (px >= w || py >= h) return;
    curandState st; curand_init(seed ^ (py * w + px), 0, 0, &st);
    Vec3 origin = v3(camera.origin[0], camera.origin[1], camera.origin[2]);
    Vec3 lower_left = v3(camera.lower_left[0], camera.lower_left[1], camera.lower_left[2]);
    Vec3 horiz = v3(camera.horizontal[0], camera.horizontal[1], camera.horizontal[2]);
    Vec3 vert = v3(camera.vertical[0], camera.vertical[1], camera.vertical[2]);
    Vec3 acc = v3(0,0,0);
    for (int s = 0; s < samples; s++) {
        float u = (float(px) + curand_uniform(&st)) / float(w), v = (float(py) + curand_uniform(&st)) / float(h);
        Vec3 target = add(lower_left, add(scale(horiz, u), scale(vert, v)));
        Ray ray = { origin, norm(sub(target, origin)) }; acc = add(acc, shade(ray, seed, &st));
    }
    int idx = (py * w + px) * 3; fb[idx+0] = acc.x / float(samples); fb[idx+1] = acc.y / float(samples); fb[idx+2] = acc.z / float(samples);
}

extern "C" __declspec(dllexport) void nebula_render_gpu(float* fb, int w, int h, int samples, CSphere* spheres, int ns, CCamera camera, float bg_r, float bg_g, float bg_b, uint64_t seed) {
    float* d_fb; size_t size = w * h * 3 * sizeof(float); cudaMalloc(&d_fb, size);
    dim3 block(16, 16); dim3 grid((w + 15) / 16, (h + 15) / 16);
    render_kernel<<<grid, block>>>(d_fb, w, h, samples, camera, seed);
    cudaDeviceSynchronize(); cudaMemcpy(fb, d_fb, size, cudaMemcpyDeviceToHost); cudaFree(d_fb);
}
