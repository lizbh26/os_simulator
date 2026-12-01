const std = @import("std");
const vaxis = @import("vaxis");
const Process = @import("~").models.Process;
const Label = @import("../../../components/label.zig");
const getColorCode = @import("../../utils.zig").getColorCode;

const Self = @This();
alloc: std.mem.Allocator,
label: Label,

pub fn init(alloc: std.mem.Allocator) Self {
    return .{ .alloc = alloc, .label = .init(alloc) };
}

pub fn deinit(self: *Self) void {
    self.label.deinit();
}

pub fn draw(self: *Self, win: vaxis.Window, process: Process.SuspendedProcess) !void {
    if (win.width == 0 or win.height == 0) return;
    const text = try self.alloc.print("ID: {s}  Tamaño: {d}", .{ process.id, process.size });
    defer self.alloc.free(text);
    try self.label.changeText(text);
    const style: vaxis.Style = .{ .fg = .{ .index = getColorCode(process.id) } };
    self.label.updateStyle(style);
    win.writeCell(0, 0, .{ .char = .{ .grapheme = "█", .width = 1 }, .style = style });
    if (win.width > 2) self.label.draw(win.child(.{ .x_off = 2, .width = win.width - 2, .height = 1 }));
}
