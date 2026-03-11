const std = @import("std");

/// Returns today's seed as YYYYMMDD (e.g. 20260304 for March 4 2026).
pub fn dateSeed() u64 {
    var x: u8 = 0;
    const ptr_val = @intFromPtr(&x);
    // Multiply by a large prime to scramble ASLR chunks
    return ptr_val *% 11400714819323198485;
}

/// Print the seed to stdout so the user can reproduce the image.
pub fn printSeed(seed: u64) void {
    std.debug.print("NEBULA seed: {d}  (re-run with --seed {d} to reproduce)\n", .{ seed, seed });
}
