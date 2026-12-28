/// Procedural scene generators — each returns a Scene populated with beautiful, minimalistic layouts.
const std = @import("std");
const m = @import("math.zig");
const mat = @import("material.zig");
const sc = @import("scene.zig");
const mood_ns = @import("mood.zig");
const Vec3 = m.Vec3;
const Rng = m.Rng;
const Scene = sc.Scene;
const Sphere = sc.Sphere;
const Plane = sc.Plane;
const Texture = mat.Texture;
const Material = mat.Material;
const Mood = mood_ns.Mood;
const Allocator = std.mem.Allocator;

// ─── Builder helpers ──────────────────────────────────────────────────────────

const Builder = struct {
    spheres: std.ArrayListUnmanaged(Sphere),
    planes: std.ArrayListUnmanaged(Plane),
    materials: std.ArrayListUnmanaged(Material),
    allocator: Allocator,

    fn init(ally: Allocator) Builder {
        return .{
            .spheres = .{},
            .planes = .{},
            .materials = .{},
            .allocator = ally,
        };
    }

    fn addMat(self: *Builder, material: Material) !u32 {
        const idx: u32 = @intCast(self.materials.items.len);
        try self.materials.append(self.allocator, material);
        return idx;
    }

    fn addSphere(self: *Builder, center: Vec3, radius: f32, mid: u32) !void {
        try self.spheres.append(self.allocator, .{ .center = center, .radius = radius, .mat_idx = mid });
    }

    fn addPlane(self: *Builder, normal: Vec3, d: f32, mid: u32) !void {
        try self.planes.append(self.allocator, .{ .normal = normal, .d = d, .mat_idx = mid });
    }

    fn toScene(self: *Builder, bg: Vec3, ally: Allocator) !Scene {
        const sphslice = try self.spheres.toOwnedSlice(self.allocator);
        const bvh = try sc.buildBvh(ally, sphslice);
        return Scene{
            .spheres = sphslice,
            .planes = try self.planes.toOwnedSlice(self.allocator),
            .materials = try self.materials.toOwnedSlice(self.allocator),
            .bvh = bvh,
            .background = bg,
        };
    }
};

fn randSign(rng: *Rng) f32 {
    return if (rng.float() < 0.5) -1.0 else 1.0;
}

fn randVec(rng: *Rng, x: f32, y: f32, z: f32) Vec3 {
    return .{
        .x = rng.range(-x, x),
        .y = rng.range(-y, y),
        .z = rng.range(-z, z),
    };
}

fn lorenzStep(p: Vec3, sigma: f32, rho: f32, beta: f32, dt: f32) Vec3 {
    const dx = sigma * (p.y - p.x);
    const dy = p.x * (rho - p.z) - p.y;
    const dz = p.x * p.y - beta * p.z;
    return .{
        .x = p.x + dx * dt,
        .y = p.y + dy * dt,
        .z = p.z + dz * dt,
    };
}

fn formulaColor(base: Vec3, p: Vec3, strand: u32, step: u32) Vec3 {
    const t = @as(f32, @floatFromInt(step));
    const s = @as(f32, @floatFromInt(strand));
    const x = 0.5 + 0.5 * @sin(p.x * 0.8 + s * 1.4 + t * 0.02);
    const y = 0.5 + 0.5 * @sin(p.y * 0.9 + s * 0.7 + t * 0.015);
    const z = 0.5 + 0.5 * @sin(p.z * 0.85 + s * 1.9 + t * 0.01);
    const spectral = Vec3{ .x = x, .y = y, .z = z };
    return Vec3.lerp(base, spectral, 0.55);
}

fn rdWrap(idx: isize, size: usize) usize {
    const n: isize = @intCast(size);
    return @intCast(@mod(idx, n));
}

fn rdSample(field: []const f32, x: isize, y: isize, w: usize, h: usize) f32 {
    const xx = rdWrap(x, w);
    const yy = rdWrap(y, h);
    return field[yy * w + xx];
}

fn rdLaplacian(field: []const f32, x: usize, y: usize, w: usize, h: usize) f32 {
    const xi: isize = @intCast(x);
    const yi: isize = @intCast(y);
    const center = rdSample(field, xi, yi, w, h) * -1.0;
    const orth = rdSample(field, xi - 1, yi, w, h) +
        rdSample(field, xi + 1, yi, w, h) +
        rdSample(field, xi, yi - 1, w, h) +
        rdSample(field, xi, yi + 1, w, h);
    const diag = rdSample(field, xi - 1, yi - 1, w, h) +
        rdSample(field, xi + 1, yi - 1, w, h) +
        rdSample(field, xi - 1, yi + 1, w, h) +
        rdSample(field, xi + 1, yi + 1, w, h);
    return center + orth * 0.2 + diag * 0.05;
}

// ─── 1. Eclipse Monolith ──────────────────────────────────────────────────────

