const std = @import("std");
const cli = @import("cli.zig");
const composer = @import("composer.zig");

test {
    _ = @import("postprocess.zig");
    _ = @import("events.zig");
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const parsed_args = try cli.parse(args);
    if (parsed_args.help) {
        cli.printUsage();
        return;
    }

    std.debug.print("\n  N E B U L A\n", .{});
    std.debug.print("  =====================================\n", .{});
    std.debug.print("  Procedural Wallpaper Generator v0.2.0\n\n", .{});

    const result = try composer.run(parsed_args, init.io, init.gpa);
    defer init.gpa.free(result.output_path);

    std.debug.print("\n  ✅ Render complete!\n", .{});
    std.debug.print("  Mood:   {s}\n", .{result.mood_name});
    std.debug.print("  Seed:   {d}\n", .{result.seed});
    std.debug.print("  Output: {s}\n", .{result.output_path});
}
