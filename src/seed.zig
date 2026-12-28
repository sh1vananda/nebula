const builtin = @import("builtin");
const std = @import("std");

const SYSTEMTIME = extern struct {
    wYear: u16,
    wMonth: u16,
    wDayOfWeek: u16,
    wDay: u16,
    wHour: u16,
    wMinute: u16,
    wSecond: u16,
    wMilliseconds: u16,
};

extern "kernel32" fn GetLocalTime(lpSystemTime: *SYSTEMTIME) callconv(.winapi) void;

/// Returns today's seed as YYYYMMDD (e.g. 20260304 for March 4 2026).
pub fn dateSeed() u64 {
    if (builtin.os.tag == .windows) {
        var st: SYSTEMTIME = undefined;
        GetLocalTime(&st);
        return @as(u64, st.wYear) * 10000 + @as(u64, st.wMonth) * 100 + @as(u64, st.wDay);
    }

    // Non-Windows fallback keeps the helper usable for tests/builds on other hosts.
    return 19700101;
}

/// Print the seed to stdout so the user can reproduce the image.
pub fn printSeed(seed: u64) void {
    std.debug.print("NEBULA seed: {d}  (re-run with --seed {d} to reproduce)\n", .{ seed, seed });
}