pub fn eclipseMonolith(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const floor_tint = mood_ns.randomColor(mood, rng);
    const floor_mat = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(floor_tint, .{ .x = 0.03, .y = 0.03, .z = 0.04 }, 0.8), .fuzz = rng.range(0.0, 0.08) } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    const monolith_dark = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(floor_tint, .{ .x = 0.01, .y = 0.01, .z = 0.02 }, 0.8) } } });
    const monolith_gloss = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(floor_tint, Vec3.one, 0.35), .fuzz = rng.range(0.0, 0.15) } });

    const count = @as(u32, @intCast(rng.usize_range(1, 4)));
    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const lane = @as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(count - 1)) * 0.5;
        const base = Vec3{
            .x = lane * rng.range(3.0, 5.5) + rng.range(-1.5, 1.5),
            .y = rng.range(1.8, 3.8),
            .z = -rng.range(6.0, 15.0),
        };
        const radius = rng.range(1.8, 3.8);
        const mid = if (rng.float() < 0.65) monolith_dark else monolith_gloss;
        try b.addSphere(base, radius, mid);

        if (rng.float() > 0.35) {
            const cap = Vec3{
                .x = base.x + rng.range(-0.5, 0.5),
                .y = base.y + radius * rng.range(0.35, 0.9),
                .z = base.z + rng.range(-0.6, 0.6),
            };
            try b.addSphere(cap, radius * rng.range(0.28, 0.55), if (rng.float() < 0.5) monolith_gloss else monolith_dark);
        }
    }

    const sun_color = mood_ns.randomColor(mood, rng);
    const bright_sun = Vec3.lerp(sun_color, Vec3.one, 0.45);
    const sun_mat = try b.addMat(.{ .emissive = .{ .color = bright_sun, .strength = 15.0 } });

    const offset_x = rng.range(0.4, 2.2) * randSign(rng);
    const offset_y = rng.range(4.0, 7.0);
    try b.addSphere(.{ .x = offset_x, .y = offset_y, .z = -rng.range(16.0, 24.0) }, rng.range(4.5, 8.0), sun_mat);

    if (rng.float() > 0.5) {
        const halo = try b.addMat(.{ .emissive = .{ .color = Vec3.lerp(sun_color, Vec3.one, 0.65), .strength = rng.range(4.0, 10.0) } });
        try b.addSphere(.{ .x = offset_x * 0.35, .y = offset_y * 0.55, .z = -rng.range(12.0, 18.0) }, rng.range(1.0, 2.2), halo);
    }

    const glass_mat = try b.addMat(.{ .dielectric = .{ .ior = 1.5 } });
    try b.addSphere(.{
        .x = offset_x * -rng.range(1.0, 2.2),
        .y = rng.range(0.5, 1.3),
        .z = -rng.range(5.0, 9.0),
    }, rng.range(0.45, 0.9), glass_mat);

    const bg = Vec3.lerp(floor_tint, .{ .x = 0.005, .y = 0.005, .z = 0.01 }, 0.85);
    return b.toScene(bg, ally);
}

// ─── 2. Glass Sculptures ──────────────────────────────────────────────────────

pub fn glassSculptures(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const floor_tint = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, 0.65);
    const floor_mat = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = floor_tint } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    const glass_mat = try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.35, 2.1) } });
    const metal_mat = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(floor_tint, Vec3.one, 0.35), .fuzz = rng.range(0.0, 0.14) } });

    const sculpt_count = @as(u32, @intCast(rng.usize_range(3, 7)));
    const span = rng.range(2.5, 6.5);
    var i: u32 = 0;
    while (i < sculpt_count) : (i += 1) {
        const t = if (sculpt_count == 1) 0.5 else @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(sculpt_count - 1));
        const center = Vec3{
            .x = (t - 0.5) * span + rng.range(-0.8, 0.8),
            .y = rng.range(0.7, 2.6),
            .z = -rng.range(3.5, 9.5),
        };
        const radius = rng.range(0.45, 1.75);
        const mat_idx = switch (i % 3) {
            0 => glass_mat,
            1 => metal_mat,
            else => try b.addMat(.{ .toon = .{ .color = mood_ns.randomColor(mood, rng), .bands = rng.range(3.0, 7.0) } }),
        };
        try b.addSphere(center, radius, mat_idx);

        if (rng.float() > 0.45) {
            const partner = Vec3{
                .x = center.x + rng.range(-1.0, 1.0),
                .y = center.y + rng.range(-0.5, 1.0),
                .z = center.z + rng.range(-0.9, 0.9),
            };
            const partner_mid = if (rng.float() < 0.6) glass_mat else metal_mat;
            try b.addSphere(partner, radius * rng.range(0.45, 0.85), partner_mid);
        }
    }

    const light_count = @as(u32, @intCast(rng.usize_range(1, 4)));
    var l: u32 = 0;
    while (l < light_count) : (l += 1) {
        const c = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, rng.range(0.2, 0.65));
        const light = try b.addMat(.{ .emissive = .{ .color = c, .strength = rng.range(4.0, 12.0) } });
        const x = rng.range(-12.0, 12.0);
        const y = rng.range(9.0, 18.0);
        const z = rng.range(-8.0, 8.0);
        try b.addSphere(.{ .x = x, .y = y, .z = z }, rng.range(2.5, 6.0), light);
    }

    const bg = Vec3.lerp(floor_tint, .{ .x = 0.92, .y = 0.95, .z = 1.0 }, 0.55);
    return b.toScene(bg, ally);
}

// ─── 3. Abstract Dunes ────────────────────────────────────────────────────────

