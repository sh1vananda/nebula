/// Post-processing effects applied to the HDR framebuffer before PNG encode.
const std = @import("std");
const m   = @import("math.zig");
const rt  = @import("raytracer.zig");
const Vec3 = m.Vec3;
const Rng  = m.Rng;
const Framebuffer = rt.Framebuffer;

// ─── Tone mapping ─────────────────────────────────────────────────────────────

fn acesToneMap(v: Vec3) Vec3 {
    const a: f32 = 2.51;
    const b: f32 = 0.03;
    const c: f32 = 2.43;
    const d: f32 = 0.59;
    const e: f32 = 0.14;
    const n = Vec3{ .x=v.x*(a*v.x+b), .y=v.y*(a*v.y+b), .z=v.z*(a*v.z+b) };
    const dn= Vec3{ .x=v.x*(c*v.x+d)+e, .y=v.y*(c*v.y+d)+e, .z=v.z*(c*v.z+d)+e };
    return Vec3.clamp01(.{ .x=n.x/dn.x, .y=n.y/dn.y, .z=n.z/dn.z });
}

fn gammaCorrect(v: Vec3) Vec3 {
    return .{
        .x = @sqrt(v.x),
        .y = @sqrt(v.y),
        .z = @sqrt(v.z),
    };
}

pub fn toneMap(fb: *Framebuffer) void {
    for (fb.pixels) |*p| {
        p.* = gammaCorrect(acesToneMap(p.*));
    }
}

// ─── Bloom ───────────────────────────────────────────────────────────────────

pub fn bloom(fb: *Framebuffer, ally: std.mem.Allocator, threshold: f32, radius: u32, strength: f32) !void {
    const w = fb.width; const h = fb.height;
    const bright = try ally.alloc(Vec3, w * h);
    defer ally.free(bright);

    // Extract bright pixels
    for (fb.pixels, bright) |p, *b| {
        b.* = if (Vec3.luminance(p) > threshold) p else Vec3.zero;
    }

    // Simple box blur passes
    const blurred = try ally.alloc(Vec3, w * h);
    defer ally.free(blurred);
    @memset(blurred, Vec3.zero);

    const r: i32 = @intCast(radius);
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            var acc = Vec3.zero;
            var cnt: f32 = 0;
            var dy: i32 = -r;
            while (dy <= r) : (dy += 1) {
                var dx: i32 = -r;
                while (dx <= r) : (dx += 1) {
                    const nx = @as(i32, @intCast(x)) + dx;
                    const ny = @as(i32, @intCast(y)) + dy;
                    if (nx >= 0 and ny >= 0 and nx < w and ny < h) {
                        acc = Vec3.add(acc, bright[@intCast(ny*@as(i32,@intCast(w)) + nx)]);
                        cnt += 1;
                    }
                }
            }
            blurred[y*w+x] = Vec3.scale(acc, 1.0/cnt);
        }
    }

    for (fb.pixels, blurred) |*p, bl| {
        p.* = Vec3.add(p.*, Vec3.scale(bl, strength));
    }
}

// ─── Kaleidoscope ────────────────────────────────────────────────────────────

pub fn kaleidoscope(fb: *Framebuffer, ally: std.mem.Allocator, segments: u32) !void {
    const w = fb.width; const h = fb.height;
    const cx: f32 = @as(f32,@floatFromInt(w)) * 0.5;
    const cy: f32 = @as(f32,@floatFromInt(h)) * 0.5;
    const out = try ally.alloc(Vec3, w * h);
    defer ally.free(out);

    const angle_step = std.math.pi / @as(f32,@floatFromInt(segments));
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        var x: u32 = 0;
        while (x < w) : (x += 1) {
            const dx = @as(f32,@floatFromInt(x)) - cx;
            const dy = @as(f32,@floatFromInt(y)) - cy;
            var ang = std.math.atan2(dy, dx);
            const r  = @sqrt(dx*dx + dy*dy);
            // fold angle into [0, angle_step)
            ang = @mod(@abs(ang), 2.0*angle_step);
            if (ang > angle_step) ang = 2.0*angle_step - ang;
            const sx: i32 = @intFromFloat(cx + r * @cos(ang));
            const sy: i32 = @intFromFloat(cy + r * @sin(ang));
            if (sx >= 0 and sy >= 0 and sx < w and sy < h) {
                out[y*w+x] = fb.pixels[@intCast(sy*@as(i32,@intCast(w))+sx)];
            } else {
                out[y*w+x] = Vec3.zero;
            }
        }
    }
    @memcpy(fb.pixels, out);
}

