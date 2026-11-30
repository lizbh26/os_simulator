const std = @import("std");

const vaxis = @import("vaxis");
const Window = vaxis.Window;

pub const Context = @import("../sim_context.zig");

const InMemoryProcessesPanel = @import("_in_memory_processes.zig");
const CompletedProcessesPanel = @import("_completed_processes.zig");
const MemoryOverview = @import("_memory_overview.zig");

const Self = @This();

inMemoryProcessesPanel: InMemoryProcessesPanel,
completedProcessesPanel: CompletedProcessesPanel,
memoryOverview: MemoryOverview,

pub fn init(alloc: std.mem.Allocator, ctx: Context) Self {
    return .{
        .inMemoryProcessesPanel = .init(alloc, ctx),
        .completedProcessesPanel = .init(alloc, ctx),
        .memoryOverview = .init(alloc, ctx),
    };
}
pub fn deinit(self: *Self) void {
    self.inMemoryProcessesPanel.deinit();
    self.completedProcessesPanel.deinit();
    self.memoryOverview.deinit();
}

pub fn handleInput(self: *Self, key: vaxis.Key) void {
    if (key.matches(vaxis.Key.down, .{})) {
        self.memoryOverview.scroll(1);
        self.inMemoryProcessesPanel.scroll(1);
        self.completedProcessesPanel.scroll(1);
    } else if (key.matches(vaxis.Key.up, .{})) {
        self.memoryOverview.scroll(-1);
        self.inMemoryProcessesPanel.scroll(-1);
        self.completedProcessesPanel.scroll(-1);
    }
}

pub fn draw(self: *Self, win: Window) !void {
    const panelWidth = @divFloor(win.width, 3);

    try self.memoryOverview.draw(win.child(.{
        .x_off = 2,
        .y_off = 1,
        .width = panelWidth - 4,
        .height = win.height,
    }));

    const borderContainer = win.child(.{
        .x_off = panelWidth,
        .width = panelWidth,
        .border = .{
            .glyphs = .single_square,
            .where = .{
                .other = .{ .left = true, .right = true },
            },
        },
    });
    const inMemoryProcessPanelChild = borderContainer.child(.{
        .x_off = 2,
        .y_off = 1,
        .width = panelWidth - 2,
        .height = win.height,
    });
    try self.inMemoryProcessesPanel.draw(inMemoryProcessPanelChild);

    const completedProcessesPanelChild = win.child(.{
        .x_off = panelWidth * 2 + 2,
        .y_off = 1,
        .width = panelWidth - 4,
        .height = win.height,
    });
    try self.completedProcessesPanel.draw(completedProcessesPanelChild);
}
