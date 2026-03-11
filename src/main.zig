const std = @import("std");
const cli = @import("cli.zig");
const composer = @import("composer.zig");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const ally = gpa.allocator();

    const args = try std.process.argsAlloc(ally);
    defer std.process.argsFree(ally, args);

    const parsed_args = try cli.parse(args);

    std.debug.print("\n  N E B U L A\n", .{});
    std.debug.print("  =====================================\n", .{});
    std.debug.print("  Procedural Wallpaper Generator v0.1.0\n\n", .{});

    const result = try composer.run(parsed_args, ally);

    std.debug.print("\n  ✅ Render complete!\n", .{});
    std.debug.print("  Mood:   {s}\n", .{result.mood_name});
    std.debug.print("  Seed:   {d}\n", .{result.seed});
    std.debug.print("  Output: {s}\n", .{result.output_path});

    std.process.exit(0);
}
