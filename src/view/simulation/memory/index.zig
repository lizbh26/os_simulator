const std = @import("std");
const vaxis = @import("vaxis");
const Process = @import("~").models.Process;
const Memory = @import("~").models.SystemMemory;
const Label = @import("../../components/label.zig");
const MemoryStrip = @import("memory_strip.zig");
const getColorCode = @import("../utils.zig").getColorCode;

const Self = @This();

alloc: std.mem.Allocator,
memory: *const Memory,
offset: usize = 0,
title: Label,
strips: std.ArrayList(MemoryStrip) = .empty,

pub fn init(alloc: std.mem.Allocator, memory: *const Memory) Self {
    return .{ .alloc = alloc, .memory = memory, .title = Label.init(alloc) };
}

pub fn deinit(self: *Self) void {
    self.title.deinit();
    for (self.strips.items) |*strip| strip.deinit();
    self.strips.deinit(self.alloc);
}

fn countStrips(self: Self) usize {
    var count: usize = 1; // The free-frame strip is always present.
    for (self.memory.page_table) |cell| {
        if (cell.p_ptr != null and cell.p_idx == 0) count += 1;
    }
    return count;
}

pub fn scroll(self: *Self, direction: i2) void {
    if (direction == 1 and self.offset + 1 < self.countStrips()) self.offset += 1;
    if (direction == -1 and self.offset > 0) self.offset -= 1;
}

pub fn draw(self: *Self, win: vaxis.Window) !void {
    if (win.width == 0 or win.height == 0) return;
    try self.title.changeText("Tabla de páginas");
    self.title.drawCentered(win);
    while (self.strips.items.len < self.countStrips()) {
        try self.strips.append(self.alloc, MemoryStrip.init(self.alloc));
    }
    self.offset = @min(self.offset, self.countStrips() - 1);

    if (win.width <= 4) return;
    const strips_container = win.child(.{ .x_off = 2, .width = win.width - 4 });
    var strip_idx: usize = 0;
    var y: u16 = 2;
    const memory = self.memory;
    for (memory.page_table, 0..) |cell, idx| {
        if (cell.p_ptr) |p| {
            if (cell.p_idx != 0) continue;
            if (strip_idx >= self.offset and y < win.height) {
                var size_buf: [32]u8 = undefined;
                const size = try std.fmt.bufPrint(&size_buf, "Tamaño: {d}", .{p.size});
                y += try self.strips.items[strip_idx].draw(strips_container.child(.{ .y_off = y }), memory, size, p.id, idx, getColorCode(p.id), Process.processStageToString(p.stage));
            }
            strip_idx += 1;
        }
    }
    if (y < win.height) {
        var size_buf: [32]u8 = undefined;
        const size = try std.fmt.bufPrint(&size_buf, "Libres: {d}", .{memory.remaining_free});
        _ = try self.strips.items[strip_idx].draw(strips_container.child(.{ .y_off = y }), memory, size, "Marcos libres", memory.next_free_idx, 255, null);
    }
}
