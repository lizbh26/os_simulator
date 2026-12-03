const std = @import("std");

const Operation = @import("operation.zig");
const FileStorage = @import("file_storage.zig");

const Self = @This();

id: []const u8 = "NULO",
operation: Operation = .empty,

size: u16 = 0,
estimated_time_ms: i128 = 1,

service_time_ms: i128 = 0, // Tiempo de servicio
arrival_time_ms: i128 = 0, // Tiempo de llegada
response_time_ms: ?i128 = null, // Tiempo de respuesta
finalization_time_ms: i128 = 0, // Tiempo de finalizacion

pub const empty: Self = .{};
pub fn init(random: std.Random) !Self {
    return .{
        .operation = .init(random),
        .estimated_time_ms = random.intRangeAtMost(i128, 5, 20) * 1000,
        .size = random.intRangeAtMost(u16, 6, 30),
    };
}
pub fn deinit(self: Self, alloc: std.mem.Allocator) void {
    alloc.free(self.id);
}

pub fn isDone(self: Self) bool {
    return self.estimated_time_ms <= self.service_time_ms;
}

// Tiempo de retorno
pub fn getReturnTimeMs(self: Self) !i128 {
    if (self.finalization_time_ms <= self.arrival_time_ms) return error.InvalidAccess;
    return self.finalization_time_ms - self.arrival_time_ms;
}

// Tiempo de espera
pub fn getWaitTimeMs(self: Self, total_ellapsed_ms: i128) i128 {
    const end = if (self.finalization_time_ms < 0) total_ellapsed_ms else self.finalization_time_ms;
    return @max(end - self.service_time_ms - self.arrival_time_ms, 0);
}

const BLOCKED_TIME_MS = 8000;
pub const SuspendedProcess = struct {
    id: []const u8,
    size: u16,

    /// Deletes the saved process and frees its owned ID.
    /// On failure, retains the ID so the suspended record can be retried.
    pub fn deinit(self: *SuspendedProcess, storage: FileStorage, alloc: std.mem.Allocator) !void {
        const filename = try alloc.print("process-{s}.txt", .{self.id});
        defer alloc.free(filename);
        try storage.remove(filename);
        alloc.free(self.id);
    }
};

pub const BlockedProcess = struct {
    const BLOCKED_TIME_MS = 8000;

    p: *Self,
    ellapsed_ms: i128,

    pub fn init(p: *Self) BlockedProcess {
        return .{
            .p = p,
            .ellapsed_ms = 0,
        };
    }
    pub fn deinit(self: *BlockedProcess, alloc: std.mem.Allocator) void {
        self.p.deinit(alloc);
        alloc.destroy(self.p);
    }

    pub fn isDone(self: *const BlockedProcess) bool {
        return self.ellapsed_ms > BLOCKED_TIME_MS;
    }
};

pub const ProcessStage = enum { new, ready, blocked, executing, finalized };
pub fn processStageToString(s: ProcessStage) []const u8 {
    switch (s) {
        .new => return "NUEVO",
        .ready => return "LISTO",
        .blocked => return "BLOQUEADO",
        .executing => return "EJECUTANDO",
        .finalized => return "FINALIZADO",
    }
}

/// One value per line: ID, a, b, operand, result, size, estimated time,
/// service time, arrival time, response time, finalization time.
/// Optional values use "null"; all times are milliseconds.
pub fn writeToFile(self: Self, storage: FileStorage, alloc: std.mem.Allocator, filename: []const u8) !void {
    if (std.mem.indexOfAny(u8, self.id, "\r\n") != null) return error.InvalidProcessFile;
    const content = try alloc.print(
        "{s}\n{d}\n{d}\n{s}\n{?d}\n{d}\n{d}\n{d}\n{d}\n{?d}\n{d}\n",
        .{ self.id, self.operation.a, self.operation.b, @tagName(self.operation.operand), self.operation.result, self.size, self.estimated_time_ms, self.service_time_ms, self.arrival_time_ms, self.response_time_ms, self.finalization_time_ms },
    );
    defer alloc.free(content);
    try storage.write(filename, content);
}

