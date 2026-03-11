const std = @import("std");
const rt = @import("raytracer.zig");
const sc = @import("scene.zig");
const cam = @import("camera.zig");

const CSphere = extern struct {
    cx: f32, cy: f32, cz: f32,
    radius: f32,
    mat_type: i32,
    r: f32, g: f32, b: f32,
    param: f32,
};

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
    spheres: ?*CSphere,
    num_spheres: i32,
    camera: CCamera,
    bg_r: f32,
    bg_g: f32,
    bg_b: f32,
    seed: u64,
) callconv(.C) void;

pub fn renderGpu(
    fb: *rt.Framebuffer,
    scene: *const sc.Scene,
    camera: *const cam.Camera,
    samples: u32,
    seed: u64,
    _: std.mem.Allocator,
) bool {
    var lib = std.DynLib.open("nebula_cuda.dll") catch {
        return false;
    };
    defer lib.close();

    const render_fn = lib.lookup(RenderFn, "nebula_render_gpu") orelse return false;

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
        null,
        0,
        cc,
        scene.background.x,
        scene.background.y,
        scene.background.z,
        seed,
    );
    
    return true;
}
