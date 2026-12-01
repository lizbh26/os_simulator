const std = @import("std");
const Allocator = std.mem.Allocator;

const vaxis = @import("vaxis");
const Window = vaxis.Window;

const Label = @import("../../../components/label.zig");

const SystemMemory = @import("~").models.SystemMemory;
const usize_to = @import("~").utils.usize_to;
const getColorCode = @import("../../utils.zig").getColorCode;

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
    const lbl = if (self.cell.p_ptr) |p|
        try self.alloc.print("{s}:{d}", .{ p.id, self.cell.p_idx })
    else
        "-";
    try self.lbl.changeText(lbl);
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
