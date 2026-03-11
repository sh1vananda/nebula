const std = @import("std");
const rt = @import("raytracer.zig");

// Raw Win32 File I/O to bypass broken std implementation in 0.16.0-dev
const win = struct {
    pub const GENERIC_WRITE = 0x40000000;
    pub const CREATE_ALWAYS = 2;
    pub const FILE_ATTRIBUTE_NORMAL = 0x80;
    pub extern "kernel32" fn CreateFileA(lpFileName: [*:0]const u8, dwDesiredAccess: u32, dwShareMode: u32, lpSecurityAttributes: ?*anyopaque, dwCreationDisposition: u32, dwFlagsAndAttributes: u32, hTemplateFile: ?*anyopaque) callconv(.c) *anyopaque;
    pub extern "kernel32" fn WriteFile(hFile: *anyopaque, lpBuffer: [*]const u8, nNumberOfBytesToWrite: u32, lpNumberOfBytesWritten: ?*u32, lpOverlapped: ?*anyopaque) callconv(.c) i32;
    pub extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(.c) i32;
};

pub fn writePng(path: []const u8, fb: *const rt.Framebuffer) !void {
    const ally = std.heap.page_allocator;
    const path_z = try ally.dupeZ(u8, path);
    defer ally.free(path_z);

    const handle = win.CreateFileA(path_z, win.GENERIC_WRITE, 0, null, win.CREATE_ALWAYS, win.FILE_ATTRIBUTE_NORMAL, null);
    if (handle == @as(*anyopaque, @ptrFromInt(@as(usize, 0xFFFFFFFFFFFFFFFF)))) return error.OpenFailed;
    defer _ = win.CloseHandle(handle);

    // Manual storage for IDAT
    var idat_buf = std.ArrayListUnmanaged(u8){};
    defer idat_buf.deinit(ally);

    const Win32Writer = struct {
        h: *anyopaque,
        pub fn write(self: @This(), bytes: []const u8) !usize {
            var written: u32 = 0;
            if (win.WriteFile(self.h, bytes.ptr, @intCast(bytes.len), &written, null) == 0) return error.WriteFailed;
            return written;
        }
    };
    const writer = Win32Writer{ .h = handle };

    _ = try writer.write(&[_]u8{ 137, 80, 78, 71, 13, 10, 26, 10 });

    {
        var buf: [13]u8 = undefined;
        std.mem.writeInt(u32, buf[0..4], fb.width, .big);
        std.mem.writeInt(u32, buf[4..8], fb.height, .big);
        buf[8] = 8;
        buf[9] = 2;
        buf[10] = 0;
        buf[11] = 0;
        buf[12] = 0;
        try writeChunk(writer, "IHDR", &buf);
    }

    const raw_len = fb.height * (1 + fb.width * 3);
    var raw = try ally.alloc(u8, raw_len);
    defer ally.free(raw);
    var pos: usize = 0;
    for (0..fb.height) |y| {
        raw[pos] = 0;
        pos += 1;
        for (0..fb.width) |x| {
            const p = fb.pixels[y * fb.width + x];
            raw[pos + 0] = @intFromFloat(std.math.clamp(p.x, 0.0, 1.0) * 255.0 + 0.5);
            raw[pos + 1] = @intFromFloat(std.math.clamp(p.y, 0.0, 1.0) * 255.0 + 0.5);
            raw[pos + 2] = @intFromFloat(std.math.clamp(p.z, 0.0, 1.0) * 255.0 + 0.5);
            pos += 3;
        }
    }

    try zlibStored(&idat_buf, ally, raw);
    try writeChunk(writer, "IDAT", idat_buf.items);
    try writeChunk(writer, "IEND", &[_]u8{});
}

fn writeChunk(writer: anytype, chunk_type: *const [4]u8, data: []const u8) !void {
    var len_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &len_buf, @intCast(data.len), .big);
    _ = try writer.write(&len_buf);
    _ = try writer.write(chunk_type);
    _ = try writer.write(data);
    var crc = std.hash.Crc32.init();
    crc.update(chunk_type);
    crc.update(data);
    var crc_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &crc_buf, crc.final(), .big);
    _ = try writer.write(&crc_buf);
}

fn zlibStored(out: *std.ArrayListUnmanaged(u8), ally: std.mem.Allocator, data: []const u8) !void {
    try out.appendSlice(ally, &[_]u8{ 0x78, 0x01 });
    const BLEN: usize = 65535;
    var offset: usize = 0;
    while (offset < data.len) {
        const end = @min(offset + BLEN, data.len);
        const chunk = data[offset..end];
        const final: u8 = if (end == data.len) 0x01 else 0x00;
        try out.append(ally, final);
        const len: u16 = @intCast(chunk.len);
        try out.append(ally, @intCast(len & 0xFF));
        try out.append(ally, @intCast((len >> 8) & 0xFF));
        const nlen: u16 = ~len;
        try out.append(ally, @intCast(nlen & 0xFF));
        try out.append(ally, @intCast((nlen >> 8) & 0xFF));
        try out.appendSlice(ally, chunk);
        offset = end;
    }
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (data) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    const adler = (s2 << 16) | s1;
    var adler_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &adler_buf, adler, .big);
    try out.appendSlice(ally, &adler_buf);
}
