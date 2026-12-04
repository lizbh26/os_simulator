const std = @import("std");
const zeit = @import("zeit");

const models = @import("~").models;

const Self = @This();

alloc: std.mem.Allocator,
randomSource: std.Random.IoSource,

prev_tick: ?zeit.Instant,
phase: enum { input, simulation, overview, memory },

planner: models.SystemPlanner,
plannerBootstrap: models.SystemPlanner.BootstrappingContext,

storage: models.FileStorage,

pub fn init(self: *Self, alloc: std.mem.Allocator, io: std.Io) !void {
    self.* = .{
        .alloc = alloc,
        .randomSource = .{ .io = io },

        .prev_tick = null,
        .phase = .input,

        .planner = try .init(
            alloc,
            self.randomSource.interface(),
        ),
        .plannerBootstrap = .init(),

        .storage = .init(io, .cwd()),
    };
}
pub fn deinit(self: *Self) void {
    self.planner.deinit(self.storage);
}

pub fn tick(self: *Self, now: zeit.Instant) !void {
    if (self.prev_tick) |prev| {
        const delta_nano = now.timestamp - prev.timestamp;
        const delta_ms = zeit.instant(
            .{ .unix_nano = delta_nano },
            &zeit.utc,
        ).milliTimestamp();

        switch (self.phase) {
            .input => {
                if (self.plannerBootstrap.ready) {
                    try self.planner.bootstrap(self.plannerBootstrap);
                    self.phase = .simulation;
                }
            },
            .simulation => {
                try self.planner.tick(delta_ms);
                if (self.planner.isComplete()) {
                    self.phase = .overview;
                }
            },
            .overview, .memory => {},
        }
    }

    self.prev_tick = now;
}