// ─── Pixel sort ──────────────────────────────────────────────────────────────

pub fn pixelSort(fb: *Framebuffer, threshold: f32) void {
    const w = fb.width; const h = fb.height;
    var y: u32 = 0;
    while (y < h) : (y += 1) {
        const row = fb.pixels[y*w .. y*w+w];
        // Find spans of bright pixels and sort them
        var start: ?u32 = null;
        var x: u32 = 0;
        while (x <= w) : (x += 1) {
            const bright = x < w and Vec3.luminance(row[x]) > threshold;
            if (bright and start == null) {
                start = x;
            } else if (!bright and start != null) {
                // sort span by luminance
                const span = row[start.? .. x];
                std.sort.pdq(Vec3, span, {}, struct {
                    fn lt(_: void, a: Vec3, b: Vec3) bool { return Vec3.luminance(a) < Vec3.luminance(b); }
                }.lt);
                start = null;
            }
        }
    }
}

// ─── Blue-noise dither ───────────────────────────────────────────────────────

pub fn dither(fb: *Framebuffer, strength: f32, rng: *Rng) void {
    for (fb.pixels) |*p| {
        const n = (rng.float() - 0.5) * strength;
        p.* = Vec3.clamp01(.{ .x=p.x+n, .y=p.y+n, .z=p.z+n });
    }
}

// ─── Color grade ─────────────────────────────────────────────────────────────

pub fn colorGrade(fb: *Framebuffer, lift: Vec3, gamma: Vec3, gain: Vec3) void {
    for (fb.pixels) |*p| {
        var c = Vec3.add(Vec3.mul(p.*, gain), lift);
        // gamma: raise each channel to 1/gamma
        c.x = std.math.pow(f32, @max(0, c.x), 1.0/gamma.x);
        c.y = std.math.pow(f32, @max(0, c.y), 1.0/gamma.y);
        c.z = std.math.pow(f32, @max(0, c.z), 1.0/gamma.z);
        p.* = Vec3.clamp01(c);
    }
}

// ─── Pipeline ────────────────────────────────────────────────────────────────

pub const PostProcessOpts = struct {
    bloom:       bool = false,
    bloom_r:     u32  = 8,
    bloom_str:   f32  = 0.3,
    bloom_thr:   f32  = 0.7,
    kaleid:      bool = false,
    kaleid_segs: u32  = 6,
    pixel_sort:  bool = false,
    sort_thr:    f32  = 0.5,
    dither:      bool = false,
    dither_str:  f32  = 0.015,
    color_grade: bool = false,
};

pub fn applyAll(fb: *Framebuffer, opts: PostProcessOpts, rng: *Rng, ally: std.mem.Allocator) !void {
    toneMap(fb);
    if (opts.bloom)      try bloom(fb, ally, opts.bloom_thr, opts.bloom_r, opts.bloom_str);
    if (opts.kaleid)     try kaleidoscope(fb, ally, opts.kaleid_segs);
    if (opts.pixel_sort) pixelSort(fb, opts.sort_thr);
    if (opts.dither)     dither(fb, opts.dither_str, rng);
    if (opts.color_grade) colorGrade(fb,
        .{.x=0.0,.y=0.0,.z=0.02},          // lift (slight blue)
        .{.x=1.0,.y=0.95,.z=1.05},          // gamma
        .{.x=1.0,.y=1.0,.z=0.95});          // gain
}
