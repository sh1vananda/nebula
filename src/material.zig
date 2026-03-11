const std = @import("std");
const m = @import("math.zig");
const Vec3 = m.Vec3;
const Ray = m.Ray;
const Rng = m.Rng;

// ─── Texture ─────────────────────────────────────────────────────────────────

pub const Texture = union(enum) {
    solid: Vec3,
    checker: struct { even: Vec3, odd: Vec3, scale: f32 },
    marble: struct { base: Vec3, scale: f32 },
    noise: struct { base: Vec3, scale: f32 },

    pub fn sample(self: Texture, u: f32, v: f32, p: Vec3) Vec3 {
        _ = u;
        _ = v; // currently procedural textures just map from 3D coords
        return switch (self) {
            .solid => |c| c,
            .checker => |ck| {
                const s = ck.scale;
                const sines = @sin(s * p.x) * @sin(s * p.y) * @sin(s * p.z);
                return if (sines < 0) ck.odd else ck.even;
            },
            .marble => |mb| {
                const noise = m.turbulence(p.x * mb.scale, p.y * mb.scale, p.z * mb.scale, 7);
                const t = 0.5 * (1.0 + @sin(mb.scale * p.z + 10.0 * noise));
                return Vec3.lerp(Vec3.splat(0.05), mb.base, t);
            },
            .noise => |nb| {
                const n = 0.5 * (1.0 + m.perlin(p.x * nb.scale, p.y * nb.scale, p.z * nb.scale));
                return Vec3.scale(nb.base, n);
            },
        };
    }
};

// ─── Scatter result ───────────────────────────────────────────────────────────

pub const Scatter = struct {
    ray: Ray,
    attenuation: Vec3,
};

// ─── Material ─────────────────────────────────────────────────────────────────

pub const Material = union(enum) {
    lambertian: struct { tex: Texture },
    metal: struct { albedo: Vec3, fuzz: f32 },
    dielectric: struct { ior: f32 },
    emissive: struct { color: Vec3, strength: f32 },
    toon: struct { color: Vec3, bands: f32 },
    normal_viz: struct {},

    /// Returns scattered ray + attenuation, or null if absorbed.
    pub fn scatter(self: Material, r_in: Ray, hit_p: Vec3, hit_n: Vec3, front: bool, u: f32, v: f32, rng: *Rng) ?Scatter {
        return switch (self) {
            .lambertian => |l| {
                var dir = Vec3.add(hit_n, rng.unitSphere());
                if (Vec3.nearZero(dir)) dir = hit_n;
                return Scatter{
                    .ray = .{ .origin = hit_p, .dir = Vec3.normalize(dir) },
                    .attenuation = l.tex.sample(u, v, hit_p),
                };
            },
            .metal => |mt| {
                const reflected = Vec3.reflect(Vec3.normalize(r_in.dir), hit_n);
                const dir = Vec3.add(reflected, Vec3.scale(rng.unitSphere(), mt.fuzz));
                if (Vec3.dot(dir, hit_n) <= 0) return null;
                return Scatter{
                    .ray = .{ .origin = hit_p, .dir = Vec3.normalize(dir) },
                    .attenuation = mt.albedo,
                };
            },
            .dielectric => |d| {
                const ri = if (front) 1.0 / d.ior else d.ior;
                const unit = Vec3.normalize(r_in.dir);
                const cos_theta = @min(Vec3.dot(Vec3.neg(unit), hit_n), 1.0);
                const sin_theta = @sqrt(1.0 - cos_theta * cos_theta);
                const cannot_refract = ri * sin_theta > 1.0;
                const dir = if (cannot_refract or schlick(cos_theta, ri) > rng.float())
                    Vec3.reflect(unit, hit_n)
                else
                    Vec3.refract(unit, hit_n, ri);
                return Scatter{
                    .ray = .{ .origin = hit_p, .dir = Vec3.normalize(dir) },
                    .attenuation = Vec3.one,
                };
            },
            .emissive => null, // handled separately as emission
            .toon => |t| {
                // Quantize the normal dot product into bands
                const diff = @max(0.0, Vec3.dot(hit_n, Vec3.normalize(Vec3{ .x = 1, .y = 2, .z = 3 })));
                const banded = @floor(diff * t.bands) / t.bands;
                _ = banded;
                var dir = Vec3.add(hit_n, rng.unitSphere());
                if (Vec3.nearZero(dir)) dir = hit_n;
                return Scatter{
                    .ray = .{ .origin = hit_p, .dir = Vec3.normalize(dir) },
                    .attenuation = t.color,
                };
            },
            .normal_viz => {
                var dir = Vec3.add(hit_n, rng.unitSphere());
                if (Vec3.nearZero(dir)) dir = hit_n;
                const col = Vec3.scale(Vec3.add(hit_n, Vec3.one), 0.5);
                return Scatter{
                    .ray = .{ .origin = hit_p, .dir = Vec3.normalize(dir) },
                    .attenuation = col,
                };
            },
        };
    }

    pub fn emitted(self: Material) Vec3 {
        return switch (self) {
            .emissive => |e| Vec3.scale(e.color, e.strength),
            .toon => |t| {
                // Cel shading: toon materials have a rim glow
                return Vec3.scale(t.color, 0.02);
            },
            else => Vec3.zero,
        };
    }

    pub fn isMirror(self: Material) bool {
        return switch (self) {
            .metal => true,
            .dielectric => true,
            else => false,
        };
    }
};

fn schlick(cosine: f32, ref_idx: f32) f32 {
    var r0 = (1.0 - ref_idx) / (1.0 + ref_idx);
    r0 = r0 * r0;
    return r0 + (1.0 - r0) * std.math.pow(f32, 1.0 - cosine, 5.0);
}
