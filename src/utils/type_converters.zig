const std = @import("std");

pub fn usize_to(comptime T: type, v: usize) T {
    const min = @min(v, @as(usize, std.math.maxInt(T)));
    return @intCast(min);
}

pub fn parse_number(comptime T: type, text: []const u8) !T {
    return switch (@typeInfo(T)) {
        .float => std.fmt.parseFloat(T, text),
        .int => std.fmt.parseInt(T, text, 10),
        else => unreachable,
    };
}