pub fn abstractDunes(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const base_color = mood_ns.randomColor(mood, rng);
    const shadow_color = Vec3.lerp(base_color, .{ .x = 0.03, .y = 0.03, .z = 0.05 }, 0.85);

    const floor_mat = try b.addMat(.{ .metal = .{ .albedo = shadow_color, .fuzz = rng.range(0.25, 0.8) } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    const dune_mat_a = try b.addMat(.{ .lambertian = .{ .tex = .{ .marble = .{ .base = Vec3.lerp(base_color, Vec3.one, 0.16), .scale = rng.range(0.12, 0.45) } } } });
    const dune_mat_b = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(base_color, Vec3.splat(0.08), 0.28) } } });
    const contrast_sun = Vec3{
        .x = 1.0 - base_color.x,
        .y = 1.0 - base_color.y,
        .z = 1.0 - base_color.z,
    };
    const bright_sun = Vec3.lerp(contrast_sun, Vec3.one, 0.7);

    const dune_count = @as(u32, @intCast(rng.usize_range(3, 7)));
    var i: u32 = 0;
    while (i < dune_count) : (i += 1) {
        const side = @as(f32, @floatFromInt(i)) - @as(f32, @floatFromInt(dune_count - 1)) * 0.5;
        const center = Vec3{
            .x = side * rng.range(10.0, 18.0) + rng.range(-3.0, 3.0),
            .y = -rng.range(28.0, 95.0),
            .z = -rng.range(10.0, 55.0),
        };
        const radius = rng.range(20.0, 70.0);
        try b.addSphere(center, radius, if (i % 2 == 0) dune_mat_a else dune_mat_b);
    }

    const sun_mat = try b.addMat(.{ .emissive = .{ .color = bright_sun, .strength = 20.0 } });
    const sun_x = rng.range(-35.0, 35.0);
    try b.addSphere(.{ .x = sun_x, .y = rng.range(1.0, 5.0), .z = -rng.range(35.0, 80.0) }, rng.range(5.0, 11.0), sun_mat);

    const mirror_mat = try b.addMat(.{ .metal = .{ .albedo = .{ .x = 0.9, .y = 0.9, .z = 0.9 }, .fuzz = 0.0 } });
    if (rng.float() > 0.3) {
        try b.addSphere(.{
            .x = rng.range(-8.0, 8.0),
            .y = rng.range(2.0, 7.0),
            .z = -rng.range(6.0, 16.0),
        }, rng.range(0.8, 1.8), mirror_mat);
    }

    const sky_color = Vec3.lerp(Vec3.scale(base_color, 0.35), Vec3{ .x = 0.02, .y = 0.02, .z = 0.05 }, 0.55);
    return b.toScene(sky_color, ally);
}

// ─── 4. Chaos Mega-Fractal ──────────────────────────────────────────────────

pub fn megaFractal(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    _ = rng;
    _ = mood;
    var b = Builder.init(ally);

    // By generating 0 spheres, we signal the CUDA backend to switch to
    // the secondary rendering module: a pure-math, raymarched SDF path tracer.
    // This allows it to generate impossibly complex Mandelbulbs and Black Holes.

    const bg = Vec3{ .x = 0.005, .y = 0.005, .z = 0.008 }; // Pitch black atmosphere
    return b.toScene(bg, ally);
}

// ─── 5. Chaos Swarm (GPU-heavy sphere field) ────────────────────────────────

pub fn chaosSwarm(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const grid_n: i32 = if (mood.kind == .chaos) @as(i32, @intCast(rng.usize_range(14, 22))) else @as(i32, @intCast(rng.usize_range(9, 15)));
    const spacing: f32 = rng.range(1.0, 2.5);
    const base = mood_ns.randomColor(mood, rng);

    const floor = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(base, Vec3.splat(0.04), 0.75), .fuzz = rng.range(0.08, 0.35) } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, -4.0, floor);

    var gz: i32 = -grid_n;
    while (gz <= grid_n) : (gz += 1) {
        var gx: i32 = -grid_n;
        while (gx <= grid_n) : (gx += 1) {
            const density: f32 = if (mood.kind == .chaos) 0.52 else 0.66;
            if (rng.float() > density) continue;

            const fx: f32 = @floatFromInt(gx);
            const fz: f32 = @floatFromInt(gz);
            const jitter = Vec3{ .x = rng.range(-0.8, 0.8), .y = rng.range(-0.35, 3.0), .z = rng.range(-0.8, 0.8) };
            const pos = Vec3{ .x = fx * spacing + jitter.x, .y = jitter.y, .z = -15.0 + fz * spacing + jitter.z };
            const radius = rng.range(0.1, 1.15);

            const roll = rng.float();
            const mat_idx = if (roll < mood.emit_chance) blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .emissive = .{ .color = c, .strength = rng.range(2.0, 22.0) } });
            } else if (roll < mood.emit_chance + mood.glass_chance + 0.12) blk: {
                break :blk try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.2, 2.35) } });
            } else if (roll < 0.58) blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .lambertian = .{ .tex = .{ .noise = .{ .base = c, .scale = rng.range(0.8, 10.0) } } } });
            } else blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .metal = .{ .albedo = c, .fuzz = rng.range(0.0, 0.45) } });
            };

            try b.addSphere(pos, radius, mat_idx);

            if (rng.float() > 0.72 and radius > 0.35) {
                try b.addSphere(.{
                    .x = pos.x + rng.range(-0.55, 0.55),
                    .y = pos.y + radius * rng.range(0.25, 0.85),
                    .z = pos.z + rng.range(-0.55, 0.55),
                }, radius * rng.range(0.35, 0.75), mat_idx);
            }
        }
    }

    if (rng.float() > 0.45) {
        const glow_color = mood_ns.randomColor(mood, rng);
        const glow = try b.addMat(.{ .emissive = .{ .color = glow_color, .strength = rng.range(3.0, 14.0) } });
        try b.addSphere(.{ .x = rng.range(-10.0, 10.0), .y = rng.range(4.0, 10.0), .z = -rng.range(8.0, 20.0) }, rng.range(1.8, 4.5), glow);
    }

    const sky = Vec3.lerp(base, Vec3{ .x = 0.01, .y = 0.01, .z = 0.03 }, rng.range(0.6, 0.9));
    return b.toScene(sky, ally);
}

