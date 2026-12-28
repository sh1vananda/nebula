# NEBULA 🌌

**Daily Procedural Wallpaper Generator — written in Zig**

Generates a high-resolution wallpaper from seeded mathematical fields. The default seed changes daily. Use `--classic` to revisit the original ray-traced scenes.

---

## Prerequisites

| Tool | Version | Download |
|------|---------|----------|
| **Zig** | Tested with `0.16.0-dev.2682+02142a54d` | https://ziglang.org/download/ |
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

Build the DLL in a Visual Studio developer shell after installing CUDA and whenever `cuda/kernels.cu` or `cuda/events.h` changes.

```powershell
# From the nebula project root:
nvcc -O3 -arch=sm_86 --shared cuda\kernels.cu -o nebula_cuda.dll
# Copy next to the executable:
copy nebula_cuda.dll zig-out\bin\
```

NEBULA loads `nebula_cuda.dll` at render time. If the DLL is unavailable, it uses the CPU. Use `--cpu` to force the CPU renderer.

---

## Usage

```
.\zig-out\bin\nebula.exe [options]

  --seed <u64>      Seed (default: local date as YYYYMMDD)
  --mood <name>     life | universe | death | pain | suffering | biology | chemistry
                    calm | chaos | geometric | strange | random (default: random)
  --classic         Use the original path-traced presets
  --width <px>      Width  (default: 3840)
  --height <px>     Height (default: 2160)
  --samples <n>     Samples per pixel (events: 4, classic including chaos: 256)
  --output <path>   Output PNG path (default: nebula_<seed>.png)
  --no-set          Save PNG but don't set as desktop wallpaper
  --cpu             Force CPU even if GPU DLL is present
  --help            Show help
```

### Events

The default `random` selects one of seven processes by seed. The CPU and CUDA renderers evaluate the same two-dimensional fields at jittered subpixel positions, then apply HDR bloom, exposure, tone mapping and dithering. These are artistic interpretations of natural processes.

| Mood | How the image forms |
| --- | --- |
| `life` | A branching colony splits into thinner filaments in a turbulent current. |
| `universe` | Differential rotation winds gas and dust around a bright core. |
| `death` | A cooling shock front breaks into layers of ejecta. |
| `pain` | A bright fissure illuminates secondary fractures. |
| `suffering` | A field of fibers strains through a narrow opening. |
| `biology` | Distorted cellular boundaries enclose translucent bodies and nuclei. |
| `chemistry` | Two spiral wave fronts collide in a turbulent film. |

The shortcuts `calm`, `geometric`, and `strange` select life, chemistry, and biology respectively. `chaos` keeps the original renderer. Append `--classic` to reproduce older calm, geometric, strange or random renders.

### Quick examples

```powershell
# Today's wallpaper (4K, GPU if available, sets wallpaper automatically)
.\zig-out\bin\nebula.exe

# Fast preview (320x180, 4 samples, CPU, no wallpaper set)
.\zig-out\bin\nebula.exe --width 320 --height 180 --samples 4 --cpu --no-set

# Render a stellar remnant
.\zig-out\bin\nebula.exe --mood death --seed 714 --no-set --output remnant.png

# Reproduce a specific past image
.\zig-out\bin\nebula.exe --seed 20260304 --no-set

# Chaos neon 1080p, 128 samples
.\zig-out\bin\nebula.exe --mood chaos --width 1920 --height 1080 --samples 128
```

---

## Classic renderer

```
dateSeed() / --seed
      │
      ▼
   Mood preset (calm / chaos / geometric / strange)
      │
      ▼
   Scene generator (eclipse / glass / dunes / swarm / spires / SDF)
      │
      ▼
   BVH acceleration structure
      │
      ▼
   Camera (random position, FOV, depth-of-field)
      │
      ▼
   Path tracer  ──────  GPU (CUDA DLL)  ──────  CPU fallback
      │                 RTX 3050 sm_86           parallel tile jobs
      ▼
   Post-processing (HDR bloom → exposure and ACES tone map → kaleidoscope → pixel sort → dither)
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
| **Eclipse Monolith** | Offset monolith stacks, a backlit sun, and reflective floor tones |
| **Glass Sculptures** | Variable clusters of glass, metal, and toon-lit forms |
| **Abstract Dunes** | Wide, overlapping dune spheres with strong horizon lighting |
| **Chaos Swarm** | Dense randomized field of emissive, glass, metal, and noise objects |
| **Aurora Spires** | Checker-floor towers made from stacked spheres and glowing caps |
| **Mega Fractal** | CUDA ray-marched field, with Formula Field as the CPU fallback |
| **Formula Field** | Strands shaped by a Lorenz attractor |
| **Reaction Field** | Geometry shaped by a reaction-diffusion simulation |
| **Assemblage Field** | Layered geometric forms, ribbons, and halos |

---

## Mood Presets

| Mood | Look |
|------|------|
| **Calm** | Soft pastels, low object count, bloom, wide DoF |
| **Chaos** | Neon saturation, dense scene, fisheye, pixel sort + dither |
| **Geometric** | Toon shading, Voronoi/grid generators, kaleidoscope effect |
| **Strange** | Dense surreal forms, fisheye framing, and strong color grading |

---

## Performance (RTX 3050 Laptop)

| Resolution | Samples | GPU time | CPU time |
|-----------|---------|---------|---------|
| 3840×2160 | 256     | ~8–15s  | ~3–8 min |
| 1920×1080 | 128     | ~2–4s   | ~30–90s |
| 1920×1080 | 32      | ~1s     | ~8–25s  |

---

## Reproducing Images

Every render prints its seed. To reproduce a render, use the same seed, mood, dimensions, sample count, renderer, and application build.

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
    ├── procedural.zig  Scene generators
    ├── material.zig    Lambertian/Metal/Glass/Emissive/Toon
    ├── camera.zig      Camera + DoF + random placement
    ├── math.zig        Vec3, Ray, Xoshiro256 PRNG, Perlin noise
    ├── mood.zig        Calm/Chaos/Geometric/Strange presets
    ├── seed.zig        Date-based reproducible seeding
    ├── postprocess.zig Bloom, kaleidoscope, pixel sort, dither
    ├── png.zig         Zero-dep PNG encoder
    └── wallpaper.zig   Windows SystemParametersInfoW setter
```
