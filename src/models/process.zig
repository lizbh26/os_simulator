const std = @import("std");

const Operation = @import("operation.zig");
const FileStorage = @import("file_storage.zig");

const parseNumber = @import("../utils/index.zig").parse_number;

const Self = @This();

id: []const u8 = "NULO",
operation: Operation = .empty,

size: u16 = 0,
stage: ProcessStage = .new,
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

pub const ProcessStage = enum { new, ready, blocked, suspended, executing, finalized };
pub fn processStageToString(s: ProcessStage) []const u8 {
    switch (s) {
        .new => return "NUEVO",
        .ready => return "LISTO",
        .blocked => return "BLOQUEADO",
        .suspended => return "SUSPENDIDO",
        .executing => return "EJECUTANDO",
        .finalized => return "FINALIZADO",
    }
}

pub const SuspendedProcess = struct {
    id: []const u8,
    size: u16,

    /// Deletes the saved process and frees its owned ID.
    /// On failure, retains the ID so the suspended record can be retried.
    pub fn deinit(self: *SuspendedProcess, alloc: std.mem.Allocator, storage: FileStorage) !void {
        const filename = try getFilename(.{ .id = self.id }, alloc);
        defer alloc.free(filename);
        try storage.remove(filename);
        alloc.free(self.id);
    }
};

// Serialize to file with ordered fields delimited by newlines
pub fn toString(self: Self, alloc: std.mem.Allocator) ![]const u8 {
    const opStr = try self.operation.toString(alloc, true);
    defer alloc.free(opStr);
    return try alloc.print(
        "{s}\n{s}\n{d}\n{d}\n{d}\n{d}\n{?d}\n{d}\n{s}\n",
        .{
            self.id,
            opStr,
            self.size,
            self.estimated_time_ms,
            self.service_time_ms,
            self.arrival_time_ms,
            self.response_time_ms,
            self.finalization_time_ms,
            @tagName(self.stage),
        },
    );
}
pub fn writeToFile(
    self: Self,
    storage: FileStorage,
    alloc: std.mem.Allocator,
) ![]const u8 {
    if (std.mem.indexOfAny(u8, self.id, "\r\n") != null)
        return error.InvalidProcessFile;

    const filename = try self.getFilename(alloc);
    errdefer alloc.free(filename);

    const content = try self.toString(alloc);
    defer alloc.free(content);

    try storage.write(filename, content);
    return filename;
}

pub fn fromString(alloc: std.mem.Allocator, str: []const u8) !Self {
    var lines = std.mem.splitScalar(u8, str, '\n');
    var fields: [8][]const u8 = undefined;
    for (&fields) |*field| {
        field.* = std.mem.trimEnd(
            u8,
            lines.next() orelse return error.InvalidString,
            "\r",
        );
    }
    // Older saved processes have eight fields and no stage.
    var stage: ProcessStage = .new;
    if (lines.next()) |stage_line| {
        const value = std.mem.trimEnd(u8, stage_line, "\r");
        if (value.len > 0) {
            stage = std.meta.stringToEnum(ProcessStage, value) orelse return error.InvalidString;
        } else if (lines.next() != null) return error.InvalidString;
    }
    // Accept a final newline, but reject additional records or fields.
    if (lines.next()) |extra| {
        if (extra.len != 0 or lines.next() != null) return error.InvalidString;
    }
    return .{
        .stage = stage,
        .id = try alloc.dupe(u8, fields[0]),
        .operation = try Operation.fromString(fields[1]),
        .size = try parseNumber(u16, fields[2]),
        .estimated_time_ms = try parseNumber(i128, fields[3]),
        .service_time_ms = try parseNumber(i128, fields[4]),
        .arrival_time_ms = try parseNumber(i128, fields[5]),
        .response_time_ms = if (std.mem.eql(u8, fields[6], "null"))
            null
        else
            try parseNumber(i128, fields[6]),
        .finalization_time_ms = try parseNumber(i128, fields[7]),
    };
}
pub fn readFromFile(
    storage: FileStorage,
    alloc: std.mem.Allocator,
    id: []const u8,
) !Self {
    const filename = try getFilename(.{ .id = id }, alloc);
    defer alloc.free(filename);

    const content = try storage.read(alloc, filename);
    defer alloc.free(content);

    return fromString(alloc, content) catch error.InvalidProcessFile;
}

pub fn getFilename(self: Self, alloc: std.mem.Allocator) ![]const u8 {
    return try alloc.print("process-{s}", .{self.id});
}

test "process file round trip preserves all fields" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const storage = FileStorage.init(std.testing.io, tmp.dir);
    const process: Self = .{
        .id = "TEST",
        .stage = .suspended,
        .operation = .{
            .a = -7,
            .b = 2,
            .operand = .division,
            .result = -3.5,
        },
        .size = 17,
        .estimated_time_ms = 15000,
        .service_time_ms = 7000,
        .arrival_time_ms = 1234,
        .response_time_ms = 250,
        .finalization_time_ms = 20000,
    };
    const filename = try process.writeToFile(
        storage,
        alloc,
    );
    defer alloc.free(filename);

    const loaded = try Self.readFromFile(
        storage,
        alloc,
        process.id,
    );
    defer loaded.deinit(alloc);

    try std.testing.expectEqualDeep(process, loaded);
}
test "process read only accepts correct ammount of fields" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const storage = FileStorage.init(
        std.testing.io,
        tmp.dir,
    );
    try storage.write(
        "process-extra",
        "id\n0\n0\nsum\nnull\n0\n1\n0\n0\nnull\n0\nextra\n",
    );
    try std.testing.expectError(
        error.InvalidProcessFile,
        Self.readFromFile(
            storage,
            std.testing.allocator,
            "extra",
        ),
    );

    try storage.write("process-less", "{");
    try std.testing.expectError(
        error.InvalidProcessFile,
        Self.readFromFile(storage, std.testing.allocator, "less"),
    );
}
