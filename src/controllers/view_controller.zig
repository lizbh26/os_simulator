const std = @import("std");
const vaxis = @import("vaxis");

const ContextController = @import("context_controller.zig");
const Views = @import("../view/index.zig");

const Self = @This();

alloc: std.mem.Allocator,
ctx: *ContextController,

bootstrapperView: Views.BootstrapperView,
simulationView: Views.SimulationView,

pub fn init(alloc: std.mem.Allocator, ctx: *ContextController) !Self {
    return .{
        .alloc = alloc,
        .ctx = ctx,

        .bootstrapperView = try .init(alloc, .{ .bootstrapCtx = &ctx.plannerBootstrap }),
        .simulationView = try .init(alloc, .{ .planner = &ctx.planner }),
    };
}
pub fn deinit(self: *Self) void {
    self.bootstrapperView.deinit();
    self.simulationView.deinit();
}

pub fn handleInput(self: *Self, key: vaxis.Key) !void {
    if (key.matches(vaxis.Key.down, .{})) {
        self.handleScroll(1);
    } else if (key.matches(vaxis.Key.up, .{})) {
        self.handleScroll(-1);
    }

    switch (self.ctx.phase) {
        .input => try self.bootstrapperView.handleInput(key),
        .simulation => {
            if (try self.handleSimulationKeys(key)) return;
        },
        .overview, .memory => {
            if (self.ctx.planner.isComplete()) return;

            if (key.matches('c', .{})) {
                self.ctx.phase = .simulation;
                self.ctx.planner.is_paused = false;
            }
        },
    }
}
pub fn handleScroll(self: *Self, direction: i2) void {
    switch (self.ctx.phase) {
        .input => {},
        .simulation, .overview, .memory => self.simulationView.scroll(direction),
    }
}

fn handleSimulationKeys(self: *Self, key: vaxis.Key) !bool {
    var planner = &self.ctx.planner;
    if (planner.isComplete()) return true;

    if (key.matches('t', .{}) or key.matches('T', .{ .shift = true })) {
        self.ctx.phase = .memory;
        planner.is_paused = true;
        return true;
    }

    if (planner.is_paused) {
        if (key.matches('c', .{})) {
            planner.is_paused = false;
        } else return false;
    } else {
        if (key.matches('p', .{})) {
            planner.is_paused = true;
        } else if (key.matches('b', .{})) {
            self.ctx.phase = .overview;
            planner.is_paused = true;
        } else if (key.matches('e', .{})) {
            try planner.blockCurrentProcess();
        } else if (key.matches('w', .{})) {
            try planner.failCurrentProcess();
        } else if (key.matches('n', .{})) {
            try planner.createProcess();
        } else if (key.matches('s', .{})) {
            try planner.suspendBlockedProcess(self.ctx.storage);
        } else if (key.matches('r', .{})) {
            try planner.resumeSuspendedProcess(self.ctx.storage);
        } else return false;
    }
    return true;
}

pub fn draw(self: *Self, win: vaxis.Window) !void {
    try switch (self.ctx.phase) {
        .input => self.bootstrapperView.draw(win),
        .simulation => self.simulationView.draw(win, .panels),
        .overview => self.simulationView.draw(win, .overview),
        .memory => self.simulationView.draw(win, .memory),
    };
}
