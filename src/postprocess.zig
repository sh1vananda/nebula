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
    // Sample a grid so a few bright lights don't set the exposure of the whole frame.
    var luminances: [32 * 32]f32 = undefined;
    const columns: usize = @min(fb.width, 32);
    const rows: usize = @min(fb.height, 32);
    const samples = luminances[0 .. columns * rows];
    for (0..rows) |row| {
        const y = (2 * row + 1) * fb.height / (2 * rows);
        for (0..columns) |column| {
            const x = (2 * column + 1) * fb.width / (2 * columns);
            samples[row * columns + column] = Vec3.luminance(fb.pixels[y * fb.width + x]);
        }
    }
    std.mem.sort(f32, samples, {}, std.sort.asc(f32));
    const bright_tones = samples[(samples.len - 1) * 85 / 100];
    const exposure = 0.6 / @max(0.6, bright_tones);
    for (fb.pixels) |*p| {
        p.* = gammaCorrect(acesToneMap(Vec3.scale(p.*, exposure)));
    }
}

// ─── Bloom ───────────────────────────────────────────────────────────────────

pub fn bloom(fb: *Framebuffer, ally: std.mem.Allocator, threshold: f32, radius: u32, strength: f32) !void {
    const w = fb.width; const h = fb.height;
    const bright = try ally.alloc(Vec3, w * h);
    defer ally.free(bright);

    // Blur only the light above the threshold in linear HDR space.
    for (fb.pixels, bright) |p, *b| {
        const luminance = Vec3.luminance(p);
        b.* = if (luminance > threshold) Vec3.scale(p, (luminance - threshold) / luminance) else Vec3.zero;
    }

    const horizontal = try ally.alloc(Vec3, w * h);
    defer ally.free(horizontal);
    boxBlur(bright, horizontal, h, w, w, 1, radius);
    boxBlur(horizontal, bright, w, h, 1, w, radius);
    for (fb.pixels, bright) |*p, bl| {
        p.* = Vec3.add(p.*, Vec3.scale(bl, strength));
    }
}

fn boxBlur(src: []const Vec3, dst: []Vec3, lines: usize, len: usize, line_stride: usize, pixel_stride: usize, radius: usize) void {
    const reach = @min(radius, len - 1);
    for (0..lines) |line| {
        const base = line * line_stride;
        var start: usize = 0;
        var end = reach + 1;
        var sum = Vec3.zero;
        for (0..end) |i| sum = Vec3.add(sum, src[base + i * pixel_stride]);

        for (0..len) |i| {
            dst[base + i * pixel_stride] = Vec3.scale(sum, 1.0 / @as(f32, @floatFromInt(end - start)));
            if (i >= reach) {
                sum = Vec3.sub(sum, src[base + start * pixel_stride]);
                start += 1;
            }
            if (end < len) {
                sum = Vec3.add(sum, src[base + end * pixel_stride]);
                end += 1;
            }
        }
    }
}

// ─── Kaleidoscope ────────────────────────────────────────────────────────────

pub fn kaleidoscope(fb: *Framebuffer, ally: std.mem.Allocator, segments: u32) !void {
    const w = fb.width; const h = fb.height;
    const cx: f32 = @as(f32, @floatFromInt(w - 1)) * 0.5;
    const cy: f32 = @as(f32, @floatFromInt(h - 1)) * 0.5;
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
            const sx = mirrorCoordinate(cx + r * @cos(ang), 2.0 * cx);
            const sy = mirrorCoordinate(cy + r * @sin(ang), 2.0 * cy);
            const left: usize = @intFromFloat(sx);
            const top: usize = @intFromFloat(sy);
            const right = @min(left + 1, w - 1);
            const bottom = @min(top + 1, h - 1);
            const tx = sx - @floor(sx);
            const ty = sy - @floor(sy);
            const upper = Vec3.lerp(fb.pixels[top * w + left], fb.pixels[top * w + right], tx);
            const lower = Vec3.lerp(fb.pixels[bottom * w + left], fb.pixels[bottom * w + right], tx);
            out[y * w + x] = Vec3.lerp(upper, lower, ty);
        }
    }
    @memcpy(fb.pixels, out);
}

fn mirrorCoordinate(position: f32, edge: f32) f32 {
    if (position >= 0 and position <= edge) return position;
    if (edge == 0) return 0;
    const period = 2.0 * edge;
    const offset = @mod(position, period);
    return @min(offset, period - offset);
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
    grade_lift:  Vec3 = .{ .x = 0.0, .y = 0.0, .z = 0.02 },
    grade_gamma: Vec3 = .{ .x = 1.0, .y = 0.95, .z = 1.05 },
    grade_gain:  Vec3 = .{ .x = 1.0, .y = 1.0, .z = 0.95 },
};

pub fn applyAll(fb: *Framebuffer, opts: PostProcessOpts, rng: *Rng, ally: std.mem.Allocator) !void {
    if (opts.bloom)      try bloom(fb, ally, opts.bloom_thr, opts.bloom_r, opts.bloom_str);
    toneMap(fb);
    if (opts.kaleid)     try kaleidoscope(fb, ally, opts.kaleid_segs);
    if (opts.pixel_sort) pixelSort(fb, opts.sort_thr);
    if (opts.dither)     dither(fb, opts.dither_str, rng);
    if (opts.color_grade) colorGrade(fb, opts.grade_lift, opts.grade_gamma, opts.grade_gain);
}

test "bloom normalizes the blur at frame edges" {
    var fb = try Framebuffer.init(std.testing.allocator, 3, 2);
    defer fb.deinit();
    fb.set(0, 0, Vec3.splat(3.0));

    try bloom(&fb, std.testing.allocator, 1.0, 1, 1.0);

    try std.testing.expectApproxEqAbs(@as(f32, 3.5), fb.pixels[0].x, 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0 / 3.0), fb.pixels[1].x, 0.0001);
    try std.testing.expectEqual(@as(f32, 0.0), fb.pixels[2].x);
}

test "kaleidoscope fills the corners of a wide frame" {
    var fb = try Framebuffer.init(std.testing.allocator, 32, 8);
    defer fb.deinit();
    @memset(fb.pixels, Vec3.splat(0.5));

    try kaleidoscope(&fb, std.testing.allocator, 11);

    for (fb.pixels) |pixel| try std.testing.expectEqual(Vec3.splat(0.5), pixel);
}

test "exposure only dims broadly bright frames" {
    var fb = try Framebuffer.init(std.testing.allocator, 8, 8);
    defer fb.deinit();
    @memset(fb.pixels, Vec3.splat(0.08));
    fb.set(0, 0, Vec3.splat(10.0));
    const dark = gammaCorrect(acesToneMap(Vec3.splat(0.08)));
    toneMap(&fb);
    try std.testing.expectEqual(dark, fb.pixels[1]);

    @memset(fb.pixels, Vec3.splat(10.0));
    const corrected = gammaCorrect(acesToneMap(Vec3.splat(0.6)));
    toneMap(&fb);
    try std.testing.expectApproxEqAbs(corrected.x, fb.pixels[0].x, 0.0001);
}
