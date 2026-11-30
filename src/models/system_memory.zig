const std = @import("std");
const Allocator = std.mem.Allocator;

const Process = @import("process.zig");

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
remaining_free: usize = FRAMES,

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
        const idx = self.next_free_idx.?;
        const next_free = self.page_table[idx].next_idx;
        self.page_table[idx] = .{
            .p_ptr = p,
            .p_idx = f,
            .occupied_n = @intCast(@min(p.size - FRAME_SIZE * f, FRAME_SIZE)),
            .prev_idx = prev_idx,
        };
        if (prev_idx) |prev| self.page_table[prev].next_idx = idx;
        prev_idx = idx;
        self.next_free_idx = next_free;
        if (next_free) |next| self.page_table[next].prev_idx = null;
    }
}

pub fn remove(self: *Self, p: *Process) void {
    // Scan the fixed page table so removal never follows stale process links.
    for (&self.page_table, 0..) |*cell, idx| {
        if (cell.p_ptr != p) continue;
        cell.* = .{ .next_idx = self.next_free_idx };
        if (self.next_free_idx) |next| self.page_table[next].prev_idx = idx;
        self.next_free_idx = idx;
        self.remaining_free += 1;
    }
}

test "release and reuse frames without crossing process chains" {
    var memory = Self.init();
    var first = Process.empty;
    first.size = 7;
    var second = Process.empty;
    second.size = 5;
    try memory.add(&first);
    try memory.add(&second);
    try std.testing.expectEqual(@as(?usize, null), memory.page_table[1].next_idx);
    memory.remove(&first);
    try std.testing.expectEqual(@as(usize, FRAMES - 1), memory.remaining_free);
    try std.testing.expect(memory.page_table[2].p_ptr == &second);
    try std.testing.expectEqual(@as(u8, 0), memory.page_table[0].occupied_n);
    try std.testing.expect(memory.page_table[0].p_ptr == null);
    memory.remove(&first);
    try std.testing.expectEqual(@as(usize, FRAMES - 1), memory.remaining_free);
    try memory.add(&first);
    memory.remove(&second);
    memory.remove(&first);
    try std.testing.expectEqual(@as(usize, FRAMES), memory.remaining_free);

    first.size = MEMORY_SIZE;
    for (0..3) |_| {
        try memory.add(&first);
        try std.testing.expectEqual(@as(?usize, null), memory.next_free_idx);
        try std.testing.expectError(error.OutOfMemory, memory.add(&second));
        memory.remove(&first);
        try std.testing.expectEqual(@as(usize, FRAMES), memory.remaining_free);
    }
}