pub const LoadedProcess = struct {
    value: Self,
    alloc: std.mem.Allocator,
    content: []u8,

    /// Frees the file buffer, including the process ID stored inside it.
    pub fn deinit(self: LoadedProcess) void {
        self.alloc.free(self.content);
    }
};

/// Access result.value and call result.deinit() when done.
pub fn readFromFile(storage: FileStorage, alloc: std.mem.Allocator, filename: []const u8) !LoadedProcess {
    const content = try storage.read(alloc, filename);
    errdefer alloc.free(content);
    var lines = std.mem.splitScalar(u8, content, '\n');
    var fields: [11][]const u8 = undefined;
    for (&fields) |*field| {
        field.* = std.mem.trimEnd(u8, lines.next() orelse return error.InvalidProcessFile, "\r");
    }
    // Accept a final newline, but reject additional records or fields.
    if (lines.next()) |extra| {
        if (extra.len != 0 or lines.next() != null) return error.InvalidProcessFile;
    }
    return .{
        .alloc = alloc,
        .content = content,
        .value = .{
            .id = fields[0],
            .operation = .{
                .a = try parseNumber(i32, fields[1]),
                .b = try parseNumber(i32, fields[2]),
                .operand = std.meta.stringToEnum(Operation.Operand, fields[3]) orelse return error.InvalidProcessFile,
                .result = if (std.mem.eql(u8, fields[4], "null")) null else try parseNumber(f32, fields[4]),
            },
            .size = try parseNumber(u16, fields[5]),
            .estimated_time_ms = try parseNumber(i128, fields[6]),
            .service_time_ms = try parseNumber(i128, fields[7]),
            .arrival_time_ms = try parseNumber(i128, fields[8]),
            .response_time_ms = if (std.mem.eql(u8, fields[9], "null")) null else try parseNumber(i128, fields[9]),
            .finalization_time_ms = try parseNumber(i128, fields[10]),
        },
    };
}

fn parseNumber(comptime T: type, text: []const u8) !T {
    return switch (@typeInfo(T)) {
        .float => std.fmt.parseFloat(T, text) catch return error.InvalidProcessFile,
        .int => std.fmt.parseInt(T, text, 10) catch return error.InvalidProcessFile,
        else => unreachable,
    };
}

test "process file round trip preserves all fields" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const storage = FileStorage.init(std.testing.io, tmp.dir);
    const process: Self = .{
        .id = "process-ñ",
        .operation = .{ .a = -7, .b = 2, .operand = .division, .result = -3.5 },
        .size = 17,
        .estimated_time_ms = 15000,
        .service_time_ms = 7000,
        .arrival_time_ms = 123456789012345678901234567890,
        .response_time_ms = 250,
        .finalization_time_ms = 20000,
    };
    try process.writeToFile(storage, std.testing.allocator, "process.txt");
    const loaded = try Self.readFromFile(storage, std.testing.allocator, "process.txt");
    defer loaded.deinit();
    try std.testing.expectEqualDeep(process, loaded.value);

    try Self.empty.writeToFile(storage, std.testing.allocator, "process.txt");
    const empty_loaded = try Self.readFromFile(storage, std.testing.allocator, "process.txt");
    defer empty_loaded.deinit();
    try std.testing.expectEqualDeep(Self.empty, empty_loaded.value);
    try storage.write("manual.txt", "manual\r\n-7\r\n2\r\ndivision\r\n-3.5\r\n17\r\n15000\r\n7000\r\n100\r\nnull\r\n20000");
    const manual = try Self.readFromFile(storage, std.testing.allocator, "manual.txt");
    defer manual.deinit();
    try std.testing.expectEqualStrings("manual", manual.value.id);
    try std.testing.expectEqual(@as(?f32, -3.5), manual.value.operation.result);
    try std.testing.expect(manual.value.response_time_ms == null);
    try storage.write("extra.txt", "id\n0\n0\nsum\nnull\n0\n1\n0\n0\nnull\n0\nextra\n");
    try std.testing.expectError(error.InvalidProcessFile, Self.readFromFile(storage, std.testing.allocator, "extra.txt"));
    try storage.write("invalid.txt", "{");
    try std.testing.expectError(error.InvalidProcessFile, Self.readFromFile(storage, std.testing.allocator, "invalid.txt"));
}
