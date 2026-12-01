const std = @import("std");

const Process = @import("process.zig");
const Queue = @import("queue.zig").Queue;
const Memory = @import("system_memory.zig");
const FileStorage = @import("file_storage.zig");

const Self = @This();

pub const BootstrappingContext = struct {
    ready: bool,
    process_count: usize,
    quantum: usize,

    pub fn init() BootstrappingContext {
        return .{
            .ready = false,
            .process_count = 0,
            .quantum = 0,
        };
    }
};

alloc: std.mem.Allocator,
random: std.Random,

process_count: usize,
quantum: usize,

new_queue: Queue(Process),
ready_queue: Queue(Process),
current_process: ?*Process,
blocked_queue: Queue(Process.BlockedProcess),
suspended_queue: Queue(Process.SuspendedProcess),
finished_queue: Queue(Process),

memory: Memory,
this_process: Process,

total_ellapsed: i128,
current_quantum_ms: i128,

is_paused: bool,
file_storage: ?FileStorage = null,

pub fn init(
    alloc: std.mem.Allocator,
    random: std.Random,
) !Self {
    return .{
        .alloc = alloc,
        .random = random,

        .process_count = 0,
        .quantum = 0,

        .new_queue = try .init(alloc),
        .ready_queue = try .init(alloc),
        .current_process = null,
        .blocked_queue = try .init(alloc),
        .suspended_queue = try .init(alloc),
        .finished_queue = try .init(alloc),

        .memory = .init(),
        .this_process = Process.empty,

        .total_ellapsed = 0,
        .current_quantum_ms = 0,

        .is_paused = false,
    };
}
pub fn deinit(self: *Self) void {
    self.new_queue.deinit();
    self.ready_queue.deinit();
    self.blocked_queue.deinit();
    while (self.suspended_queue.dequeue() catch null) |suspended| {
        if (self.file_storage) |storage| {
            suspended.deinit(storage, self.alloc) catch |err| {
                std.log.err("No se pudo eliminar el archivo del proceso {s}: {s}", .{ suspended.id, @errorName(err) });
                self.alloc.free(suspended.id);
            };
        } else self.alloc.free(suspended.id);
        self.alloc.destroy(suspended);
    }
    self.suspended_queue.deinit();
    self.finished_queue.deinit();
}

pub fn bootstrap(self: *Self, ctx: BootstrappingContext) !void {
    self.this_process.id = "OS";
    self.this_process.size = 5;
    try self.memory.add(&self.this_process);

    for (0..ctx.process_count) |_| {
        try self.createProcess();
    }
    self.quantum = ctx.quantum;

    self.dispatchReadyProcess();
}
pub fn createProcess(self: *Self) !void {
    const p = try self.alloc.create(Process);
    p.* = .empty;

    self.process_count += 1;
    p.id = try self.alloc.print("{d}", .{self.process_count});
    try p.seed(self.random);

    try self.new_queue.enqueue(p);
    try self.admitNewProcess();
}

pub fn tick(self: *Self, delta_ms: i128) !void {
    if (self.isComplete() or self.is_paused) return;

    self.total_ellapsed += delta_ms;

    try self.tickBlockedProcesses(delta_ms);
    try self.tickCurrentQuantum(delta_ms);
    try self.executeCurrentProcess(delta_ms);
}
pub fn pause(self: *Self) void {
    self.is_paused = true;
}
pub fn unpause(self: *Self) void {
    self.is_paused = false;
}

fn tickBlockedProcesses(self: *Self, delta_ms: i128) !void {
    for (0..self.blocked_queue.len) |i| {
        const bp = self.blocked_queue.get(i) catch unreachable;
        bp.ellapsed_ms += delta_ms;
    }
    const top = self.blocked_queue.peek() catch return;
    if (top.isDone())
        try self.unblockProcess(top);
}
fn tickCurrentQuantum(self: *Self, delta_ms: i128) !void {
    if (self.current_process == null) return;
    self.current_quantum_ms += delta_ms;
    if (self.current_quantum_ms > self.quantum * 1000) {
        try self.timeoutCurrentProcess();
    }
}
fn executeCurrentProcess(self: *Self, delta_ms: i128) !void {
    self.dispatchReadyProcess();
    const p = self.current_process orelse return;

    if (p.response_time_ms == null)
        p.response_time_ms = self.total_ellapsed - p.arrival_time_ms
    else
        p.service_time_ms += delta_ms;

    if (p.isDone()) {
        self.current_process.?.operation.calculate();
        try self.releaseDispatchAndAdmit();
    }
}
pub fn failCurrentProcess(self: *Self) !void {
    try self.releaseDispatchAndAdmit();
}
fn releaseDispatchAndAdmit(self: *Self) !void {
    try self.releaseCurrentProcess();
    self.dispatchReadyProcess();
    try self.admitNewProcess();
}

