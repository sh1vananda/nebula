/// Sets the Windows desktop wallpaper via SystemParametersInfoW.
const std = @import("std");

// Declare the Win32 function directly — std.os.windows doesn't expose it in 0.13.
extern "user32" fn SystemParametersInfoW(
    uiAction: u32,
    uiParam: u32,
    pvParam: ?*anyopaque,
    fWinIni: u32,
) callconv(.C) i32;

pub fn setWallpaper(path: []const u8) !void {
    if (@import("builtin").os.tag != .windows) return;

    // Convert UTF-8 path to wide (UTF-16LE) null-terminated string
    var buf: [4096]u16 = undefined;
    const len = try std.unicode.utf8ToUtf16Le(buf[0 .. buf.len - 1], path);
    buf[len] = 0; // null terminate
    const wide_path: *anyopaque = @ptrCast(&buf);

    const SPI_SETDESKWALLPAPER: u32 = 0x0014;
    const SPIF_UPDATEINIFILE: u32 = 0x0001;
    const SPIF_SENDCHANGE: u32 = 0x0002;

    const result = SystemParametersInfoW(
        SPI_SETDESKWALLPAPER,
        0,
        wide_path,
        SPIF_UPDATEINIFILE | SPIF_SENDCHANGE,
    );
    if (result == 0) {
        return error.WallpaperSetFailed;
    }
}

/// Resolve to an absolute path so SystemParametersInfoW works correctly with relative paths.
pub fn resolveAbsPath(path: []const u8, ally: std.mem.Allocator) ![]u8 {
    return std.fs.cwd().realpathAlloc(ally, path);
}
