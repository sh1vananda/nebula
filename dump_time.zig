const std = @import("std"); pub fn main() void { comptime @compileLog(@typeInfo(std.time).Struct.decls); }