// NEW -> READY
fn admitNewProcess(self: *Self) !void {
    const p = self.new_queue.peek() catch return;
    self.memory.add(p) catch return;
    try self.ready_queue.enqueue(p);
    p.arrival_time_ms = self.total_ellapsed;
    _ = self.new_queue.dequeue() catch unreachable;
}
// READY -> RUNNING
fn dispatchReadyProcess(self: *Self) void {
    if (self.current_process != null) return;
    self.current_process = self.ready_queue.dequeue() catch null;
    self.current_quantum_ms = 0;
}
// RUNNING -> READY
fn timeoutCurrentProcess(self: *Self) !void {
    const p = self.current_process orelse return;
    try self.ready_queue.enqueue(p);
    self.current_process = null;
}
// RUNNING -> BLOCKED
pub fn blockCurrentProcess(self: *Self) !void {
    const p = self.current_process orelse return;

    const blocked = try self.alloc.create(Process.BlockedProcess);
    blocked.init(p);
    try self.blocked_queue.enqueue(blocked);

    self.current_process = null;
}
// BLOCKED -> READY
fn unblockProcess(self: *Self, bp: *Process.BlockedProcess) !void {
    try self.ready_queue.enqueue(bp.p);
    _ = self.blocked_queue.dequeue() catch unreachable;
    self.alloc.destroy(bp);
}

// BLOCKED -> SUSPENDED: persist the process before releasing its frames.
pub fn suspendBlockedProcess(self: *Self, storage: FileStorage) !void {
    const blocked = self.blocked_queue.peek() catch return;
    const p = blocked.p;
    const suspended = try self.alloc.create(Process.SuspendedProcess);
    errdefer self.alloc.destroy(suspended);
    suspended.* = .{ .id = try self.alloc.dupe(u8, p.id), .size = p.size };
    errdefer self.alloc.free(suspended.id);
    const filename = try self.alloc.print("process-{s}.txt", .{p.id});
    defer self.alloc.free(filename);
    self.file_storage = storage;
    try p.writeToFile(storage, self.alloc, filename);
    errdefer storage.remove(filename) catch {};
    try self.suspended_queue.enqueue(suspended);

    _ = self.blocked_queue.dequeue() catch unreachable;
    self.memory.remove(p);
    self.alloc.destroy(blocked);
    self.alloc.free(p.id);
    self.alloc.destroy(p);
}

// SUSPENDED -> READY: only the head is eligible, and it joins the ready tail.
pub fn resumeSuspendedProcess(self: *Self, storage: FileStorage) !void {
    const suspended = self.suspended_queue.peek() catch return;
    if (self.memory.remaining_free < @divCeil(suspended.size, Memory.FRAME_SIZE)) return;
    const filename = try self.alloc.print("process-{s}.txt", .{suspended.id});
    defer self.alloc.free(filename);
    const loaded = try Process.readFromFile(storage, self.alloc, filename);
    defer loaded.deinit();
    if (!std.mem.eql(u8, loaded.value.id, suspended.id) or loaded.value.size != suspended.size)
        return error.InvalidProcessFile;

    const p = try self.alloc.create(Process);
    errdefer self.alloc.destroy(p);
    p.* = loaded.value;
    p.id = try self.alloc.dupe(u8, loaded.value.id);
    errdefer self.alloc.free(p.id);
    try self.memory.add(p);
    errdefer self.memory.remove(p);
    try self.ready_queue.enqueue(p);
    errdefer _ = self.ready_queue.dequeueLast() catch unreachable;
    try suspended.deinit(storage, self.alloc);

    _ = self.suspended_queue.dequeue() catch unreachable;
    self.alloc.destroy(suspended);
}

// RUNNING -> DONE
fn releaseCurrentProcess(self: *Self) !void {
    const p = self.current_process orelse return;
    p.finalization_time_ms = self.total_ellapsed;
    try self.finished_queue.enqueue(p);
    self.memory.remove(p);
    self.current_process = null;
}

pub fn getCurrentProcess(self: Self) *const Process {
    return self.current_process orelse &Process.empty;
}
pub fn isComplete(self: Self) bool {
    return self.finished_queue.len == self.process_count;
}

