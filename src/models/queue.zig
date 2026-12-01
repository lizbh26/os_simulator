const std = @import("std");

pub fn Queue(comptime T: type) type {
    return struct {
        const Self = @This();

        arena: std.heap.ArenaAllocator,
        header: *UndirectedNode(T),
        len: usize,

        pub fn init(extern_alloc: std.mem.Allocator) !Self {
            var arena = std.heap.ArenaAllocator.init(extern_alloc);

            const header = try arena.allocator().create(UndirectedNode(T));
            header.init(null);

            return Self{
                .arena = arena,
                .header = header,
                .len = 0,
            };
        }
        pub fn deinit(self: Self) void {
            self.arena.deinit();
        }

        pub fn isEmpty(self: Self) bool {
            return self.header.next == self.header;
        }
        pub fn get(self: Self, i: usize) !*T {
            var curr = self.header;
            for (0..i + 1) |_| {
                curr = curr.next;
                if (curr == self.header) return error.OverFlow;
            }
            return curr.data.?;
        }

        pub fn enqueue(self: *Self, item: *T) !void {
            const new = try self.arena.allocator().create(UndirectedNode(T));
            new.init(item);

            self.header.prev.next = new;
            new.prev = self.header.prev;

            new.next = self.header;
            self.header.prev = new;

            self.len += 1;
        }
        pub fn dequeue(self: *Self) !*T {
            if (self.isEmpty()) return error.UnderFlow;

            const node = self.header.next;
            const p = node.data orelse return error.InvalidIndex;
            self.header.next = node.next;
            self.header.next.prev = self.header;
            self.arena.allocator().destroy(node);

            self.len -= 1;

            return p;
        }
        /// Removes the tail, including rollback of an appended item.
        pub fn dequeueLast(self: *Self) !*T {
            if (self.isEmpty()) return error.UnderFlow;
            const node = self.header.prev;
            const p = node.data orelse return error.InvalidIndex;
            self.header.prev = node.prev;
            self.header.prev.next = self.header;
            self.arena.allocator().destroy(node);
            self.len -= 1;
            return p;
        }
        pub fn peek(self: Self) !*T {
            if (self.isEmpty()) return error.UnderFlow;
            return self.header.next.data.?;
        }
    };
}

fn UndirectedNode(comptime T: type) type {
    return struct {
        const Self = @This();

        prev: *Self,
        next: *Self,
        data: ?*T,

        pub fn init(self: *Self, data: ?*T) void {
            self.next = self;
            self.prev = self;
            self.data = data;
        }
    };
}

test "tail rollback preserves the queue head and empty state" {
    var queue = try Queue(u8).init(std.testing.allocator);
    defer queue.deinit();
    var first: u8 = 1;
    var last: u8 = 2;
    try queue.enqueue(&first);
    try queue.enqueue(&last);
    try std.testing.expect((try queue.dequeueLast()) == &last);
    try std.testing.expect((try queue.peek()) == &first);
    try std.testing.expectEqual(@as(usize, 1), queue.len);
    try std.testing.expect((try queue.dequeueLast()) == &first);
    try std.testing.expect(queue.isEmpty());
    try std.testing.expectError(error.UnderFlow, queue.dequeueLast());
    try queue.enqueue(&last);
    try std.testing.expect((try queue.dequeue()) == &last);
}
