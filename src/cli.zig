const std = @import("std");

pub const Args = struct {
    seed: ?u64 = null,
    daily: bool = false,
    mood: []const u8 = "evolve",
    width: u32 = 3840,
    height: u32 = 2160,
    samples: ?u32 = null,
    classic: bool = false,
    output: ?[]const u8 = null,
    no_set: bool = false,
    cpu_only: bool = false,
    help: bool = false,
};

const USAGE =
    \\NEBULA – Procedural Wallpaper Generator
    \\
    \\Usage: nebula [options]
    \\
    \\Options:
    \\  --seed <u64>      Replay a seed (default: fresh random seed)
    \\  --daily           Use today's local YYYYMMDD seed
    \\  --mood <name>     life | universe | death | pain | suffering | biology | chemistry
    \\                    calm | chaos | geometric | strange | random | deep | devil | evolve (default)
    \\  --classic         Use the original path-traced presets
    \\  --width <px>      Image width   (default: 3840)
    \\  --height <px>     Image height  (default: 2160)
    \\  --samples <n>     Samples per pixel (devil: 32, deep: 16, other events: 4, classic: 256)
    \\  --output <path>   Output PNG path (default includes the seed and, for deep or devil, the mood)
    \\  --no-set          Don't set as desktop wallpaper, only save PNG
    \\  --cpu             Force CPU rendering (disable CUDA)
    \\  --help            Show this help
    \\
;

pub fn parse(args_slice: []const [:0]const u8) !Args {
    var args = Args{};
    if (args_slice.len <= 1) return args;

    var i: usize = 1;
    while (i < args_slice.len) : (i += 1) {
        const arg = args_slice[i];
        if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
            args.help = true;
        } else if (std.mem.eql(u8, arg, "--no-set")) {
            args.no_set = true;
        } else if (std.mem.eql(u8, arg, "--daily")) {
            args.daily = true;
        } else if (std.mem.eql(u8, arg, "--classic")) {
            args.classic = true;
        } else if (std.mem.eql(u8, arg, "--cpu")) {
            args.cpu_only = true;
        } else if (std.mem.eql(u8, arg, "--seed")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.seed = try std.fmt.parseInt(u64, args_slice[i], 10);
        } else if (std.mem.eql(u8, arg, "--mood")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.mood = args_slice[i];
        } else if (std.mem.eql(u8, arg, "--width")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.width = try std.fmt.parseInt(u32, args_slice[i], 10);
        } else if (std.mem.eql(u8, arg, "--height")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.height = try std.fmt.parseInt(u32, args_slice[i], 10);
        } else if (std.mem.eql(u8, arg, "--samples")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.samples = try std.fmt.parseInt(u32, args_slice[i], 10);
        } else if (std.mem.eql(u8, arg, "--output")) {
            i += 1;
            if (i >= args_slice.len) return error.MissingArg;
            args.output = args_slice[i];
        } else {
            std.debug.print("Unknown option: {s}\n", .{arg});
            return error.UnknownArg;
        }
    }
    if (args.daily and args.seed != null) return error.ConflictingSeeds;
    if (!args.help and (args.width == 0 or args.height == 0 or args.samples == 0)) {
        std.debug.print("Width, height, and samples must be greater than zero.\n", .{});
        return error.InvalidRenderSettings;
    }
    if ((args.samples orelse 4) > std.math.maxInt(i32) or
        @as(u64, args.width) * args.height > std.math.maxInt(i32) / 3) return error.RenderTooLarge;
    return args;
}

pub fn printUsage() void {
    std.debug.print("{s}", .{USAGE});
}

test "fresh evolution, daily mode and explicit seeds are distinct" {
    const defaults = try parse(&.{"nebula"});
    try std.testing.expectEqualStrings("evolve", defaults.mood);
    try std.testing.expect(defaults.seed == null and !defaults.daily);
    const daily = try parse(&.{ "nebula", "--daily" });
    try std.testing.expect(daily.daily);
    const replay = try parse(&.{ "nebula", "--seed", "18446744073709551615" });
    try std.testing.expectEqual(std.math.maxInt(u64), replay.seed.?);
    try std.testing.expectError(error.ConflictingSeeds, parse(&.{ "nebula", "--daily", "--seed", "0" }));
}
