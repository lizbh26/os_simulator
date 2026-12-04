const std = @import("std");
const vaxis = @import("vaxis");
const Memory = @import("~").models.SystemMemory;
const Label = @import("../../components/label.zig");

const Self = @This();

alloc: std.mem.Allocator,
id_label: Label,
size_label: Label,
labels: std.ArrayList(Label) = .empty,
label_idx: usize = 0,

pub fn init(alloc: std.mem.Allocator) Self {
    return .{ .alloc = alloc, .id_label = Label.init(alloc), .size_label = Label.init(alloc) };
}

pub fn deinit(self: *Self) void {
    self.id_label.deinit();
    self.size_label.deinit();
    for (self.labels.items) |*label| label.deinit();
    self.labels.deinit(self.alloc);
}

// Window cells borrow label text until the terminal has rendered the frame.
fn nextLabel(self: *Self) !*Label {
    if (self.label_idx == self.labels.items.len) {
        try self.labels.append(self.alloc, Label.init(self.alloc));
    }
    const label = &self.labels.items[self.label_idx];
    self.label_idx += 1;
    return label;
}

const StripDimensions = struct {
    id_width: u16,
    size_width: u16,
    chain_width: u16,
    chain_rows: u16,
    rows: u16,
    total: u16,
    stacked: bool,
};

fn stripDimensions(win: vaxis.Window, id_width: usize, size_width: usize, chain_len: usize) StripDimensions {
    const id: u16 = @intCast(@min(id_width, win.width - 1));
    const size: u16 = @intCast(@min(size_width, win.width));
    const stacked = @as(usize, id) + size + 4 >= win.width;
    const available = if (stacked) win.width - id else win.width - id - size - 4;
    const chain: u16 = @intCast(@min(chain_len, available));
    const chain_rows: u16 = @intCast(std.math.divCeil(usize, chain_len, chain) catch unreachable);
    return .{
        .id_width = id,
        .size_width = size,
        .chain_width = chain,
        .chain_rows = chain_rows,
        .rows = chain_rows + @as(u16, if (stacked) 1 else 0),
        .total = if (stacked) @max(id + chain, size) else id + chain + 4 + size,
        .stacked = stacked,
    };
}

fn formatChain(memory: *const Memory, buf: []u8, first: ?usize) ![]const u8 {
    var len: usize = 0;
    var next = first;
    while (next) |idx| {
        len += (try std.fmt.bufPrint(buf[len..], "{d}", .{idx})).len;
        next = memory.page_table[idx].next_idx;
        if (next != null) len += (try std.fmt.bufPrint(buf[len..], " -> ", .{})).len;
    }
    if (first == null) len += (try std.fmt.bufPrint(buf[len..], "N/A", .{})).len;
    return buf[0..len];
}

fn drawChain(self: *Self, win: vaxis.Window, chain: []const u8, style: vaxis.Style) !void {
    var row: u16 = 0;
    var start: usize = 0;
    while (start < chain.len and row < win.height) : (row += 1) {
        const end = @min(start + win.width, chain.len);
        const label = try self.nextLabel();
        try label.changeText(chain[start..end]);
        label.updateStyle(style);
        label.draw(win.child(.{ .y_off = row, .height = 1 }));
        start = end;
    }
}

fn drawLeftEdge(win: vaxis.Window, height: u16, style: vaxis.Style) void {
    for (0..height) |row| {
        win.writeCell(0, @intCast(row), .{
            .char = .{ .grapheme = "█", .width = 1 },
            .style = style,
        });
    }
}

pub fn draw(self: *Self, win: vaxis.Window, memory: *const Memory, size: []const u8, id: []const u8, first: ?usize, color: u8) !u16 {
    if (win.width <= 2 or win.height == 0) return 0;
    self.label_idx = 0;
    var chain_buf: [1024]u8 = undefined;
    const chain = try formatChain(memory, &chain_buf, first);
    const style: vaxis.Style = .{ .fg = .{ .index = color } };
    const id_text = try self.alloc.print("{s}: ", .{id});
    defer self.alloc.free(id_text);
    try self.id_label.changeText(id_text);
    self.id_label.updateStyle(style);
    try self.size_label.changeText(size);
    self.size_label.updateStyle(style);
    const content = win.child(.{ .x_off = 2, .width = win.width - 2 });
    const dim = stripDimensions(content, self.id_label.getWidth(), self.size_label.getWidth(), chain.len);

    const container = content.child(.{
        .width = dim.total,
        .height = @min(dim.rows, win.height),
    });
    drawLeftEdge(win, container.height, style);
    self.id_label.draw(container.child(.{ .width = dim.id_width, .height = 1 }));
    self.size_label.draw(container.child(.{
        .x_off = if (dim.stacked) 0 else dim.id_width + dim.chain_width + 4,
        .y_off = if (dim.stacked) dim.chain_rows else 0,
        .width = dim.size_width,
        .height = 1,
    }));
    try self.drawChain(container.child(.{ .x_off = dim.id_width, .width = dim.chain_width, .height = dim.chain_rows }), chain, style);
    return container.height + 1;
}
