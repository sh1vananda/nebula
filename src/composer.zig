const std = @import("std");
const cli = @import("cli.zig");
const rt = @import("raytracer.zig");
const gpu = @import("gpu.zig");
const pp = @import("postprocess.zig");
const png = @import("png.zig");
const mood_sys = @import("mood.zig");
const m = @import("math.zig");
const proc = @import("procedural.zig");
const cam_sys = @import("camera.zig");

pub const RenderResult = struct {
    output_path: []const u8,
    seed: u64,
    mood_name: []const u8,
    used_gpu: bool,
};

pub fn run(args: cli.Args, ally: std.mem.Allocator) !RenderResult {
    const seed: u64 = args.seed orelse @intCast(std.time.milliTimestamp());
    var rng = m.Rng.init(seed);

    const mood_kind: mood_sys.MoodKind = if (std.mem.eql(u8, args.mood, "chaos")) .chaos else if (std.mem.eql(u8, args.mood, "geometric")) .geometric else if (std.mem.eql(u8, args.mood, "calm")) .calm else .random;
    const mood = mood_sys.Mood.fromKind(mood_kind, &rng);

    // ── Generate Scene ───────────────────────────────────────────────────────
    const gen_kind = proc.randomKind(&mood, &rng);
    var scene = try proc.generate(ally, &rng, &mood, gen_kind);
    defer scene.deinit(ally);

    // ── Framebuffer & Camera ──────────────────────────────────────────────────
    var fb = try rt.Framebuffer.init(ally, args.width, args.height);
    defer fb.deinit();

    const aspect = @as(f32, @floatFromInt(fb.width)) / @as(f32, @floatFromInt(fb.height));
    const cam = cam_sys.randomCamera(scene.centroid(), scene.boundingRadius(), &rng, aspect);

    // ── Render ───────────────────────────────────────────────────────────────
    const render_samples: u32 = args.samples;
    std.debug.print("\n  Rendering...\n", .{});

    const used_gpu = gpu.renderGpu(&fb, &scene, &cam, render_samples, seed, ally);
    if (!used_gpu) {
        std.debug.print("  GPU failed, falling back to CPU...\n", .{});
        try rt.render(&fb, &scene, &cam, render_samples, seed, ally);
    } else {
        std.debug.print("  GPU render complete.\n", .{});
    }

    // ── Post-process ─────────────────────────────────────────────────────────
    var pp_rng = m.Rng.init(seed ^ 0x5678);
    const pp_opts = pp.PostProcessOpts{
        .bloom = mood.pp_bloom,
        .kaleid = mood.pp_kaleid,
        .pixel_sort = mood.pp_pixel_sort,
        .color_grade = mood.pp_color_grade,
        .dither = true,
    };
    try pp.applyAll(&fb, pp_opts, &pp_rng, ally);

    // ── Save ─────────────────────────────────────────────────────────────────
    const out_path = if (args.output) |o| o else try std.fmt.allocPrint(ally, "nebula_{d}.png", .{seed});
    std.debug.print("  Saving to {s}...\n", .{out_path});
    try png.writePng(out_path, &fb);

    return RenderResult{
        .output_path = out_path,
        .seed = seed,
        .mood_name = @tagName(mood.kind),
        .used_gpu = used_gpu,
    };
}
