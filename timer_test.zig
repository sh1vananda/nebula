const std = @import("std"); pub fn main() !void { var t = try std.time.Timer.start(); _ = t.read(); }
