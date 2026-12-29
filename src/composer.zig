const std = @import("std");
const cli = @import("cli.zig");
const rt = @import("raytracer.zig");
const gpu = @import("gpu.zig");
const pp = @import("postprocess.zig");
const png = @import("png.zig");
const mood_sys = @import("mood.zig");
const seed_sys = @import("seed.zig");
const m = @import("math.zig");
const proc = @import("procedural.zig");
const cam_sys = @import("camera.zig");
const events = @import("events.zig");
const wallpaper = @import("wallpaper.zig");

pub const RenderResult = struct {
    output_path: []const u8,
    seed: u64,
    mood_name: []const u8,
    used_gpu: bool,
};

pub fn run(args: cli.Args, io: std.Io, ally: std.mem.Allocator) !RenderResult {
    const seed: u64 = args.seed orelse if (args.daily) seed_sys.dateSeed() else fresh: {
        var value: u64 = undefined;
        io.random(std.mem.asBytes(&value));
        break :fresh value;
    };
    std.debug.print("  Seed: {d}\n", .{seed});
    var rng = m.Rng.init(seed);

    var fb = try rt.Framebuffer.init(ally, args.width, args.height);
    defer fb.deinit();

    const event = try events.select(args.mood, args.classic, &rng);
    const result = if (event) |kind| RenderInfo{
        .used_gpu = try events.render(&fb, io, kind, args.samples orelse kind.defaultSamples(), seed, args.cpu_only),
        .mood_name = @tagName(kind),
    } else try renderClassic(&fb, args, seed, io, ally);

    const out_path = if (args.output) |o|
        try ally.dupe(u8, o)
    else if (event == .deep or event == .devil)
        try std.fmt.allocPrint(ally, "nebula_{s}_{d}.png", .{ result.mood_name, seed })
    else
        try std.fmt.allocPrint(ally, "nebula_{d}.png", .{seed});
    errdefer ally.free(out_path);
    std.debug.print("  Saving to {s}...\n", .{out_path});
    try png.writePng(out_path, &fb);
    if (!args.no_set) {
        setWallpaper(io, out_path, ally) catch |err| {
            std.debug.print("  Could not set desktop wallpaper: {s}\n", .{@errorName(err)});
        };
    }

    return RenderResult{
        .output_path = out_path,
        .seed = seed,
        .mood_name = result.mood_name,
        .used_gpu = result.used_gpu,
    };
}

const RenderInfo = struct { used_gpu: bool, mood_name: []const u8 };

fn renderClassic(fb: *rt.Framebuffer, args: cli.Args, seed: u64, io: std.Io, ally: std.mem.Allocator) !RenderInfo {
    var rng = m.Rng.init(seed);
    const mood_kind = std.meta.stringToEnum(mood_sys.MoodKind, args.mood) orelse .random;
    const mood = mood_sys.Mood.fromKind(mood_kind, &rng);

    // ── Generate Scene ───────────────────────────────────────────────────────
    const selected_kind = proc.randomKind(&mood, &rng);
    const gen_kind = if (args.cpu_only and selected_kind == .mega) .formula else selected_kind;
    var scene = try proc.generate(ally, &rng, &mood, gen_kind);
    defer scene.deinit(ally);

    const aspect = @as(f32, @floatFromInt(fb.width)) / @as(f32, @floatFromInt(fb.height));
    var camera_rng = rng;
    var cam = cam_sys.randomCamera(scene.centroid(), scene.boundingRadius(), &camera_rng, aspect, mood.kind);

    // ── Render ───────────────────────────────────────────────────────────────
    const render_samples = args.samples orelse 256;
    std.debug.print("\n  Rendering...\n", .{});

    const used_gpu = !args.cpu_only and gpu.renderGpu(fb, &scene, &cam, render_samples, seed, ally);
    if (!used_gpu) {
        if (gen_kind == .mega) {
            const cpu_scene = try proc.generate(ally, &rng, &mood, .formula);
            scene.deinit(ally);
            scene = cpu_scene;
            cam = cam_sys.randomCamera(scene.centroid(), scene.boundingRadius(), &rng, aspect, mood.kind);
        }
        std.debug.print("  Rendering on CPU.\n", .{});
        try rt.render(fb, &scene, &cam, render_samples, seed, io, ally);
    } else {
        std.debug.print("  GPU render complete.\n", .{});
    }

    // ── Post-process ─────────────────────────────────────────────────────────
    var pp_rng = m.Rng.init(seed ^ 0x5678);
    const pp_opts = pp.PostProcessOpts{
        .bloom = mood.pp_bloom,
        .bloom_r = if (mood.kind == .strange) 18 else 8,
        .bloom_str = if (mood.kind == .strange) 0.28 else 0.3,
        .bloom_thr = if (mood.kind == .strange) 0.5 else 0.7,
        .kaleid = mood.pp_kaleid,
        .kaleid_segs = if (mood.kind == .strange) 11 else 6,
        .pixel_sort = mood.pp_pixel_sort,
        .sort_thr = if (mood.kind == .strange) 0.42 else 0.5,
        .dither = mood.pp_dither,
        .dither_str = if (mood.kind == .strange) 0.03 else 0.015,
        .color_grade = mood.pp_color_grade,
        .grade_lift = if (mood.kind == .strange) .{ .x = 0.0, .y = 0.03, .z = 0.08 } else .{ .x = 0.0, .y = 0.0, .z = 0.02 },
        .grade_gamma = if (mood.kind == .strange) .{ .x = 0.82, .y = 1.08, .z = 0.9 } else .{ .x = 1.0, .y = 0.95, .z = 1.05 },
        .grade_gain = if (mood.kind == .strange) .{ .x = 1.08, .y = 0.95, .z = 1.22 } else .{ .x = 1.0, .y = 1.0, .z = 0.95 },
    };
    try pp.applyAll(fb, pp_opts, &pp_rng, ally);

    return .{ .used_gpu = used_gpu, .mood_name = @tagName(mood.kind) };
}

fn setWallpaper(io: std.Io, path: []const u8, ally: std.mem.Allocator) !void {
    const absolute_path = try wallpaper.resolveAbsPath(io, path, ally);
    defer ally.free(absolute_path);
    try wallpaper.setWallpaper(absolute_path);
}
