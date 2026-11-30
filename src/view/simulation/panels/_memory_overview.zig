const std = @import("std");
const vaxis = @import("vaxis");

const usize_to = @import("~").utils.usize_to;
const SystemMemory = @import("~").models.SystemMemory;

const Context = @import("../sim_context.zig");

const Label = @import("../../components/label.zig");
const MemoryCell = @import("components/memory_cell.zig");

const Self = @This();

cells: [SystemMemory.FRAMES]MemoryCell,
scroll_row: usize = 0,
max_scroll_row: usize = 0,

title: Label,

pub fn init(alloc: std.mem.Allocator, ctx: Context) Self {
    var self: Self = .{
        .cells = undefined,
        .title = .init(alloc),
    };
    self.title.changeText("Memoria") catch {};
    for (&self.cells, &ctx.planner.memory.page_table) |*cell, *frame| {
        cell.* = .init(alloc, frame);
    }
    return self;
}

pub fn deinit(self: *Self) void {
    for (&self.cells) |*cell| cell.deinit();
}

pub fn scroll(self: *Self, direction: i2) void {
    if (direction > 0) self.scroll_row = @min(self.scroll_row + 1, self.max_scroll_row);
    if (direction < 0) self.scroll_row -|= 1;
}

pub fn draw(self: *Self, win: vaxis.Window) !void {
    if (win.width == 0 or win.height == 0) return;
    self.title.drawCentered(win);

    const columns = @max(1, @divFloor(win.width + 1, MemoryCell.WIDTH + 1));
    const visible_rows = @divFloor(win.height - 1, MemoryCell.HEIGHT + 1);
    if (visible_rows == 0) return;

    const rows = @divCeil(self.cells.len, columns);
    self.max_scroll_row = rows -| visible_rows;
    self.scroll_row = @min(self.scroll_row, self.max_scroll_row);

    const whitespace = win.width - ((MemoryCell.WIDTH + 1) * columns - 1);

    const first = self.scroll_row * columns;
    const end = @min(self.cells.len, first + visible_rows * columns);
    for (first..end) |i| {
        const position = i - first;
        try self.cells[i].draw(win.child(.{
            .x_off = usize_to(u16, (position % columns) * (MemoryCell.WIDTH + 1) + @divFloor(whitespace, 2)),
            .y_off = usize_to(u16, 2 + (position / columns) * (MemoryCell.HEIGHT + 1)),
            .width = @min(win.width, MemoryCell.WIDTH),
            .height = MemoryCell.HEIGHT,
        }));
    }
}
