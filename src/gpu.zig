const std = @import("std");
const rt = @import("raytracer.zig");
const sc = @import("scene.zig");
const cam = @import("camera.zig");
const mat = @import("material.zig");
const m = @import("math.zig");
const Vec3 = m.Vec3;

extern "kernel32" fn LoadLibraryExW(name: [*:0]const u16, file: ?*anyopaque, flags: u32) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn GetProcAddress(module: *anyopaque, name: [*:0]const u8) callconv(.winapi) ?*anyopaque;
extern "kernel32" fn FreeLibrary(module: *anyopaque) callconv(.winapi) i32;

const CSphere = extern struct {
    cx: f32, cy: f32, cz: f32,
    radius: f32,
    mat_type: i32,
    r: f32, g: f32, b: f32,
    param: f32,
};

fn encodeMaterial(material: mat.Material, center: Vec3) CSphere {
    return switch (material) {
        .lambertian => |l| blk: {
            const c = l.tex.sample(0.0, 0.0, center);
            break :blk .{
                .cx = center.x, .cy = center.y, .cz = center.z,
                .radius = 0.0,
                .mat_type = 0,
                .r = c.x, .g = c.y, .b = c.z,
                .param = 0.0,
            };
        },
        .metal => |mt| .{
            .cx = center.x, .cy = center.y, .cz = center.z,
            .radius = 0.0,
            .mat_type = 1,
            .r = mt.albedo.x, .g = mt.albedo.y, .b = mt.albedo.z,
            .param = mt.fuzz,
        },
        .dielectric => |d| .{
            .cx = center.x, .cy = center.y, .cz = center.z,
            .radius = 0.0,
            .mat_type = 2,
            .r = 1.0, .g = 1.0, .b = 1.0,
            .param = d.ior,
        },
        .emissive => |e| .{
            .cx = center.x, .cy = center.y, .cz = center.z,
            .radius = 0.0,
            .mat_type = 3,
            .r = e.color.x, .g = e.color.y, .b = e.color.z,
            .param = e.strength,
        },
        .toon => |t| .{
            .cx = center.x, .cy = center.y, .cz = center.z,
            .radius = 0.0,
            .mat_type = 4,
            .r = t.color.x, .g = t.color.y, .b = t.color.z,
            .param = t.bands,
        },
        .normal_viz => .{
            .cx = center.x, .cy = center.y, .cz = center.z,
            .radius = 0.0,
            .mat_type = 0,
            .r = 0.8, .g = 0.8, .b = 0.8,
            .param = 0.0,
        },
    };
}

fn buildGpuSpheres(scene: *const sc.Scene, ally: std.mem.Allocator) ![]CSphere {
    const out = try ally.alloc(CSphere, scene.spheres.len);
    for (scene.spheres, 0..) |sp, i| {
        const mtl = scene.materials[sp.mat_idx];
        const encoded = encodeMaterial(mtl, sp.center);
        out[i] = .{
            .cx = sp.center.x,
            .cy = sp.center.y,
            .cz = sp.center.z,
            .radius = sp.radius,
            .mat_type = encoded.mat_type,
            .r = encoded.r,
            .g = encoded.g,
            .b = encoded.b,
            .param = encoded.param,
        };
    }
    return out;
}

const CCamera = extern struct {
    origin: [3]f32,
    lower_left: [3]f32,
    horizontal: [3]f32,
    vertical: [3]f32,
    lens_radius: f32,
};

const RenderFn = *const fn (
    framebuffer: [*]f32,
    width: i32,
    height: i32,
    samples: i32,
    spheres: ?[*]CSphere,
    num_spheres: i32,
    camera: CCamera,
    bg_r: f32,
    bg_g: f32,
    bg_b: f32,
    seed: u64,
) callconv(.c) void;

pub fn renderGpu(
    fb: *rt.Framebuffer,
    scene: *const sc.Scene,
    camera: *const cam.Camera,
    samples: u32,
    seed: u64,
    ally: std.mem.Allocator,
) bool {
    const lib = openRenderer() orelse return false;
    defer _ = FreeLibrary(lib);

    const symbol = GetProcAddress(lib, "nebula_render_gpu") orelse return false;
    const render_fn: RenderFn = @ptrCast(@alignCast(symbol));

    const gpu_spheres = buildGpuSpheres(scene, ally) catch return false;
    defer ally.free(gpu_spheres);

    const cc = CCamera{
        .origin = .{ camera.origin.x, camera.origin.y, camera.origin.z },
        .lower_left = .{ camera.lower_left.x, camera.lower_left.y, camera.lower_left.z },
        .horizontal = .{ camera.horizontal.x, camera.horizontal.y, camera.horizontal.z },
        .vertical = .{ camera.vertical.x, camera.vertical.y, camera.vertical.z },
        .lens_radius = camera.lens_radius,
    };

    const raw_ptr: [*]f32 = @ptrCast(fb.pixels.ptr);
    render_fn(
        raw_ptr,
        @intCast(fb.width),
        @intCast(fb.height),
        @intCast(samples),
        if (gpu_spheres.len > 0) gpu_spheres.ptr else null,
        @intCast(gpu_spheres.len),
        cc,
        scene.background.x,
        scene.background.y,
        scene.background.z,
        seed,
    );
    
    return true;
}

fn openRenderer() ?*anyopaque {
    const dll_name = std.unicode.utf8ToUtf16LeStringLiteral("nebula_cuda.dll");
    const LOAD_LIBRARY_SEARCH_DEFAULT_DIRS = 0x1000;
    return LoadLibraryExW(dll_name, null, LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
}

pub fn renderEvent(fb: *rt.Framebuffer, samples: u32, seed: u64, event: c_int, entry: [:0]const u8) bool {
    const lib = openRenderer() orelse return false;
    defer _ = FreeLibrary(lib);
    const symbol = GetProcAddress(lib, entry) orelse return false;
    const render: *const fn ([*]Vec3, c_int, c_int, c_int, u64, c_int) callconv(.c) c_int = @ptrCast(@alignCast(symbol));
    return render(fb.pixels.ptr, @intCast(fb.width), @intCast(fb.height), @intCast(samples), seed, event) != 0;
}