test "suspend blocked head and restore at ready tail only with sufficient memory" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var random = std.Random.DefaultPrng.init(0);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var planner = try Self.init(arena.allocator(), random.random());
    defer planner.deinit();
    const storage = FileStorage.init(std.testing.io, tmp.dir);
    try planner.suspendBlockedProcess(storage);
    try planner.resumeSuspendedProcess(storage);

    try planner.createProcess();
    planner.dispatchReadyProcess();
    planner.current_process.?.service_time_ms = 1234;
    planner.current_process.?.response_time_ms = 42;
    const first_size = planner.current_process.?.size;
    const free_before = planner.memory.remaining_free;
    try planner.blockCurrentProcess();
    try planner.createProcess();
    planner.dispatchReadyProcess();
    try planner.blockCurrentProcess();
    const second = try planner.blocked_queue.get(1);
    const free_with_both = planner.memory.remaining_free;

    try planner.suspendBlockedProcess(storage);
    try std.testing.expectEqual(@as(usize, 1), planner.blocked_queue.len);
    try std.testing.expect((try planner.blocked_queue.peek()) == second);
    try std.testing.expectEqual(@as(usize, 1), planner.suspended_queue.len);
    try std.testing.expectEqualStrings("1", (try planner.suspended_queue.peek()).id);
    try std.testing.expectEqual(first_size, (try planner.suspended_queue.peek()).size);
    try std.testing.expectEqual(free_with_both + @divCeil(first_size, Memory.FRAME_SIZE), planner.memory.remaining_free);
    try std.testing.expect(!planner.isComplete());
    const saved = try Process.readFromFile(storage, std.testing.allocator, "process-1.txt");
    defer saved.deinit();
    try std.testing.expectEqual(@as(i128, 1234), saved.value.service_time_ms);

    try planner.createProcess();
    const ready_head = try planner.ready_queue.peek();
    var filler = Process.empty;
    filler.size = @intCast(planner.memory.remaining_free * Memory.FRAME_SIZE);
    try planner.memory.add(&filler);
    try planner.resumeSuspendedProcess(storage);
    try std.testing.expectEqual(@as(usize, 1), planner.suspended_queue.len);
    try std.testing.expectEqual(@as(usize, 1), planner.ready_queue.len);
    try std.testing.expectEqual(@as(usize, 0), planner.memory.remaining_free);
    planner.memory.remove(&filler);

    try planner.resumeSuspendedProcess(storage);
    try std.testing.expectEqual(@as(usize, 0), planner.suspended_queue.len);
    try std.testing.expectEqual(@as(usize, 2), planner.ready_queue.len);
    try std.testing.expect((try planner.ready_queue.peek()) == ready_head);
    const resumed = try planner.ready_queue.get(1);
    try std.testing.expectEqualStrings("1", resumed.id);
    try std.testing.expectEqual(first_size, resumed.size);
    try std.testing.expectEqual(@as(i128, 1234), resumed.service_time_ms);
    try std.testing.expectEqual(@as(?i128, 42), resumed.response_time_ms);
    try std.testing.expect(planner.memory.remaining_free < free_before);
}

test "failed suspension and restoration preserve queues and frames" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var random = std.Random.DefaultPrng.init(0);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var planner = try Self.init(arena.allocator(), random.random());
    defer planner.deinit();
    const storage = FileStorage.init(std.testing.io, tmp.dir);
    try planner.createProcess();
    planner.dispatchReadyProcess();
    try planner.blockCurrentProcess();
    const blocked = try planner.blocked_queue.peek();
    const free_before = planner.memory.remaining_free;
    try tmp.dir.createDir(std.testing.io, "process-1.txt", .default_dir);
    try std.testing.expectError(error.IsDir, planner.suspendBlockedProcess(storage));
    try std.testing.expect((try planner.blocked_queue.peek()) == blocked);
    try std.testing.expectEqual(@as(usize, 0), planner.suspended_queue.len);
    try std.testing.expectEqual(free_before, planner.memory.remaining_free);
    try tmp.dir.deleteDir(std.testing.io, "process-1.txt");
    try planner.suspendBlockedProcess(storage);
    const free_suspended = planner.memory.remaining_free;
    try storage.write("process-1.txt", "invalid");
    try std.testing.expectError(error.InvalidProcessFile, planner.resumeSuspendedProcess(storage));
    try std.testing.expectEqual(@as(usize, 1), planner.suspended_queue.len);
    try std.testing.expectEqual(@as(usize, 0), planner.ready_queue.len);
    try std.testing.expectEqual(free_suspended, planner.memory.remaining_free);
}

test "shutdown removes suspended and resumed files but preserves unrelated files" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const storage = FileStorage.init(std.testing.io, tmp.dir);
    try storage.write("keep.txt", "unrelated");
    var random = std.Random.DefaultPrng.init(0);
    {
        var planner = try Self.init(arena.allocator(), random.random());
        defer planner.deinit();
        try planner.createProcess();
        planner.dispatchReadyProcess();
        try planner.blockCurrentProcess();
        try planner.suspendBlockedProcess(storage);
        try planner.createProcess();
        planner.dispatchReadyProcess();
        try planner.blockCurrentProcess();
        try planner.suspendBlockedProcess(storage);
        try planner.resumeSuspendedProcess(storage);
        try std.testing.expectError(error.FileNotFound, storage.read(std.testing.allocator, "process-1.txt"));
    }
    try std.testing.expectError(error.FileNotFound, storage.read(std.testing.allocator, "process-1.txt"));
    try std.testing.expectError(error.FileNotFound, storage.read(std.testing.allocator, "process-2.txt"));
    const kept = try storage.read(std.testing.allocator, "keep.txt");
    defer std.testing.allocator.free(kept);
    try std.testing.expectEqualStrings("unrelated", kept);
}
