const std = @import("std");
const Allocator = std.mem.Allocator;

const vaxis = @import("vaxis");
const Window = vaxis.Window;

const Label = @import("../../../components/label.zig");

const Process = @import("~").models.Process;
const getColorCode = @import("../../utils.zig").getColorCode;

const MAX_CARD_WIDTH = 50;
const PADDING_X_INNER = 2;

const Self = @This();

alloc: Allocator,

process: ?*const Process,
stage: Process.ProcessStage = .new,

idLabel: Label,
opLabel: Label,
timeLabel: Label,

pub fn init(alloc: Allocator) Self {
    return .{
        .alloc = alloc,
        .process = null,
        .idLabel = .init(alloc),
        .opLabel = .init(alloc),
        .timeLabel = .init(alloc),
    };
}
pub fn deinit(self: *Self) void {
    self.idLabel.deinit();
    self.opLabel.deinit();
    self.timeLabel.deinit();
}

pub fn updateWithProcess(
    self: *Self,
    process: *const Process,
    stage: Process.ProcessStage,
) !void {
    self.process = process;
    self.stage = stage;

    try self.idLabel.changeText(try self.alloc.print("ID: {s}", .{process.id}));
    if (shouldDrawOp(stage)) {
        const op =
            try process.operation.toString(
                self.alloc,
                stage == .finalized,
            );
        try self.opLabel.changeText(
            try std.mem.concat(
                self.alloc,
                u8,
                &.{ "OP: ", op },
            ),
        );
    }

    if (shouldDrawTime(stage)) {
        const time_estimated = @divTrunc(process.estimated_time_ms, 1000);
        const time_taken = @divTrunc(process.service_time_ms, 1000);
        const time_remaining = time_estimated - time_taken;

        try self.timeLabel.changeText(
            try self.alloc.print(
                "TME: {d}  TT: {d}  TR: {d}",
                .{ time_estimated, time_taken, time_remaining },
            ),
        );
    }
}

pub fn updateWithBlockedProcess(self: *Self, bp: *Process.BlockedProcess) !void {
    self.process = bp.p;
    self.stage = .blocked;

    try self.idLabel.changeText(
        try self.alloc.print(
            "ID: {s}",
            .{bp.p.id},
        ),
    );
    const time_taken = @divTrunc(bp.ellapsed_ms, 1000);
    try self.timeLabel.changeText(
        try self.alloc.print(
            "Tiempo bloqueado: {d}",
            .{time_taken},
        ),
    );
}

pub fn getWidth(win: Window) u16 {
    return @min(win.width, MAX_CARD_WIDTH);
}
pub fn getHeight(self: Self) u16 {
    return getStageHeight(self.stage);
}
pub fn getStageHeight(stage: Process.ProcessStage) u16 {
    var y: u16 = 2;
    if (shouldDrawOp(stage)) y += 1;
    if (shouldDrawTime(stage)) y += 1;
    return y;
}
fn shouldDrawOp(stage: Process.ProcessStage) bool {
    return stage == .executing or stage == .finalized;
}
fn shouldDrawTime(stage: Process.ProcessStage) bool {
    return stage != .new and stage != .finalized;
}

pub fn draw(self: *Self, win: Window) void {
    const process = self.process orelse return;
    if (win.width <= PADDING_X_INNER or win.height == 0) return;
    const style: vaxis.Style = .{ .fg = .{ .index = getColorCode(process.id) } };
    self.idLabel.updateStyle(style);
    self.opLabel.updateStyle(style);
    self.timeLabel.updateStyle(style);

    const container = win.child(.{
        .x_off = 0,
        .y_off = 0,
        .width = Self.getWidth(win),
        .height = @min(win.height, self.getHeight()),
    });

    // Keep the final row empty to separate adjacent cards.
    for (0..@min(container.height, self.getHeight() - 1)) |row| {
        container.writeCell(0, @intCast(row), .{
            .char = .{ .grapheme = "█", .width = 1 },
            .style = style,
        });
    }

    const idLabelWidth = container.width - PADDING_X_INNER;
    const idChild = container.child(.{
        .x_off = PADDING_X_INNER,
        .y_off = 0,
        .width = idLabelWidth,
        .height = 1,
    });
    self.idLabel.draw(idChild);

    var y_off: i17 = 1;
    if (shouldDrawOp(self.stage)) {
        const child = container.child(.{
            .x_off = PADDING_X_INNER,
            .y_off = y_off,
            .width = container.width - PADDING_X_INNER,
            .height = 1,
        });
        self.opLabel.draw(child);
        y_off += 1;
    }
    if (shouldDrawTime(self.stage)) {
        const child = container.child(.{
            .x_off = PADDING_X_INNER,
            .y_off = y_off,
            .width = container.width - PADDING_X_INNER,
            .height = 1,
        });
        self.timeLabel.draw(child);
    }
}
