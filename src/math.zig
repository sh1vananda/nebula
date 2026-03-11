const std = @import("std");

// ─── Vec3 ────────────────────────────────────────────────────────────────────

pub const Vec3 = struct {
    x: f32,
    y: f32,
    z: f32,

    pub const zero = Vec3{ .x = 0, .y = 0, .z = 0 };
    pub const one = Vec3{ .x = 1, .y = 1, .z = 1 };
    pub const up = Vec3{ .x = 0, .y = 1, .z = 0 };

    pub fn splat(v: f32) Vec3 {
        return .{ .x = v, .y = v, .z = v };
    }
    pub fn add(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x + b.x, .y = a.y + b.y, .z = a.z + b.z };
    }
    pub fn sub(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z };
    }
    pub fn mul(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.x * b.x, .y = a.y * b.y, .z = a.z * b.z };
    }
    pub fn scale(v: Vec3, t: f32) Vec3 {
        return .{ .x = v.x * t, .y = v.y * t, .z = v.z * t };
    }
    pub fn neg(v: Vec3) Vec3 {
        return .{ .x = -v.x, .y = -v.y, .z = -v.z };
    }
    pub fn dot(a: Vec3, b: Vec3) f32 {
        return a.x * b.x + a.y * b.y + a.z * b.z;
    }
    pub fn cross(a: Vec3, b: Vec3) Vec3 {
        return .{ .x = a.y * b.z - a.z * b.y, .y = a.z * b.x - a.x * b.z, .z = a.x * b.y - a.y * b.x };
    }
    pub fn lenSq(v: Vec3) f32 {
        return dot(v, v);
    }
    pub fn len(v: Vec3) f32 {
        return @sqrt(lenSq(v));
    }
    pub fn normalize(v: Vec3) Vec3 {
        return scale(v, 1.0 / len(v));
    }
    pub fn nearZero(v: Vec3) bool {
        const e: f32 = 1e-7;
        return @abs(v.x) < e and @abs(v.y) < e and @abs(v.z) < e;
    }
    pub fn reflect(v: Vec3, n: Vec3) Vec3 {
        return sub(v, scale(n, 2.0 * dot(v, n)));
    }
    pub fn refract(uv: Vec3, n: Vec3, etai_over_etat: f32) Vec3 {
        const cos_theta = @min(dot(neg(uv), n), 1.0);
        const perp = scale(add(uv, scale(n, cos_theta)), etai_over_etat);
        const para = scale(n, -@sqrt(@abs(1.0 - lenSq(perp))));
        return add(perp, para);
    }
    pub fn lerp(a: Vec3, b: Vec3, t: f32) Vec3 {
        return add(scale(a, 1.0 - t), scale(b, t));
    }
    pub fn clamp01(v: Vec3) Vec3 {
        return .{
            .x = std.math.clamp(v.x, 0.0, 1.0),
            .y = std.math.clamp(v.y, 0.0, 1.0),
            .z = std.math.clamp(v.z, 0.0, 1.0),
        };
    }
    pub fn maxComp(v: Vec3) f32 {
        return @max(v.x, @max(v.y, v.z));
    }
    pub fn luminance(v: Vec3) f32 {
        return 0.2126 * v.x + 0.7152 * v.y + 0.0722 * v.z;
    }
};

// ─── Ray ──────────────────────────────────────────────────────────────────────

pub const Ray = struct {
    origin: Vec3,
    dir: Vec3,
    pub fn at(r: Ray, t: f32) Vec3 {
        return Vec3.add(r.origin, Vec3.scale(r.dir, t));
    }
};

// ─── PRNG – Xoshiro256** ─────────────────────────────────────────────────────

pub const Rng = struct {
    s: [4]u64,

    pub fn init(seed: u64) Rng {
        // splitmix64 to seed all 4 words
        var sm = seed;
        var st: [4]u64 = undefined;
        for (&st) |*w| {
            sm +%= 0x9e3779b97f4a7c15;
            var z = sm;
            z = (z ^ (z >> 30)) *% 0xbf58476d1ce4e5b9;
            z = (z ^ (z >> 27)) *% 0x94d049bb133111eb;
            w.* = z ^ (z >> 31);
        }
        return .{ .s = st };
    }

    fn rotl(x: u64, comptime k: u7) u64 {
        return (x << @truncate(k)) | (x >> @truncate(64 - k));
    }

    pub fn next(self: *Rng) u64 {
        const r = rotl(self.s[1] *% 5, 7) *% 9;
        const t = self.s[1] << 17;
        self.s[2] ^= self.s[0];
        self.s[3] ^= self.s[1];
        self.s[1] ^= self.s[2];
        self.s[0] ^= self.s[3];
        self.s[2] ^= t;
        self.s[3] = rotl(self.s[3], 45);
        return r;
    }

    pub fn float(self: *Rng) f32 {
        // uniform [0, 1)
        return @as(f32, @floatFromInt(self.next() >> 40)) / @as(f32, 1 << 24);
    }
    pub fn range(self: *Rng, lo: f32, hi: f32) f32 {
        return lo + (hi - lo) * self.float();
    }

    pub fn unitSphere(self: *Rng) Vec3 {
        while (true) {
            const v = Vec3{ .x = self.range(-1, 1), .y = self.range(-1, 1), .z = self.range(-1, 1) };
            if (Vec3.lenSq(v) < 1.0) return Vec3.normalize(v);
        }
    }
    pub fn inDisk(self: *Rng) Vec3 {
        while (true) {
            const v = Vec3{ .x = self.range(-1, 1), .y = self.range(-1, 1), .z = 0 };
            if (Vec3.lenSq(v) < 1.0) return v;
        }
    }
    pub fn cosHemi(self: *Rng, n: Vec3) Vec3 {
        return Vec3.normalize(Vec3.add(n, self.unitSphere()));
    }
    pub fn u32val(self: *Rng) u32 {
        return @truncate(self.next());
    }
    pub fn usize_range(self: *Rng, lo: usize, hi: usize) usize {
        return lo + @as(usize, @intCast(self.u32val() % @as(u32, @intCast(hi - lo))));
    }
};