// ─── 6. Aurora Spires (architectural glass towers) ─────────────────────────

pub fn auroraSpires(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const base = mood_ns.randomColor(mood, rng);
    const dark = Vec3.lerp(base, .{ .x = 0.02, .y = 0.02, .z = 0.03 }, 0.9);
    const floor = try b.addMat(.{ .lambertian = .{ .tex = .{ .checker = .{
        .even = Vec3.lerp(base, Vec3.one, 0.25),
        .odd = dark,
        .scale = rng.range(0.35, 1.1),
    } } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor);

    const pillar_count = @as(u32, @intCast(rng.usize_range(4, 9)));
    const span = rng.range(8.0, 18.0);
    const glass = try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.35, 1.95) } });
    const metal = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(base, Vec3.one, 0.45), .fuzz = rng.range(0.0, 0.2) } });
    const toon = try b.addMat(.{ .toon = .{ .color = Vec3.lerp(base, Vec3.one, 0.2), .bands = rng.range(3.0, 7.0) } });

    var i: u32 = 0;
    while (i < pillar_count) : (i += 1) {
        const t = if (pillar_count == 1) 0.5 else @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(pillar_count - 1));
        const lane = (t - 0.5) * span;
        const depth = -rng.range(5.0, 18.0);
        const base_y = rng.range(0.4, 1.8);
        const segments = @as(u32, @intCast(rng.usize_range(3, 7)));
        var s: u32 = 0;
        while (s < segments) : (s += 1) {
            const height = base_y + @as(f32, @floatFromInt(s)) * rng.range(0.7, 1.6);
            const sway = @as(f32, @floatFromInt(s)) * rng.range(-0.22, 0.22);
            const center = Vec3{
                .x = lane + sway + rng.range(-0.45, 0.45),
                .y = height,
                .z = depth + rng.range(-0.8, 0.8),
            };
            const radius = rng.range(0.45, 1.35) * (if (s == segments - 1) rng.range(0.8, 1.25) else 1.0);
            const mat_idx = if (s == segments - 1) blk: {
                break :blk if (rng.float() < 0.45) glass else if (rng.float() < 0.7) toon else metal;
            } else if (s % 2 == 0) glass else metal;
            try b.addSphere(center, radius, mat_idx);
        }
    }

    const accent_count = @as(u32, @intCast(rng.usize_range(1, 4)));
    var a: u32 = 0;
    while (a < accent_count) : (a += 1) {
        const c = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, rng.range(0.35, 0.8));
        const accent = try b.addMat(.{ .emissive = .{ .color = c, .strength = rng.range(5.0, 14.0) } });
        try b.addSphere(.{
            .x = rng.range(-12.0, 12.0),
            .y = rng.range(8.0, 18.0),
            .z = -rng.range(7.0, 24.0),
        }, rng.range(1.5, 4.0), accent);
    }

    const sky = Vec3.lerp(base, Vec3{ .x = 0.02, .y = 0.03, .z = 0.06 }, 0.7);
    return b.toScene(sky, ally);
}

// ─── 7. Formula Field (Lorenz attractor / scientific ink) ───────────────────

