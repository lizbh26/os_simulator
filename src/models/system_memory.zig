const std = @import("std");
const Allocator = std.mem.Allocator;

const Process = @import("process.zig");

const utils = @import("../utils/index.zig");

pub const MEMORY_SIZE = 230;
pub const FRAME_SIZE = 5;
pub const FRAMES = @divFloor(MEMORY_SIZE, FRAME_SIZE);

const Self = @This();

pub const MemoryCell = struct {
    p_ptr: ?*Process = null,
    p_idx: usize = 0,
    occupied_n: u8 = 0,
    next_idx: ?usize = null,
    prev_idx: ?usize = null,
};

page_table: [FRAMES]MemoryCell = @splat(.{}),

next_free_idx: ?usize = 0,
remaining_free: usize = FRAMES - 1,

pub fn init() Self {
    var self: Self = .{};
    self.page_table[0].prev_idx = null;
    for (1..self.page_table.len) |i| {
        self.page_table[i].prev_idx = i - 1;
        self.page_table[i - 1].next_idx = i;
    }
    return self;
}

pub fn add(self: *Self, p: *Process) Allocator.Error!void {
    const frames = @divCeil(p.size, FRAME_SIZE);
    if (self.remaining_free < frames) return Allocator.Error.OutOfMemory;
    self.remaining_free -= frames;

    var prev_idx: ?usize = null;
    for (0..frames) |f| {
        var m = &self.page_table[self.next_free_idx.?];
        m.p_ptr = p;
        m.p_idx = f;
        m.occupied_n = @min(p.size - FRAME_SIZE * f, FRAME_SIZE);
        m.prev_idx = prev_idx;
        prev_idx = self.next_free_idx;
        self.next_free_idx = m.next_idx;
    }
}
pub fn remove(self: *Self, p: *Process) void {
    var found_idx: usize = 0;
    for (self.page_table, 0..) |m, i| {
        if (std.mem.eql(u8, (m.p_ptr orelse continue).id, p.id)) found_idx = utils.usize_to(u8, i);
    }

    var head_idx = found_idx;
    while (self.page_table[head_idx].prev_idx) |prev| {
        head_idx = prev;
    }

    var tail_idx = found_idx;
    while (self.page_table[head_idx].next_idx) |next| {
        tail_idx = next;
    }

    self.page_table[tail_idx].next_idx = self.next_free_idx;
    self.next_free_idx = head_idx;
}