// ─── Perlin noise (Ken Perlin's classic permutation table) ───────────────────

const PERM: [512]u8 = perm: {
    const base = [256]u8{
        151, 160, 137, 91,  90,  15,  131, 13,  201, 95,  96,  53,  194, 233, 7,   225,
        140, 36,  103, 30,  69,  142, 8,   99,  37,  240, 21,  10,  23,  190, 6,   148,
        247, 120, 234, 75,  0,   26,  197, 62,  94,  252, 219, 203, 117, 35,  11,  32,
        57,  177, 33,  88,  237, 149, 56,  87,  174, 20,  125, 136, 171, 168, 68,  175,
        74,  165, 71,  134, 139, 48,  27,  166, 77,  146, 158, 231, 83,  111, 229, 122,
        60,  211, 133, 230, 220, 105, 92,  41,  55,  46,  245, 40,  244, 102, 143, 54,
        65,  25,  63,  161, 1,   216, 80,  73,  209, 76,  132, 187, 208, 89,  18,  169,
        200, 196, 135, 130, 116, 188, 159, 86,  164, 100, 109, 198, 173, 186, 3,   64,
        52,  217, 226, 250, 124, 123, 5,   202, 38,  147, 118, 126, 255, 82,  85,  212,
        207, 206, 59,  227, 47,  16,  58,  17,  182, 189, 28,  42,  223, 183, 170, 213,
        119, 248, 152, 2,   44,  154, 163, 70,  221, 153, 101, 155, 167, 43,  172, 9,
        129, 22,  39,  253, 19,  98,  108, 110, 79,  113, 224, 232, 178, 185, 112, 104,
        218, 246, 97,  228, 251, 34,  242, 193, 238, 210, 144, 12,  191, 179, 162, 241,
        81,  51,  145, 235, 249, 14,  239, 107, 49,  192, 214, 31,  181, 199, 106, 157,
        184, 84,  204, 176, 115, 121, 50,  45,  127, 4,   150, 254, 138, 236, 205, 93,
        222, 114, 67,  29,  24,  72,  243, 141, 128, 195, 78,  66,  215, 61,  156, 180,
    };
    var out: [512]u8 = undefined;
    var i: usize = 0;
    while (i < 512) : (i += 1) out[i] = base[i & 255];
    break :perm out;
};

fn fade(t: f32) f32 {
    return t * t * t * (t * (t * 6 - 15) + 10);
}
fn lerpF(t: f32, a: f32, b: f32) f32 {
    return a + t * (b - a);
}
fn grad(h: u8, x: f32, y: f32, z: f32) f32 {
    const hh = h & 15;
    const u: f32 = if (hh < 8) x else y;
    const v: f32 = if (hh < 4) y else if (hh == 12 or hh == 14) x else z;
    return (if ((hh & 1) == 0) u else -u) + (if ((hh & 2) == 0) v else -v);
}

pub fn perlin(x: f32, y: f32, z: f32) f32 {
    const xi: usize = @intCast(@as(i32, @intFromFloat(@floor(x))) & 255);
    const yi: usize = @intCast(@as(i32, @intFromFloat(@floor(y))) & 255);
    const zi: usize = @intCast(@as(i32, @intFromFloat(@floor(z))) & 255);
    const xf = x - @floor(x);
    const yf = y - @floor(y);
    const zf = z - @floor(z);
    const u = fade(xf);
    const v = fade(yf);
    const w = fade(zf);
    const A = PERM[xi] + yi;
    const AA = PERM[A] + zi;
    const AB = PERM[A + 1] + zi;
    const B = PERM[xi + 1] + yi;
    const BA = PERM[B] + zi;
    const BB = PERM[B + 1] + zi;
    return lerpF(w, lerpF(v, lerpF(u, grad(PERM[AA], xf, yf, zf), grad(PERM[BA], xf - 1, yf, zf)), lerpF(u, grad(PERM[AB], xf, yf - 1, zf), grad(PERM[BB], xf - 1, yf - 1, zf))), lerpF(v, lerpF(u, grad(PERM[AA + 1], xf, yf, zf - 1), grad(PERM[BA + 1], xf - 1, yf, zf - 1)), lerpF(u, grad(PERM[AB + 1], xf, yf - 1, zf - 1), grad(PERM[BB + 1], xf - 1, yf - 1, zf - 1))));
}

pub fn turbulence(x: f32, y: f32, z: f32, depth: u32) f32 {
    var acc: f32 = 0;
    var px = x;
    var py = y;
    var pz = z;
    var w: f32 = 1.0;
    var i: u32 = 0;
    while (i < depth) : (i += 1) {
        acc += w * perlin(px, py, pz);
        w *= 0.5;
        px *= 2;
        py *= 2;
        pz *= 2;
    }
    return @abs(acc);
}
