const std = @import("std");
const math = @import("math.zig");
const Framebuffer = @import("raytracer.zig").Framebuffer;
const gpu = @import("gpu.zig");
const pp = @import("postprocess.zig");

// Indices are shared by the CPU and CUDA entry points.
pub const Event = enum(c_int) {
    life, universe, death, pain, suffering, biology, chemistry, evolve, deep, devil,

    pub fn defaultSamples(self: Event) u32 {
        return switch (self) {
            .devil => 32,
            .deep => 16,
            else => 4,
        };
    }
};

pub fn select(name: []const u8, classic: bool, rng: *math.Rng) !?Event {
    if (std.meta.stringToEnum(Event, name)) |event| {
        if (classic and event == .evolve) return null;
        if (classic) return error.EventRequiresModernRenderer;
        return event;
    }
    const mood = std.meta.stringToEnum(@import("mood.zig").MoodKind, name) orelse return error.UnknownMood;
    if (classic) return null;
    return switch (mood) {
        .calm => .life,
        .geometric => .chemistry,
        .strange => .biology,
        .random => @enumFromInt(rng.usize_range(0, @intFromEnum(Event.evolve))),
        .chaos => null,
    };
}

extern fn nebula_event_row(pixels: [*]math.Vec3, y: c_int, w: c_int, h: c_int, samples: c_int, seed: u64, event: Event) void;

fn renderRow(fb: *Framebuffer, y: usize, samples: u32, seed: u64, event: Event) void {
    nebula_event_row(fb.pixels.ptr + y * fb.width, @intCast(y), @intCast(fb.width), @intCast(fb.height), @intCast(samples), seed, event);
}

test "seeded events and classic presets route to their own renderers" {
    var first = math.Rng.init(714);
    var second = math.Rng.init(714);
    const chosen = try select("random", false, &first);
    try std.testing.expectEqual(Event.evolve, (try select("evolve", false, &first)).?);
    try std.testing.expectEqual(Event.deep, (try select("deep", false, &first)).?);
    const devil = (try select("devil", false, &first)).?;
    try std.testing.expectEqual(Event.devil, devil);
    try std.testing.expectEqual(@as(u32, 32), devil.defaultSamples());
    try std.testing.expect(try select("evolve", true, &first) == null);
    try std.testing.expect(chosen != null);
    try std.testing.expectEqual(chosen, try select("random", false, &second));
    try std.testing.expectEqual(Event.chemistry, (try select("geometric", false, &first)).?);
    try std.testing.expect(try select("geometric", true, &first) == null);
    try std.testing.expect(try select("chaos", false, &first) == null);
    try std.testing.expectError(error.UnknownMood, select("invalid", false, &first));
}

pub fn render(fb: *Framebuffer, io: std.Io, event: Event, samples: u32, seed: u64, cpu_only: bool) !bool {
    std.debug.print("  Rendering {s} at {d} samples per pixel...\n", .{ @tagName(event), samples });
    const symbol: [:0]const u8 = switch (event) {
        .devil => "nebula_devil_gpu",
        .deep => "nebula_deep_gpu",
        .evolve => "nebula_evolve_gpu",
        else => "nebula_event_gpu",
    };
    const used_gpu = !cpu_only and gpu.renderEvent(fb, samples, seed, @intFromEnum(event), symbol);
    if (!used_gpu) {
        std.debug.print("  Rendering on CPU.\n", .{});
        var group: std.Io.Group = .init;
        defer group.cancel(io);
        for (0..fb.height) |y| group.async(io, renderRow, .{ fb, y, samples, seed, event });
        try group.await(io);
    } else {
        std.debug.print("  GPU render complete.\n", .{});
    }
    var rng = math.Rng.init(seed ^ 0x5678);
    try pp.applyAll(fb, .{
        .bloom = true,
        .bloom_r = @max(2, @min(fb.width, fb.height) / 90),
        .bloom_thr = 0.28,
        .bloom_str = 0.42,
        .dither = true,
        .dither_str = 0.006,
    }, &rng, fb.allocator);
    return used_gpu;
}
