const std = @import("std");

const Operation = @import("operation.zig");

const Self = @This();

id: []const u8,
operation: Operation,

size: u16,
estimated_time_ms: i128,

service_time_ms: i128, // Tiempo de servicio
arrival_time_ms: i128, // Tiempo de llegada
response_time_ms: ?i128, // Tiempo de respuesta
finalization_time_ms: i128, // Tiempo de finalizacion

pub const empty: Self = .{
    .id = "NULO",
    .operation = .empty,

    .size = 0,
    .estimated_time_ms = 1,

    .service_time_ms = 0,
    .arrival_time_ms = 0,
    .response_time_ms = null,
    .finalization_time_ms = 0,
};

pub fn seed(
    self: *Self,
    random: std.Random,
) !void {
    self.operation = .init(random);
    self.estimated_time_ms = random.intRangeAtMost(i128, 5, 20) * 1000;
    self.size = random.intRangeAtMost(u16, 6, 30);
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
pub const BlockedProcess = struct {
    p: *Self,
    ellapsed_ms: i128,

    pub fn init(self: *BlockedProcess, p: *Self) void {
        self.p = p;
        self.ellapsed_ms = 0;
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
