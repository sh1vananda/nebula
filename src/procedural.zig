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

// ─── 1. Eclipse Monolith ──────────────────────────────────────────────────────

pub fn eclipseMonolith(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    // Floor: Dark mirror plane
    const floor_mat = try b.addMat(.{ .metal = .{ .albedo = .{ .x = 0.05, .y = 0.05, .z = 0.06 }, .fuzz = 0.02 } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    // Dark sleek monolith (sphere) resting perfectly on the floor
    const monolith_mat = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = .{ .x = 0.02, .y = 0.02, .z = 0.02 } } } });
    try b.addSphere(.{ .x = 0, .y = 3, .z = -10 }, 3.0, monolith_mat);

    // Emissive sun directly behind the monolith, slightly offset
    const sun_color = mood_ns.randomColor(mood, rng);
    const bright_sun = Vec3.lerp(sun_color, Vec3.one, 0.4); // Whiten the core
    const sun_mat = try b.addMat(.{ .emissive = .{ .color = bright_sun, .strength = 15.0 } });

    // Position sun behind, slightly up and slightly right for a rim light eclipse effect
    const offset_x = rng.range(0.2, 1.5) * (if (rng.float() < 0.5) @as(f32, 1) else @as(f32, -1));
    try b.addSphere(.{ .x = offset_x, .y = 5.0, .z = -20 }, 6.0, sun_mat);

    // Tiny orbiting glass sphere
    const glass_mat = try b.addMat(.{ .dielectric = .{ .ior = 1.5 } });
    try b.addSphere(.{ .x = offset_x * -1.5, .y = 0.6, .z = -6 }, 0.6, glass_mat);

    const bg = Vec3{ .x = 0.01, .y = 0.01, .z = 0.015 }; // Deep dark space background
    return b.toScene(bg, ally);
}

// ─── 2. Glass Sculptures ──────────────────────────────────────────────────────

pub fn glassSculptures(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    // Very soft, bright matte floor (like a cyclorama studio)
    const floor_mat = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = .{ .x = 0.9, .y = 0.9, .z = 0.9 } } } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    // 2 or 3 intersecting/touching glass and metal spheres mapping caustics to the floor
    const glass_mat = try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.4, 2.0) } });
    const metal_mat = try b.addMat(.{ .metal = .{ .albedo = .{ .x = 0.8, .y = 0.8, .z = 0.85 }, .fuzz = rng.range(0, 0.1) } });

    // Main large glass object
    try b.addSphere(.{ .x = -0.5, .y = 1.5, .z = -6 }, 1.5, glass_mat);

    // Embedded metal core or secondary touching orb
    if (rng.float() > 0.5) {
        try b.addSphere(.{ .x = 1.0, .y = 1.0, .z = -5 }, 1.0, metal_mat);
    } else {
        try b.addSphere(.{ .x = -0.5, .y = 1.5, .z = -6 }, 0.8, metal_mat); // inner floating metal
    }

    // A third smaller accent orb, colored pastel glass
    const accent_color = mood_ns.randomColor(mood, rng);
    const accent_mat = try b.addMat(.{ .dielectric = .{ .ior = 1.7 } }); // Pure glass, but bathed in colored light instead
    try b.addSphere(.{ .x = 1.5, .y = 0.5, .z = -4 }, 0.5, accent_mat);

    // Soft overhead softbox lights
    const light1 = try b.addMat(.{ .emissive = .{ .color = accent_color, .strength = 8.0 } });
    try b.addSphere(.{ .x = -10, .y = 15, .z = -5 }, 4.0, light1); // large soft colored light left

    const light2 = try b.addMat(.{ .emissive = .{ .color = .{ .x = 1, .y = 1, .z = 1 }, .strength = 5.0 } });
    try b.addSphere(.{ .x = 10, .y = 15, .z = 5 }, 5.0, light2); // white fill light

    const bg = Vec3{ .x = 0.8, .y = 0.85, .z = 0.9 }; // Bright clean background
    return b.toScene(bg, ally);
}

// ─── 3. Abstract Dunes ────────────────────────────────────────────────────────

