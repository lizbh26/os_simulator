const std = @import("std");
const Allocator = std.mem.Allocator;

const vaxis = @import("vaxis");
const Window = vaxis.Window;

const Label = @import("../../../components/label.zig");

const SystemMemory = @import("~").models.SystemMemory;
const usize_to = @import("~").utils.usize_to;

pub const WIDTH = SystemMemory.FRAME_SIZE;
pub const HEIGHT = 2;

const Self = @This();

alloc: Allocator,

cell: *const SystemMemory.MemoryCell,
lbl: Label,

pub fn init(alloc: Allocator, cell: *const SystemMemory.MemoryCell) Self {
    return .{
        .alloc = alloc,
        .cell = cell,
        .lbl = .init(alloc),
    };
}

pub fn deinit(self: *Self) void {
    self.lbl.deinit();
}

pub fn draw(self: *Self, win: Window) !void {
    const id = if (self.cell.p_ptr) |p| p.id else "-";
    try self.lbl.changeText(id);
    const color: vaxis.Color = .{ .index = if (self.cell.p_ptr != null) getColorCode(id) else 245 };
    self.lbl.updateStyle(.{ .fg = color });

    for (0..@min(WIDTH, win.width)) |i| {
        win.writeCell(usize_to(u16, i), 0, .{
            .char = .{ .grapheme = if (i < self.cell.occupied_n) "█" else "░", .width = 1 },
            .style = .{ .fg = color },
        });
    }
    self.lbl.draw(win.child(.{ .y_off = 1, .width = @min(WIDTH, win.width), .height = 1 }));
}

fn getColorCode(text: []const u8) u8 {
    var code: u8 = 0;
    for (text) |char| {
        code +%= char;
    }
    return 16 + code % 216;
}
