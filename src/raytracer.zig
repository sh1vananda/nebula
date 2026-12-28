/// CPU multithreaded path tracer using a group of tile jobs.
const std  = @import("std");
const m    = @import("math.zig");
const mat  = @import("material.zig");
const sc   = @import("scene.zig");
const cam  = @import("camera.zig");
const Vec3 = m.Vec3;
const Ray  = m.Ray;
const Rng  = m.Rng;

const MAX_DEPTH: u32 = 12;
const TILE_W: u32 = 64;
const TILE_H: u32 = 64;

pub const Framebuffer = struct {
    pixels: []Vec3,   // linear HDR, row-major
    width:  u32,
    height: u32,
    allocator: std.mem.Allocator,

    pub fn init(ally: std.mem.Allocator, w: u32, h: u32) !Framebuffer {
        const px = try ally.alloc(Vec3, w * h);
        @memset(px, Vec3.zero);
        return .{ .pixels=px, .width=w, .height=h, .allocator=ally };
    }
    pub fn deinit(self: *Framebuffer) void {
        self.allocator.free(self.pixels);
    }
    pub fn set(self: *Framebuffer, x: u32, y: u32, v: Vec3) void {
        self.pixels[y * self.width + x] = v;
    }
};

// ─── Ray colour ───────────────────────────────────────────────────────────────

fn rayColor(ray: Ray, scene: *const sc.Scene, depth: u32, rng: *Rng) Vec3 {
    if (depth == 0) return Vec3.zero;

    if (scene.hit(ray, 0.001, std.math.floatMax(f32))) |rec| {
        const material = scene.materials[rec.mat_idx];
        const emitted  = material.emitted();

        if (material.scatter(ray, rec.p, rec.normal, rec.front, rec.u, rec.v, rng)) |scatter| {
            const incoming = rayColor(scatter.ray, scene, depth-1, rng);
            return Vec3.add(emitted, Vec3.mul(scatter.attenuation, incoming));
        }
        return emitted;
    }

    // Patterned backdrop instead of a smooth sky gradient.
    const unit = Vec3.normalize(ray.dir);
    const bands = 0.5 + 0.5 * @sin(unit.x * 7.0 + unit.y * 11.0 + unit.z * 5.0);
    const weave = 0.35 + 0.65 * @abs(@sin(unit.x * 13.0) * @sin(unit.y * 9.0) * @sin(unit.z * 7.0));
    const tint = Vec3.lerp(scene.background, Vec3.add(scene.background, Vec3.splat(0.35)), bands);
    return Vec3.scale(tint, weave);
}

// ─── Tile task ───────────────────────────────────────────────────────────────

const TileJob = struct {
    fb:      *Framebuffer,
    scene:   *const sc.Scene,
    camera:  *const cam.Camera,
    samples: u32,
    x0: u32, y0: u32, x1: u32, y1: u32,
    seed: u64,
};

fn renderTile(job: TileJob) void {
    const w: f32 = @floatFromInt(job.fb.width);
    const h: f32 = @floatFromInt(job.fb.height);
    // Each tile gets its own PRNG seeded by (tile_x, tile_y, global_seed)
    var rng = Rng.init(job.seed ^ (@as(u64, job.x0) << 32) ^ job.y0);

    var y = job.y0;
    while (y < job.y1) : (y += 1) {
        var x = job.x0;
        while (x < job.x1) : (x += 1) {
            var acc = Vec3.zero;
            var s: u32 = 0;
            while (s < job.samples) : (s += 1) {
                const u = (@as(f32, @floatFromInt(x)) + rng.float()) / w;
                const v = 1.0 - (@as(f32, @floatFromInt(y)) + rng.float()) / h;
                const ray = job.camera.getRay(u, v, &rng);
                acc = Vec3.add(acc, rayColor(ray, job.scene, MAX_DEPTH, &rng));
            }
            const inv: f32 = 1.0 / @as(f32, @floatFromInt(job.samples));
            job.fb.set(x, y, Vec3.scale(acc, inv));
        }
    }
}

// ─── Public API ───────────────────────────────────────────────────────────────

pub fn render(
    fb:      *Framebuffer,
    scene:   *const sc.Scene,
    camera:  *const cam.Camera,
    samples: u32,
    seed:    u64,
    io:      std.Io,
    ally:    std.mem.Allocator,
) !void {
    const w = fb.width;
    const h = fb.height;

    const tiles_x = (w + TILE_W - 1) / TILE_W;
    const tiles_y = (h + TILE_H - 1) / TILE_H;
    const total   = tiles_x * tiles_y;

    // Build job list
    const jobs = try ally.alloc(TileJob, total);
    defer ally.free(jobs);

    var idx: u32 = 0;
    var ty: u32 = 0;
    while (ty < tiles_y) : (ty += 1) {
        var tx: u32 = 0;
        while (tx < tiles_x) : (tx += 1) {
            jobs[idx] = TileJob{
                .fb      = fb,
                .scene   = scene,
                .camera  = camera,
                .samples = samples,
                .x0 = tx * TILE_W,
                .y0 = ty * TILE_H,
                .x1 = @min((tx+1)*TILE_W, w),
                .y1 = @min((ty+1)*TILE_H, h),
                .seed = seed,
            };
            idx += 1;
        }
    }

    var group: std.Io.Group = .init;
    defer group.cancel(io);
    for (jobs) |job| group.async(io, renderTile, .{job});
    try group.await(io);
}