pub fn formulaField(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const paper = Vec3.lerp(Vec3.one, mood_ns.randomColor(mood, rng), if (mood.kind == .strange) rng.range(0.08, 0.2) else rng.range(0.03, 0.12));
    const floor = try b.addMat(.{ .lambertian = .{ .tex = .{ .marble = .{
        .base = paper,
        .scale = if (mood.kind == .strange) rng.range(1.8, 5.0) else rng.range(0.8, 2.8),
    } } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor);

    const backdrop = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(paper, Vec3.splat(0.97), 0.4) } } });
    try b.addPlane(.{ .x = 0, .y = 0, .z = 1 }, -28.0, backdrop);

    const glass = try b.addMat(.{ .dielectric = .{ .ior = if (mood.kind == .strange) rng.range(1.6, 2.2) else rng.range(1.28, 1.92) } });
    const chrome = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, if (mood.kind == .strange) 0.45 else 0.7), .fuzz = if (mood.kind == .strange) rng.range(0.02, 0.18) else rng.range(0.0, 0.08) } });
    const ink = try b.addMat(.{ .lambertian = .{ .tex = .{ .noise = .{
        .base = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.splat(0.12), 0.55),
        .scale = if (mood.kind == .strange) rng.range(4.0, 12.0) else rng.range(1.5, 6.0),
    } } } });

    const strand_count = if (mood.kind == .strange) @as(u32, @intCast(rng.usize_range(5, 9))) else @as(u32, @intCast(rng.usize_range(2, 5)));
    const base_center = Vec3{
        .x = if (mood.kind == .strange) rng.range(-4.0, 4.0) else rng.range(-2.5, 2.5),
        .y = if (mood.kind == .strange) rng.range(1.0, 6.0) else rng.range(1.8, 4.5),
        .z = -if (mood.kind == .strange) rng.range(8.0, 22.0) else rng.range(10.0, 18.0),
    };

    var strand: u32 = 0;
    while (strand < strand_count) : (strand += 1) {
        const sigma = if (mood.kind == .strange) rng.range(9.0, 21.0) else rng.range(8.0, 15.5);
        const rho = if (mood.kind == .strange) rng.range(18.0, 48.0) else rng.range(20.0, 40.0);
        const beta = if (mood.kind == .strange) rng.range(1.8, 4.2) else rng.range(2.2, 3.5);
        const dt = if (mood.kind == .strange) rng.range(0.003, 0.012) else rng.range(0.004, 0.01);
        const scale = if (mood.kind == .strange) rng.range(2.8, 5.8) else rng.range(1.8, 3.8);
        const mirror: f32 = if ((strand & 1) == 0) 1.0 else -1.0;
        var p = if (mood.kind == .strange) randVec(rng, 0.32, 0.32, 0.32) else randVec(rng, 0.18, 0.18, 0.18);
        var step: u32 = 0;
        const total_steps: u32 = @intCast(rng.usize_range(if (mood.kind == .strange) 320 else 220, if (mood.kind == .strange) 620 else 420));
        while (step < total_steps) : (step += 1) {
            p = lorenzStep(p, sigma, rho, beta, dt);
            const sphere_interval: u32 = if (mood.kind == .strange) 1 else 2;
            if (step < 18 or step % sphere_interval != 0) continue;

            const mapped = Vec3{
                .x = base_center.x + mirror * p.x * scale + @sin(p.z * 0.35) * @as(f32, if (mood.kind == .strange) 0.8 else 0.2),
                .y = base_center.y + p.z * (scale * 0.42) + @as(f32, @floatFromInt(strand)) * 0.08,
                .z = base_center.z + p.y * scale + @cos(p.x * 0.25) * @as(f32, if (mood.kind == .strange) 0.6 else 0.15),
            };
            const speed = Vec3.len(p);
            const base_radius: f32 = if (mood.kind == .strange) 0.03 else 0.04;
            const speed_scale: f32 = if (mood.kind == .strange) 0.010 else 0.008;
            const max_radius: f32 = if (mood.kind == .strange) 0.6 else 0.42;
            const radius = std.math.clamp(base_radius + speed * speed_scale, 0.03, max_radius);
            const color = formulaColor(mood_ns.randomColor(mood, rng), p, strand, step);
            const mat_roll = rng.float();
            const emit_threshold: f32 = if (mood.kind == .strange) 0.33 else 0.2;
            const chrome_threshold: f32 = if (mood.kind == .strange) 0.58 else 0.5;
            const glass_threshold: f32 = if (mood.kind == .strange) 0.86 else 0.8;
            const mat_idx = if (mat_roll < emit_threshold) blk: {
                break :blk try b.addMat(.{ .emissive = .{ .color = color, .strength = rng.range(2.0, 10.0) } });
            } else if (mat_roll < chrome_threshold) chrome else if (mat_roll < glass_threshold) glass else ink;
            try b.addSphere(mapped, radius, mat_idx);

            const cap_interval: u32 = if (mood.kind == .strange) 7 else 11;
            if (step % cap_interval == 0) {
                const cap = try b.addMat(.{ .emissive = .{ .color = Vec3.lerp(color, Vec3.one, 0.65), .strength = rng.range(1.0, 4.5) } });
                try b.addSphere(Vec3.add(mapped, Vec3.scale(Vec3.normalize(p), if (mood.kind == .strange) 0.3 else 0.18)), radius * 0.55, cap);
            }
        }
    }

    const anchor = try b.addMat(.{ .emissive = .{ .color = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, 0.8), .strength = rng.range(6.0, 18.0) } });
    try b.addSphere(.{
        .x = base_center.x + rng.range(-2.0, 2.0),
        .y = base_center.y + rng.range(0.8, 2.2),
        .z = base_center.z + rng.range(-2.0, 2.0),
    }, rng.range(1.1, 2.8), anchor);

    if (rng.float() > 0.5) {
        const lens = try b.addMat(.{ .dielectric = .{ .ior = 1.6 } });
        try b.addSphere(.{
            .x = base_center.x + rng.range(-1.5, 1.5),
            .y = rng.range(0.7, 1.6),
            .z = base_center.z + rng.range(-4.0, 4.0),
        }, rng.range(0.8, 1.8), lens);
    }

    const sky = Vec3.lerp(paper, Vec3{ .x = 0.97, .y = 0.98, .z = 1.0 }, 0.4);
    return b.toScene(sky, ally);
}

