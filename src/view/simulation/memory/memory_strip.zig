const std = @import("std");
const vaxis = @import("vaxis");
const Memory = @import("~").models.SystemMemory;
const Label = @import("../../components/label.zig");

const Self = @This();

alloc: std.mem.Allocator,
id_label: Label,
size_label: Label,
state_label: Label,
labels: std.ArrayList(Label) = .empty,
label_idx: usize = 0,

pub fn init(alloc: std.mem.Allocator) Self {
    return .{ .alloc = alloc, .id_label = Label.init(alloc), .size_label = Label.init(alloc), .state_label = Label.init(alloc) };
}

pub fn deinit(self: *Self) void {
    self.id_label.deinit();
    self.size_label.deinit();
    self.state_label.deinit();
    for (self.labels.items) |*label| label.deinit();
    self.labels.deinit(self.alloc);
}

pub fn draw(
    self: *Self,
    win: vaxis.Window,
    memory: *const Memory,
    size: []const u8,
    id: []const u8,
    first: ?usize,
    color: u8,
    state: ?[]const u8,
) !u16 {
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
    try self.state_label.changeText(state orelse "");
    self.state_label.updateStyle(style);
    const content = win.child(.{ .x_off = 2, .width = win.width - 2 });
    const dim = stripDimensions(
        content,
        self.id_label.getWidth(),
        self.size_label.getWidth(),
        self.state_label.getWidth(),
        chain.len,
    );

    const container = content.child(.{
        .width = content.width,
        .height = @min(dim.rows, win.height),
    });
    drawLeftEdge(win, container.height, style);
    self.id_label.draw(container.child(.{ .width = dim.id_width, .height = 1 }));
    self.drawMetadata(container, dim);
    try self.drawChain(
        container.child(.{
            .x_off = dim.id_width,
            .width = dim.chain_width,
            .height = dim.chain_rows,
        }),
        chain,
        style,
    );
    return container.height + 1;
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
    state_width: u16,
    state_stacked: bool,
    chain_width: u16,
    chain_rows: u16,
    rows: u16,
    metadata_width: u16,
    stacked: bool,
};

fn stripDimensions(
    win: vaxis.Window,
    id_width: usize,
    size_width: usize,
    state_width: usize,
    chain_len: usize,
) StripDimensions {
    const id: u16 = @intCast(@min(id_width, win.width - 1));
    const size: u16 = @intCast(@min(size_width, win.width));
    const state: u16 = @intCast(@min(state_width, win.width));
    const state_stacked = state > 0 and @as(usize, size) + 4 + state > win.width;
    const metadata_width: u16 = if (state_stacked) @max(size, state) else if (state > 0) size + 4 + state else size;
    const metadata_rows: u16 = if (state_stacked) 2 else 1;
    const stacked = @as(usize, id) + metadata_width + 4 >= win.width;
    const available = if (stacked) win.width - id else win.width - id - metadata_width - 4;
    const chain: u16 = @intCast(@min(chain_len, available));
    const chain_rows: u16 = @intCast(std.math.divCeil(usize, chain_len, chain) catch unreachable);
    return .{
        .id_width = id,
        .size_width = size,
        .state_width = state,
        .state_stacked = state_stacked,
        .chain_width = chain,
        .chain_rows = chain_rows,
        .rows = if (stacked) chain_rows + metadata_rows else @max(chain_rows, metadata_rows),
        .metadata_width = metadata_width,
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

fn drawMetadata(self: *Self, win: vaxis.Window, dim: StripDimensions) void {
    const x = win.width - dim.metadata_width;
    const size_x = if (dim.state_stacked) win.width - dim.size_width else x;
    const y: u16 = if (dim.stacked) dim.chain_rows else 0;
    self.size_label.draw(win.child(.{
        .x_off = size_x,
        .y_off = y,
        .width = dim.size_width,
        .height = 1,
    }));
    if (dim.state_width > 0) {
        self.state_label.draw(win.child(.{
            .x_off = win.width - dim.state_width,
            .y_off = if (dim.state_stacked) y + 1 else y,
            .width = dim.state_width,
            .height = 1,
        }));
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
