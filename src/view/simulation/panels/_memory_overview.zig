const std = @import("std");
const vaxis = @import("vaxis");

const usize_to = @import("~").utils.usize_to;
const SystemMemory = @import("~").models.SystemMemory;

const Context = @import("../sim_context.zig");

const Label = @import("../../components/label.zig");
const MemoryCell = @import("components/memory_cell.zig");
const SuspendedStrip = @import("components/suspended_strip.zig");

const Self = @This();

cells: [SystemMemory.FRAMES]MemoryCell,
scroll_row: usize = 0,
max_scroll_row: usize = 0,

title: Label,
alloc: std.mem.Allocator,
ctx: Context,
suspended_title: Label,
strips: std.ArrayList(SuspendedStrip) = .empty,
suspended_scroll: usize = 0,
max_suspended_scroll: usize = 0,

pub fn init(alloc: std.mem.Allocator, ctx: Context) Self {
    var self: Self = .{
        .cells = undefined,
        .title = .init(alloc),
        .alloc = alloc,
        .ctx = ctx,
        .suspended_title = .init(alloc),
    };
    self.title.changeText("Memoria") catch {};
    for (&self.cells, &ctx.planner.memory.page_table) |*cell, *frame| {
        cell.* = .init(alloc, frame);
    }
    return self;
}

pub fn deinit(self: *Self) void {
    for (&self.cells) |*cell| cell.deinit();
    self.title.deinit();
    self.suspended_title.deinit();
    for (self.strips.items) |*strip| strip.deinit();
    self.strips.deinit(self.alloc);
}

pub fn scroll(self: *Self, direction: i2) void {
    if (direction > 0) {
        self.scroll_row = @min(self.scroll_row + 1, self.max_scroll_row);
        self.suspended_scroll = @min(self.suspended_scroll + 1, self.max_suspended_scroll);
    } else if (direction < 0) {
        self.scroll_row -|= 1;
        self.suspended_scroll -|= 1;
    }
}

pub fn draw(self: *Self, win: vaxis.Window) !void {
    if (win.width == 0 or win.height == 0) return;
    self.title.drawCentered(win);

    const columns = @max(1, @divFloor(win.width + 1, MemoryCell.WIDTH + 1));
    const rows = @divCeil(self.cells.len, columns);
    const count = self.ctx.planner.suspended_queue.len;
    const reserved = @min(count + 2, @max(3, @divFloor(win.height, 2)));
    const memory_height = @min(1 + rows * (MemoryCell.HEIGHT + 1), win.height -| reserved);
    const visible_rows = @divFloor(memory_height -| 1, MemoryCell.HEIGHT + 1);
    self.max_scroll_row = rows -| visible_rows;
    self.scroll_row = @min(self.scroll_row, self.max_scroll_row);

    const whitespace = win.width -| ((MemoryCell.WIDTH + 1) * columns - 1);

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
    const list_y = @min(win.height, memory_height + 1);
    if (list_y >= win.height) return;
    const suspended_title = if (count == 0)
        "Sin procesos suspendidos"
    else if (self.ctx.planner.memory.remaining_free < @divCeil((try self.ctx.planner.suspended_queue.peek()).size, SystemMemory.FRAME_SIZE))
        "Procesos suspendidos (Sin espacio para entrar)"
    else
        "Procesos suspendidos";
    try self.suspended_title.changeText(suspended_title);
    self.suspended_title.drawCentered(win.child(.{ .y_off = usize_to(u16, list_y), .height = 1 }));
    const visible_strips = win.height - list_y - 1;
    self.max_suspended_scroll = count -| visible_strips;
    self.suspended_scroll = @min(self.suspended_scroll, self.max_suspended_scroll);
    const shown = @min(count, visible_strips);
    while (self.strips.items.len < shown) {
        try self.strips.append(self.alloc, .init(self.alloc));
    }
    for (0..shown) |i| {
        const process = try self.ctx.planner.suspended_queue.get(self.suspended_scroll + i);
        try self.strips.items[i].draw(win.child(.{
            .y_off = usize_to(u16, list_y + 1 + i),
            .height = 1,
        }), process.*);
    }
}