pub fn abstractDunes(ally: Allocator, rng: *Rng, mood: *const Mood) !Scene {
    var b = Builder.init(ally);

    // Warm, saturated base palette
    const base_color = mood_ns.randomColor(mood, rng);

    // Floor acts as atmospheric ground base
    const floor_mat = try b.addMat(.{ .metal = .{ .albedo = base_color, .fuzz = 0.6 } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, 0.0, floor_mat);

    // Create 3 massive intersecting spheres acting as soft, rolling, abstract dunes
    const dune_mat1 = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(base_color, .{ .x = 1, .y = 1, .z = 1 }, 0.1) } } });
    const dune_mat2 = try b.addMat(.{ .lambertian = .{ .tex = .{ .solid = Vec3.lerp(base_color, .{ .x = 0, .y = 0, .z = 0 }, 0.2) } } });

    try b.addSphere(.{ .x = -15, .y = -45, .z = -40 }, 50.0, dune_mat1); // Left far dune
    try b.addSphere(.{ .x = 20, .y = -35, .z = -30 }, 40.0, dune_mat2); // Right close dune
    try b.addSphere(.{ .x = -5, .y = -90, .z = -15 }, 92.0, dune_mat1); // Center floor dune

    // Setting low sun casting dramatic long shadows
    const contrast_sun = Vec3{ .x = 1.0 - base_color.x, .y = 1.0 - base_color.y, .z = 1.0 - base_color.z };
    const bright_sun = Vec3.lerp(contrast_sun, Vec3.one, 0.7);
    const sun_mat = try b.addMat(.{ .emissive = .{ .color = bright_sun, .strength = 20.0 } });

    try b.addSphere(.{ .x = -30, .y = 2, .z = -60 }, 8.0, sun_mat);

    // A tiny floating perfect mirror sphere in stark contrast
    const mirror_mat = try b.addMat(.{ .metal = .{ .albedo = .{ .x = 0.9, .y = 0.9, .z = 0.9 }, .fuzz = 0.0 } });
    try b.addSphere(.{ .x = 2, .y = 4, .z = -10 }, 1.2, mirror_mat);

    // Atmospheric sky gradient (approximated by solid bg for ray missing horizon)
    const sky_color = Vec3.scale(base_color, 0.4);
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

    const grid_n: i32 = if (mood.kind == .chaos) 18 else 12;
    const spacing: f32 = rng.range(1.3, 2.2);
    const base = mood_ns.randomColor(mood, rng);

    const floor = try b.addMat(.{ .metal = .{ .albedo = Vec3.lerp(base, Vec3.splat(0.04), 0.7), .fuzz = 0.2 } });
    try b.addPlane(.{ .x = 0, .y = 1, .z = 0 }, -4.0, floor);

    var gz: i32 = -grid_n;
    while (gz <= grid_n) : (gz += 1) {
        var gx: i32 = -grid_n;
        while (gx <= grid_n) : (gx += 1) {
            if (rng.float() > 0.72) continue;

            const fx: f32 = @floatFromInt(gx);
            const fz: f32 = @floatFromInt(gz);
            const jitter = Vec3{ .x = rng.range(-0.55, 0.55), .y = rng.range(-0.35, 2.2), .z = rng.range(-0.55, 0.55) };
            const pos = Vec3{ .x = fx * spacing + jitter.x, .y = jitter.y, .z = -15.0 + fz * spacing + jitter.z };
            const radius = rng.range(0.12, 0.95);

            const roll = rng.float();
            const mat_idx = if (roll < mood.emit_chance) blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .emissive = .{ .color = c, .strength = rng.range(2.0, 18.0) } });
            } else if (roll < mood.emit_chance + mood.glass_chance + 0.12) blk: {
                break :blk try b.addMat(.{ .dielectric = .{ .ior = rng.range(1.2, 2.25) } });
            } else if (roll < 0.62) blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .lambertian = .{ .tex = .{ .noise = .{ .base = c, .scale = rng.range(0.8, 8.0) } } } });
            } else blk: {
                const c = mood_ns.randomColor(mood, rng);
                break :blk try b.addMat(.{ .metal = .{ .albedo = c, .fuzz = rng.range(0.0, 0.35) } });
            };

            try b.addSphere(pos, radius, mat_idx);
        }
    }

    const sky = Vec3.lerp(base, Vec3{ .x = 0.01, .y = 0.01, .z = 0.03 }, 0.75);
    return b.toScene(sky, ally);
}

// ─── Generator dispatcher ────────────────────────────────────────────────────

pub const GeneratorKind = enum { eclipse, glass, dunes, mega, swarm };

pub fn generate(ally: Allocator, rng: *Rng, mood: *const Mood, kind: GeneratorKind) !Scene {
    return switch (kind) {
        .eclipse => eclipseMonolith(ally, rng, mood),
        .glass => glassSculptures(ally, rng, mood),
        .dunes => abstractDunes(ally, rng, mood),
        .mega => megaFractal(ally, rng, mood),
        .swarm => chaosSwarm(ally, rng, mood),
    };
}

pub fn randomKind(mood: *const Mood, rng: *Rng) GeneratorKind {
    const r = rng.float();
    return switch (mood.kind) {
        .chaos => if (r < 0.55) .swarm else if (r < 0.9) .mega else .glass,
        .calm => if (r < 0.45) .glass else if (r < 0.7) .dunes else if (r < 0.9) .eclipse else .mega,
        .geometric => if (r < 0.4) .swarm else if (r < 0.7) .eclipse else .mega,
        .random => if (r < 0.25) .swarm else if (r < 0.5) .glass else if (r < 0.75) .dunes else .mega,
    };
}
