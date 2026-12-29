# NEBULA 🌌

**Procedural Wallpaper Generator — written in Zig**

Generates a high-resolution wallpaper from seeded mathematical fields. Each launch draws a fresh 64-bit seed. Use `--daily` for a repeatable daily image or `--seed` to revisit a specific run.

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

Build the DLL in a Visual Studio developer shell after installing CUDA and whenever the kernel or its headers change. Rebuild the Zig executable too, since the CPU uses the same equations.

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

  --seed <u64>      Replay a seed (default: fresh random seed)
  --daily           Use the local date as YYYYMMDD
  --mood <name>     life | universe | death | pain | suffering | biology | chemistry
                    calm | chaos | geometric | strange | random | deep | devil | evolve (default)
  --classic         Use the original path-traced presets
  --width <px>      Width  (default: 3840)
  --height <px>     Height (default: 2160)
  --samples <n>     Samples per pixel (devil: 32, deep: 16, other events: 4, classic: 256)
  --output <path>   Output PNG path (default includes the seed and, for deep or devil, the mood)
  --no-set          Save PNG but don't set as desktop wallpaper
  --cpu             Force CPU even if GPU DLL is present
  --help            Show help
```

### Evolution

Run `.\zig-out\bin\nebula.exe --no-set` to save a new PNG. The default `evolve` mode builds a flow from two to four moving sources. Their forces combine rotation, standing waves, pulses, shear, curl and folding. Each tracer carries a changing concentration of an activator and a replenishing fuel supply. The concentration alters its motion. The image records its path, strain and final state after 18 to 45 steps.

Some seeds trace folds in the moving material. Others reveal distorted cellular membranes or light emitted and absorbed along the path. These rules give each run a family resemblance to some other runs. A fresh seed makes exact repeats unlikely, but it cannot guarantee visual uniqueness.

The terminal prints the seed before rendering. To replay the default settings, run `.\zig-out\bin\nebula.exe --seed 12345 --no-set` with the printed number. The default filename contains the seed. Choose a separate `--output` when comparing different settings for the same seed.

### Deep

Run `.\zig-out\bin\nebula.exe --mood deep --no-set` for a fresh 4K volume render. Each ray samples 96 depth intervals through folded material. Seven scales of distortion shape the fine veins, and the front layers absorb light from the layers behind them. The default 16 rays per pixel use staggered depth samples to resolve thin filaments.

For a preview, add `--width 640 --height 360 --samples 4`. Use the same seed at full size to keep the composition. Higher sample counts reduce grain. The seed determines the shape.

### Devil

Run `.\zig-out\bin\nebula.exe --mood devil --no-set` for a fresh 4K render. The seed generates a sequence of 9–17 operations drawn from ten transformations, including inversion, complex squaring, shear, reflection and curl. Operations can repeat. The sequence acts on a 3D volume, with each step carrying some of the previous step's state. The resulting folds determine where the volume emits and absorbs light.

The renderer takes 32 rays per pixel by default, each with up to 144 depth intervals. For a quick look, add `--width 640 --height 360 --samples 4`. Replay a composition with `--seed` and the number from `nebula_devil_<seed>.png`. Rebuild the CUDA DLL to enable GPU acceleration for this mode. Older DLLs fall back to the CPU.

### Events

`--mood random` selects one of seven processes by seed. The CPU and CUDA renderers evaluate the same two-dimensional fields at jittered subpixel positions, then apply HDR bloom, exposure, tone mapping and dithering. These are artistic interpretations of natural processes.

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
.\zig-out\bin\nebula.exe --daily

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
