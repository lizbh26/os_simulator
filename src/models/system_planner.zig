const std = @import("std");

const Process = @import("process.zig");
const Queue = @import("queue.zig").Queue;
const Memory = @import("system_memory.zig");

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
finished_queue: Queue(Process),

memory: Memory,
this_process: Process,

total_ellapsed: i128,
current_quantum_ms: i128,

is_paused: bool,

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