// ─── 8. Reaction Field (Gray-Scott cellular chemistry) ────────────────────

pub fn reactionField(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const base = mood_ns.randomColor(mood, rng);
    const floor = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(Vec3.splat(0.98), base, 0.12) } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor);

    const w: usize = if (mood.kind == .strange) 132 else 96;
    const h: usize = if (mood.kind == .strange) 84 else 60;
    const n = w * h;
    const u_a = try ally.alloc(f32, n);
    defer ally.free(u_a);
    const v_a = try ally.alloc(f32, n);
    defer ally.free(v_a);
    const u_b = try ally.alloc(f32, n);
    defer ally.free(u_b);
    const v_b = try ally.alloc(f32, n);
    defer ally.free(v_b);

    @memset(u_a, 1.0);
    @memset(v_a, 0.0);
    @memset(u_b, 0.0);
    @memset(v_b, 0.0);

    const seed_spots: usize = if (mood.kind == .strange) 12 else 7;
    var s: usize = 0;
    while (s < seed_spots) : (s += 1) {
        const cx = rng.usize_range(0, w);
        const cy = rng.usize_range(0, h);
        const rad = rng.range(if (mood.kind == .strange) 4.0 else 2.0, if (mood.kind == .strange) 12.0 else 7.0);
        var y: usize = 0;
        while (y < h) : (y += 1) {
            var x: usize = 0;
            while (x < w) : (x += 1) {
                const dx = @as(f32, @floatFromInt(x)) - @as(f32, @floatFromInt(cx));
                const dy = @as(f32, @floatFromInt(y)) - @as(f32, @floatFromInt(cy));
                const d = @sqrt(dx * dx + dy * dy);
                if (d < rad) {
                    const idx = y * w + x;
                    v_a[idx] = @max(v_a[idx], 1.0 - d / rad);
                    u_a[idx] = @min(u_a[idx], 0.4);
                }
            }
        }
    }

    const diff_u: f32 = if (mood.kind == .strange) 0.18 else 0.16;
    const diff_v: f32 = if (mood.kind == .strange) 0.08 else 0.06;
    const feed = if (mood.kind == .strange) rng.range(0.028, 0.058) else rng.range(0.02, 0.045);
    const kill = if (mood.kind == .strange) rng.range(0.048, 0.078) else rng.range(0.045, 0.065);
    const dt: f32 = if (mood.kind == .strange) 1.0 else 0.9;
    const steps: usize = if (mood.kind == .strange) 2200 else 1200;

    var cur_u = u_a;
    var cur_v = v_a;
    var next_u = u_b;
    var next_v = v_b;
    var iter: usize = 0;
    while (iter < steps) : (iter += 1) {
        var y: usize = 0;
        while (y < h) : (y += 1) {
            var x: usize = 0;
            while (x < w) : (x += 1) {
                const idx = y * w + x;
                const u = cur_u[idx];
                const v = cur_v[idx];
                const uvv = u * v * v;
                const lap_u = rdLaplacian(cur_u, x, y, w, h);
                const lap_v = rdLaplacian(cur_v, x, y, w, h);
                const nu = u + (diff_u * lap_u - uvv + feed * (1.0 - u)) * dt;
                const nv = v + (diff_v * lap_v + uvv - (feed + kill) * v) * dt;
                next_u[idx] = std.math.clamp(nu, 0.0, 1.0);
                next_v[idx] = std.math.clamp(nv, 0.0, 1.0);
            }
        }
        std.mem.swap([]f32, &cur_u, &next_u);
        std.mem.swap([]f32, &cur_v, &next_v);
    }

    const span_x: f32 = if (mood.kind == .strange) 20.0 else 16.0;
    const span_z: f32 = if (mood.kind == .strange) 14.0 else 10.0;
    const elevate: f32 = if (mood.kind == .strange) 4.5 else 3.0;
    const detail: usize = if (mood.kind == .strange) 2 else 3;
    const threshold: f32 = if (mood.kind == .strange) 0.11 else 0.17;
    const gradient_height: f32 = if (mood.kind == .strange) 4.0 else 2.8;
    const radius_scale: f32 = if (mood.kind == .strange) 0.7 else 0.52;
    const max_radius: f32 = if (mood.kind == .strange) 1.0 else 0.72;

    var y: usize = 0;
    while (y < h) : (y += detail) {
        var x: usize = 0;
        while (x < w) : (x += detail) {
            const idx = y * w + x;
            const v = cur_v[idx];
            if (v < threshold) {
                continue;
            }

            const left = cur_v[y * w + if (x > 0) x - 1 else x];
            const right = cur_v[y * w + if (x + 1 < w) x + 1 else x];
            const up = cur_v[if (y > 0) (y - 1) * w + x else idx];
            const down = cur_v[if (y + 1 < h) (y + 1) * w + x else idx];
            const grad = @abs(left - right) + @abs(up - down);
            const world_x = ( @as(f32, @floatFromInt(x)) / @as(f32, @floatFromInt(w - 1)) - 0.5 ) * span_x;
            const world_z = -8.0 - (@as(f32, @floatFromInt(y)) / @as(f32, @floatFromInt(h - 1)) - 0.5) * span_z;
            const height = v * elevate + grad * gradient_height;
            const color = Vec3.lerp(base, Vec3{ .x = 0.95, .y = 0.98, .z = 1.0 }, v);
            const mat_idx = if (v > 0.72) blk: {
                break :blk try b.addMat(.{ .emissive = .{ .color = color, .strength = rng.range(2.0, 12.0) } });
            } else if (grad > 0.18) blk: {
                break :blk try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(color, Vec3.one, 0.35), .fuzz = rng.range(0.0, 0.12) } });
            } else blk: {
                break :blk try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = color } } });
            };

            const radius = std.math.clamp(0.06 + v * radius_scale + grad * 0.3, 0.05, max_radius);
            try b.addSphere(.{
                .x = world_x + rng.range(-0.18, 0.18),
                .y = height + rng.range(0.0, 0.5),
                .z = world_z + rng.range(-0.18, 0.18),
            }, radius, mat_idx);
        }
    }

    const halo = try b.addMat(.{ .emissive = .{ .color = Vec3.lerp(base, Vec3.one, 0.75), .strength = rng.range(4.0, 16.0) } });
    try b.addSphere(.{ .x = rng.range(-3.0, 3.0), .y = rng.range(4.0, 9.0), .z = -rng.range(12.0, 20.0) }, rng.range(1.2, 3.2), halo);

    const bg = Vec3.lerp(Vec3.splat(0.02), base, 0.16);
    return b.toScene(bg, ally);
}

