# NEBULA 🌌

**Daily Procedural Wallpaper Generator — written in Zig**

Generates a unique, high-resolution wallpaper every time you run it using ray tracing and procedural generation. No two runs produce the same image.

---

## Prerequisites

| Tool | Version | Download |
|------|---------|----------|
| **Zig** | 0.13.0 | https://ziglang.org/download/ |
| **CUDA Toolkit** *(optional, for GPU)* | 12.x | https://developer.nvidia.com/cuda-downloads |
| **Visual Studio Build Tools** *(required by nvcc)* | 2022 | https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022 |

After installing Zig, add the unzipped folder to your `PATH`.

---

## Build

```powershell
cd C:\Users\cyber\Downloads\projects\nebula
zig build -Doptimize=ReleaseFast
```

The executable lands at `zig-out\bin\nebula.exe`.

---

## GPU Acceleration (optional but recommended)

Compile the CUDA kernel as a DLL (run once after installing CUDA Toolkit):

```powershell
# From the nebula project root:
nvcc -O3 -arch=sm_86 --shared cuda\kernels.cu -o nebula_cuda.dll
# Copy next to the executable:
copy nebula_cuda.dll zig-out\bin\
```

NEBULA automatically detects `nebula_cuda.dll` at startup. If it cannot load the DLL, it falls back to CPU rendering silently.

---

## Usage

```
.\zig-out\bin\nebula.exe [options]

  --seed <u64>      Seed (default: today YYYYMMDD — same seed = same image)
  --mood <name>     calm | chaos | geometric | random  (default: random)
  --width <px>      Width  (default: 3840)
  --height <px>     Height (default: 2160)
  --samples <n>     Rays per pixel (default: 256 — lower = faster)
  --output <path>   Output PNG path (default: nebula_<seed>.png)
  --no-set          Save PNG but don't set as desktop wallpaper
  --cpu             Force CPU even if GPU DLL is present
  --help            Show help
```

### Quick examples

```powershell
# Today's wallpaper (4K, GPU if available, sets wallpaper automatically)
.\zig-out\bin\nebula.exe

# Fast preview (320x180, 4 samples, CPU, no wallpaper set)
.\zig-out\bin\nebula.exe --width 320 --height 180 --samples 4 --cpu --no-set

# Calm pastel mood
.\zig-out\bin\nebula.exe --mood calm --output calm_today.png

# Reproduce a specific past image
.\zig-out\bin\nebula.exe --seed 20260304 --no-set

# Chaos neon 1080p, 128 samples
.\zig-out\bin\nebula.exe --mood chaos --width 1920 --height 1080 --samples 128
```

---

## How It Works

```
dateSeed() / --seed
      │
      ▼
   Mood preset (calm / chaos / geometric)
      │
      ▼
   Scene generator (sphere field / Voronoi / mountain / grid / tree)
      │
      ▼
   BVH acceleration structure
      │
      ▼
   Camera (random position, FOV, depth-of-field)
      │
      ▼
   Path tracer  ──────  GPU (CUDA DLL)  ──────  CPU fallback
      │                 RTX 3050 sm_86           std.Thread.Pool
      ▼
   Post-processing (ACES tone map → bloom → kaleidoscope → pixel sort → dither)
      │
      ▼
   PNG write (zero-dependency zlib stored-block encoder)
      │
      ▼
   SystemParametersInfoW → Windows wallpaper set
```

---

## Scene Generators

| Name | Description |
|------|-------------|
| **Sphere Field** | Floating spheres, checker ground, emissive sun |
| **Voronoi Cells** | Grid of flat tiles with Voronoi-like color variation |
| **Fractal Mountain** | Perlin-displaced sphere grid forming terrain |
| **Geometric Grid** | Hard-edge cuboid towers with mirrored metal materials |
| **L-System Tree** | Recursive branching structure with depth-based coloring |

---

## Mood Presets

| Mood | Look |
|------|------|
| **Calm** | Soft pastels, low object count, bloom, wide DoF |
| **Chaos** | Neon saturation, dense scene, fisheye, pixel sort + dither |
| **Geometric** | Toon shading, Voronoi/grid generators, kaleidoscope effect |

---

## Performance (RTX 3050 Laptop)

| Resolution | Samples | GPU time | CPU time |
|-----------|---------|---------|---------|
| 3840×2160 | 256     | ~8–15s  | ~3–8 min |
| 1920×1080 | 128     | ~2–4s   | ~30–90s |
| 1920×1080 | 32      | ~1s     | ~8–25s  |

---

## Reproducing Images

Every run prints the seed to stdout:
```
NEBULA seed: 20260304  (re-run with --seed 20260304 to reproduce)
```
Use that seed flag to regenerate any past image exactly.

---

## Project Structure

```
nebula/
├── build.zig           Zig build script
├── build.zig.zon       Package manifest (zero external deps)
├── cuda/
│   ├── cuda_bridge.h   C ABI bridge header
│   └── kernels.cu      CUDA path-tracing kernel (sm_86)
└── src/
    ├── main.zig        Entry point
    ├── cli.zig         Argument parser
    ├── composer.zig    Pipeline orchestrator
    ├── raytracer.zig   CPU multithreaded path tracer
    ├── gpu.zig         Runtime CUDA DLL loader
    ├── scene.zig       Hittables, BVH, HitRecord
    ├── procedural.zig  5 scene generators
    ├── material.zig    Lambertian/Metal/Glass/Emissive/Toon
    ├── camera.zig      Camera + DoF + random placement
    ├── math.zig        Vec3, Ray, Xoshiro256 PRNG, Perlin noise
    ├── mood.zig        Calm/Chaos/Geometric presets
    ├── seed.zig        Date-based reproducible seeding
    ├── postprocess.zig Bloom, kaleidoscope, pixel sort, dither
    ├── png.zig         Zero-dep PNG encoder
    └── wallpaper.zig   Windows SystemParametersInfoW setter
```
