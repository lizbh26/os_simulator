const std = @import("std");

const parseNumber = @import("../utils/index.zig").parse_number;

const Self = @This();
pub const Operand = enum { sum, diff, product, division, remainder };

a: i32 = 0,
b: i32 = 0,
operand: Operand = .sum,
result: ?f32 = null,

pub const empty: Self = .{};

pub fn init(random: std.Random) Self {
    const a = random.intRangeAtMost(i32, -9999, 9999);
    var b = random.intRangeAtMost(i32, -9999, 9999);

    const operand: Operand = switch (random.intRangeAtMost(u8, 1, 5)) {
        1 => .sum,
        2 => .diff,
        3 => .product,
        4 => blk: {
            if (b == 0) b = 1;
            break :blk .division;
        },
        5 => blk: {
            if (b == 0) b = 1;
            break :blk .remainder;
        },
        else => unreachable,
    };

    return .{
        .a = a,
        .b = b,
        .operand = operand,
        .result = null,
    };
}

pub fn calculate(self: *Self) void {
    if (self.result != null) return;

    const a: f32 = @floatFromInt(self.a);
    const b: f32 = @floatFromInt(self.b);

    self.result = switch (self.operand) {
        .sum => a + b,
        .diff => a - b,
        .product => a * b,
        .division => a / b,
        .remainder => @mod(a, b),
    };
}

pub fn isInvalid(self: *Self) bool {
    return (self.operand == .division and self.b == 0);
}

pub fn toString(self: Self, alloc: std.mem.Allocator, displayResult: bool) ![]const u8 {
    const operand: u8 =
        switch (self.operand) {
            .sum => '+',
            .diff => '-',
            .product => '*',
            .division => '/',
            .remainder => '%',
        };

    var resStr: []const u8 = "";
    if (displayResult) {
        if (self.result) |res| {
            resStr = try alloc.print(" = {d:.4}", .{res});
        } else {
            resStr = try alloc.dupe(u8, " = ERROR");
        }
    } else resStr = try alloc.dupe(u8, "");
    defer alloc.free(resStr);

    return try alloc.print(
        "{d} {c} {d}{s}",
        .{ self.a, operand, self.b, resStr },
    );
}

pub const ParsingError = error{ InvalidOperation, DivisionByZero, Overflow, InvalidCharacter };
pub fn fromString(str: []const u8) ParsingError!Self {
    var op_index: ?usize = null;
    var op_type: ?Operand = null;
    var op_len: usize = 1; // Track operator length to slice 'b' correctly
    var res_index: ?usize = null;
    var result: ?f32 = null;
    var i: usize = 0;

    // Skip leading whitespace
    while (i < str.len and std.ascii.isWhitespace(str[i])) : (i += 1) {}

    // Skip a leading '+' or '-'
    if (i < str.len and (str[i] == '-' or str[i] == '+')) {
        i += 1;
    }

    while (i < str.len) : (i += 1) {
        if (std.mem.startsWith(u8, str[i..], "mod")) {
            op_type = .remainder;
            op_len = 3;
        } else {
            switch (str[i]) {
                '+' => op_type = .sum,
                '-' => op_type = .diff,
                '*', 'x' => op_type = .product,
                '/' => op_type = .division,
                '%' => op_type = .remainder,

                else => continue,
            }
        }

        op_index = i;
        break;
    }

    if (op_index == null or op_type == null) {
        return error.InvalidOperation;
    }

    while (i < str.len) : (i += 1) {
        if (str[i] == '=') {
            res_index = i;
            break;
        }
    }

    const op_end = if (res_index) |idx| idx else str.len;

    // Split string and trim whitespace on both ends of both operands
    const a_str = std.mem.trim(u8, str[0..op_index.?], &std.ascii.whitespace);
    const b_str = std.mem.trim(u8, str[op_index.? + op_len .. op_end], &std.ascii.whitespace);

    const a = try parseNumber(i32, a_str);
    const b = try parseNumber(i32, b_str);

    if (op_type.? == .division and b == 0) return error.DivisionByZero;

    if (res_index) |idx| {
        const res_str = std.mem.trim(u8, str[idx + 1 ..], &std.ascii.whitespace);
        if (!std.mem.eql(u8, res_str, "ERROR"))
            result = try parseNumber(f32, res_str);
    }

    return Self{
        .a = a,
        .b = b,
        .operand = op_type.?,
        .result = result,
    };
}

test "string serialization" {
    const op: Self = .{
        .a = 1,
        .b = 2,
        .operand = .product,
        .result = -1,
    };
    const opStr = try op.toString(std.testing.allocator, true);
    defer std.testing.allocator.free(opStr);
    try std.testing.expectEqualStrings(
        "1 * 2 = -1.0000",
        opStr,
    );
}

test "string parsing" {
    const opRes: Self = try .fromString("6 mod 5 = ERROR");
    try std.testing.expectEqualDeep(
        Self{
            .a = 6,
            .b = 5,
            .operand = .remainder,
            .result = null,
        },
        opRes,
    );
}