// ─── 9. Assemblage Field (collage of solids, ribbons, and pattern planes) ───

pub fn assemblageField(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    const base = mood_ns.randomColor(mood, rng);
    const dark = Vec3.lerp(base, Vec3.splat(0.02), 0.88);
    const bright = Vec3.lerp(base, Vec3.one, 0.72);

    const floor = try b.addMat(.{ .lambertian = .{ .tex = .{ .checker = .{
        .even = Vec3.lerp(bright, Vec3.one, 0.3),
        .odd = dark,
        .scale = rng.range(0.7, 2.8),
    } } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor);

    const wall = try b.addMat(.{ .lambertian = .{ .tex = .{ .checker = .{
        .even = Vec3.lerp(base, Vec3.one, 0.4),
        .odd = Vec3.lerp(base, Vec3.splat(0.04), 0.8),
        .scale = rng.range(1.4, 4.0),
    } } } });
    try b.addPlane(.{ .x = 0, .y = 0, .z = 1 }, -24.0, wall);

    const side = try b.addMat(.{ .lambertian = .{ .tex = .{ .marble = .{
        .base = Vec3.lerp(base, Vec3.splat(0.1), 0.22),
        .scale = rng.range(0.8, 3.6),
    } } } });
    try b.addPlane(.{ .x = 1, .y = 0, .z = 0 }, 18.0, side);

    const glass = try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.25, 2.05) } });
    const metal = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(base, Vec3.one, 0.55), .fuzz = rng.range(0.0, 0.22) } });
    const toon = try b.addMat(.{ .toon = .{ .color = Vec3.lerp(base, Vec3.one, 0.25), .bands = rng.range(4.0, 8.0) } });
    const ink = try b.addMat(.{ .lambertian = .{ .tex = .{ .noise = .{ .base = Vec3.lerp(base, Vec3.splat(0.08), 0.4), .scale = rng.range(3.0, 9.0) } } } });
    const normal_idx = try b.addMat(.{ .normal_viz = .{} });

    const grid_x: i32 = if (mood.kind == .strange) 8 else 6;
    const grid_z: i32 = if (mood.kind == .strange) 8 else 5;
    const density: f32 = if (mood.kind == .strange) 0.88 else 0.75;
    var gz: i32 = -grid_z;
    while (gz <= grid_z) : (gz += 1) {
        var gx: i32 = -grid_x;
        while (gx <= grid_x) : (gx += 1) {
            if (rng.float() > density) continue;
            const fx: f32 = @floatFromInt(gx);
            const fz: f32 = @floatFromInt(gz);
            const lane = Vec3{
                .x = fx * rng.range(1.8, 3.2) + rng.range(-0.45, 0.45),
                .y = 0.0,
                .z = -8.0 + fz * rng.range(1.6, 2.8) + rng.range(-0.6, 0.6),
            };
            const stack: u32 = @as(u32, @intCast(rng.usize_range(2, if (mood.kind == .strange) 8 else 6)));
            var s: u32 = 0;
            while (s < stack) : (s += 1) {
                const h = @as(f32, @floatFromInt(s));
                const center = Vec3{
                    .x = lane.x + rng.range(-0.35, 0.35),
                    .y = 0.35 + h * rng.range(0.35, 1.2),
                    .z = lane.z + rng.range(-0.35, 0.35),
                };
                const radius = rng.range(0.18, 1.15) * (if (s == 0) 1.0 else rng.range(0.78, 1.12));
                const pick = rng.float();
                const mat_idx = if (pick < mood.emit_chance) blk: {
                    break :blk try b.addMat(.{ .emissive = .{ .color = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, 0.55), .strength = rng.range(2.0, 16.0) } });
                } else if (pick < mood.emit_chance + 0.2) glass else if (pick < 0.55) metal else if (pick < 0.8) toon else if (pick < 0.93) ink else normal_idx;
                try b.addSphere(center, radius, mat_idx);

                if (rng.float() > 0.6 and radius > 0.3) {
                    try b.addSphere(.{
                        .x = center.x + rng.range(-0.9, 0.9),
                        .y = center.y + rng.range(-0.4, 0.8),
                        .z = center.z + rng.range(-0.9, 0.9),
                    }, radius * rng.range(0.35, 0.7), mat_idx);
                }
            }
        }
    }

    const ribbon_count: u32 = if (mood.kind == .strange) 7 else 4;
    var r_idx: u32 = 0;
    while (r_idx < ribbon_count) : (r_idx += 1) {
        const z0 = -rng.range(6.0, 18.0);
        const x0 = rng.range(-12.0, 12.0);
        const amp_x = rng.range(2.0, 7.0);
        const amp_y = rng.range(0.8, 3.8);
        const freq = rng.range(0.4, 1.4);
        const segments: u32 = @as(u32, @intCast(rng.usize_range(18, 42)));
        var step: u32 = 0;
        while (step < segments) : (step += 1) {
            const t = if (segments == 1) 0.0 else @as(f32, @floatFromInt(step)) / @as(f32, @floatFromInt(segments - 1));
            const x = x0 + (t - 0.5) * 18.0 + @sin(t * std.math.pi * freq + @as(f32, @floatFromInt(r_idx)) * 0.7) * amp_x;
            const y = 1.5 + @sin(t * std.math.pi * 2.0 + @as(f32, @floatFromInt(r_idx)) * 1.3) * amp_y + t * rng.range(0.8, 2.5);
            const z = z0 + @cos(t * std.math.pi * freq + @as(f32, @floatFromInt(r_idx)) * 0.9) * amp_x * 0.5;
            const radius = rng.range(0.12, 0.55) * (0.7 + 0.3 * @sin(t * 6.0 + @as(f32, @floatFromInt(r_idx))));
            const ribbon_roll = rng.float();
            const ribbon_mat = if (ribbon_roll < 0.22) glass else if (ribbon_roll < 0.44) metal else if (ribbon_roll < 0.68) toon else if (ribbon_roll < 0.88) ink else normal_idx;
            try b.addSphere(.{ .x = x, .y = y, .z = z }, radius, ribbon_mat);
        }
    }

    const halo_count: u32 = if (mood.kind == .strange) 6 else 3;
    var h: u32 = 0;
    while (h < halo_count) : (h += 1) {
        const c = Vec3.lerp(mood_ns.randomColor(mood, rng), Vec3.one, rng.range(0.35, 0.85));
        const light = try b.addMat(.{ .emissive = .{ .color = c, .strength = rng.range(4.0, 18.0) } });
        try b.addSphere(.{
            .x = rng.range(-10.0, 10.0),
            .y = rng.range(7.0, 18.0),
            .z = -rng.range(8.0, 24.0),
        }, rng.range(1.4, 4.8), light);
    }

    const bg = Vec3.lerp(base, Vec3.splat(0.02), 0.65);
    return b.toScene(bg, ally);
}

// ─── Generator dispatcher ────────────────────────────────────────────────────

pub const GeneratorKind = enum { eclipse, glass, dunes, mega, swarm, spires, formula, reaction, assemblage };

pub fn generate(ally: Allocator, rng: *Rng, mood: *const Mood, kind: GeneratorKind) !Scene {
    return switch (kind) {
        .eclipse => eclipseMonolith(ally, rng, mood),
        .glass => glassSculptures(ally, rng, mood),
        .dunes => abstractDunes(ally, rng, mood),
        .mega => megaFractal(ally, rng, mood),
        .swarm => chaosSwarm(ally, rng, mood),
        .spires => auroraSpires(ally, rng, mood),
        .formula => formulaField(ally, rng, mood),
        .reaction => reactionField(ally, rng, mood),
        .assemblage => assemblageField(ally, rng, mood),
    };
}

pub fn randomKind(mood: *const Mood, rng: *Rng) GeneratorKind {
    const r = rng.float();
    return switch (mood.kind) {
        .strange => if (r < 0.1) .assemblage else if (r < 0.2) .reaction else if (r < 0.38) .formula else if (r < 0.58) .mega else if (r < 0.76) .spires else if (r < 0.9) .glass else .eclipse,
        .chaos => if (r < 0.28) .swarm else if (r < 0.52) .formula else if (r < 0.72) .spires else if (r < 0.9) .mega else .glass,
        .calm => if (r < 0.22) .glass else if (r < 0.44) .dunes else if (r < 0.7) .formula else if (r < 0.88) .spires else .eclipse,
        .geometric => if (r < 0.28) .spires else if (r < 0.52) .formula else if (r < 0.74) .swarm else if (r < 0.9) .eclipse else .mega,
        .random => if (r < 0.12) .swarm else if (r < 0.24) .glass else if (r < 0.38) .dunes else if (r < 0.54) .formula else if (r < 0.7) .reaction else if (r < 0.82) .assemblage else if (r < 0.92) .spires else .mega,
    };
}
