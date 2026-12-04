const std = @import("std");
const Allocator = std.mem.Allocator;

const vaxis = @import("vaxis");
const Window = vaxis.Window;

const models = @import("~").models;
const usize_to = @import("~").utils.usize_to;
const time = @import("~").utils.time;

pub const Context = @import("../sim_context.zig");

const ProcessCard = @import("components/process_card.zig");
const Label = @import("../../components/label.zig");

const Self = @This();

alloc: Allocator,
ctx: Context,

current_title: Label,
current_quantum: Label,

ready_title: Label,
blocked_title: Label,

cards: []ProcessCard,

scroll_offset: usize = 0,

pub fn init(alloc: Allocator, ctx: Context) Self {
    return .{
        .alloc = alloc,
        .ctx = ctx,

        .ready_title = .init(alloc),
        .blocked_title = .init(alloc),

        .current_title = .init(alloc),
        .current_quantum = .init(alloc),

        .cards = &.{},
    };
}
pub fn deinit(self: *Self) void {
    self.ready_title.deinit();
    self.blocked_title.deinit();

    self.current_title.deinit();
    self.current_quantum.deinit();

    for (self.cards) |*card| {
        card.deinit();
    }
    self.alloc.free(self.cards);
}

pub fn scroll(self: *Self, direction: i2) void {
    const available_cards = self.ctx.planner.ready_queue.len + self.ctx.planner.blocked_queue.len;
    if (available_cards == 0) {
        self.scroll_offset = 0;
        return;
    }
    self.scroll_offset = @min(self.scroll_offset, available_cards - 1);

    if (direction == 1 and self.scroll_offset < available_cards - 1) self.scroll_offset += 1;
    if (direction == -1 and self.scroll_offset > 0) self.scroll_offset -= 1;
}

pub fn draw(self: *Self, win: Window) !void {
    if (win.width == 0 or win.height == 0) return;
    self.scroll(0);
    try self.ensureSufficientCards(win.height);
    for (self.cards) |*card| card.process = null;
    try self.updateExecutingCard();
    const card_offset = try self.updateReadyCards();
    try self.updateBlockedCards(card_offset);
    self.drawCards(win);
}
fn updateExecutingCard(self: *Self) !void {
    const titleMsg: []const u8 = if (self.ctx.isComplete())
        "Sin procesos a ejecutar"
    else
        try self.alloc.print("Proceso en ejecución: {s}", .{
            self.ctx.planner.getCurrentProcess().id,
        });
    try self.current_title.changeText(titleMsg);

    if (self.ctx.planner.current_process != null) {
        const currentQuantumTime = try time.time_to_string(
            self.alloc,
            time.milliseconds_to_time(self.ctx.planner.current_quantum_ms),
        );
        const currentQuantumMsg = try self.alloc.print("Tiempo del quantum: {s}", .{currentQuantumTime});
        try self.current_quantum.changeText(currentQuantumMsg);
    } else {
        try self.current_quantum.changeText("");
    }

    if (!self.ctx.isComplete()) {
        try self.cards[0].updateWithProcess(
            self.ctx.planner.getCurrentProcess(),
            .executing,
        );
    } else {
        self.cards[0].process = null;
    }
}
fn updateReadyCards(self: *Self) !usize {
    const queue = self.ctx.planner.ready_queue;

    const plural_S = if (queue.len == 1) "" else "s";
    const msg: []const u8 = if (queue.len == 0)
        "Sin procesos listos"
    else
        try self.alloc.print(
            "{d} proceso{s} listo{s} en cola",
            .{ queue.len, plural_S, plural_S },
        );
    try self.ready_title.changeText(msg);

    var i: usize = 1;
    const start = @min(self.scroll_offset, queue.len);
    const count = @min(queue.len - start, self.cards.len - i);
    for (start..start + count) |queue_idx| {
        const p = try queue.get(queue_idx);
        try self.cards[i].updateWithProcess(p, .ready);
        i += 1;
    }
    return i;
}
fn updateBlockedCards(self: *Self, card_offset: usize) !void {
    const queue = self.ctx.planner.blocked_queue;

    const plural_S = if (queue.len == 1) "" else "s";
    const msg: []const u8 = if (queue.len == 0)
        "Sin procesos bloqueados"
    else
        try self.alloc.print(
            "{d} proceso{s} bloqueado{s}",
            .{ queue.len, plural_S, plural_S },
        );
    try self.blocked_title.changeText(msg);

    const ready_queue_len = self.ctx.planner.ready_queue.len;
    var process_offset: usize = 0;
    if (self.scroll_offset >= ready_queue_len) process_offset = self.scroll_offset - ready_queue_len;

    const start = @min(process_offset, queue.len);
    const count = @min(queue.len - start, self.cards.len - card_offset);
    for (start..start + count, card_offset..) |queue_idx, card_idx| {
        const bp = try queue.get(queue_idx);
        try self.cards[card_idx].updateWithBlockedProcess(bp);
    }
}
fn drawCards(self: *Self, win: Window) void {
    var y_off: u16 = 0;
    var card_idx: usize = 0;

    drawLabel(win, &self.current_title, &y_off);
    drawLabel(win, &self.current_quantum, &y_off);
    if (self.shouldDrawStageCard(card_idx, .executing)) {
        self.drawCard(win, &card_idx, &y_off);
    } else {
        card_idx += 1;
    }
    y_off = @min(win.height, y_off +| 1);

    drawLabel(win, &self.ready_title, &y_off);
    if (self.shouldDrawStageCard(card_idx, .ready)) {
        while (self.shouldDrawStageCard(card_idx, .ready)) {
            self.drawCard(win, &card_idx, &y_off);
        }
    }
    y_off = @min(win.height, y_off +| 1);

    drawLabel(win, &self.blocked_title, &y_off);
    if (self.shouldDrawStageCard(card_idx, .blocked)) {
        while (self.shouldDrawStageCard(card_idx, .blocked)) {
            self.drawCard(win, &card_idx, &y_off);
        }
    }
}
fn drawLabel(win: Window, lbl: *Label, y_off: *u16) void {
    if (lbl.isEmpty() or y_off.* >= win.height) return;
    const titleChild = win.child(.{
        .y_off = y_off.*,
        .height = 1,
    });
    lbl.drawCentered(titleChild);
    y_off.* += 1;
}
fn shouldDrawStageCard(
    self: Self,
    card_idx: usize,
    stage: models.Process.ProcessStage,
) bool {
    if (card_idx >= self.cards.len) return false;
    const card = &self.cards[card_idx];
    return card.process != null and card.stage == stage;
}
fn drawCard(self: *Self, win: Window, card_idx: *usize, y_off: *u16) void {
    const card = &self.cards[card_idx.*];
    defer card_idx.* += 1;
    if (y_off.* >= win.height) return;
    const height = @min(card.getHeight(), win.height - y_off.*);
    const child = win.child(.{
        .x_off = @divTrunc(win.width - ProcessCard.getWidth(win), 2),
        .y_off = y_off.*,
        .width = ProcessCard.getWidth(win),
        .height = height,
    });
    card.draw(child);
    y_off.* += height;
}

fn ensureSufficientCards(self: *Self, height: u16) !void {
    const maxCardsInWindow = 1 + @divCeil(height, ProcessCard.getStageHeight(.ready));
    if (self.cards.len >= maxCardsInWindow) return;

    const cards = try self.alloc.alloc(ProcessCard, maxCardsInWindow);
    for (cards) |*card| card.* = .init(self.alloc);
    for (self.cards) |*card| card.deinit();
    self.alloc.free(self.cards);
    self.cards = cards;
}

test "queue indices remain independent of card slots and scrolling" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    var random = std.Random.DefaultPrng.init(0);
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const storage = models.FileStorage.init(std.testing.io, tmp.dir);
    var planner = try models.SystemPlanner.init(alloc, random.random());
    defer planner.deinit(storage);
    var panel = Self.init(alloc, .{ .planner = &planner });
    defer panel.deinit();
    try panel.ensureSufficientCards(20);

    var ready = models.Process.empty;
    var blocked_process = models.Process.empty;
    var blocked: models.Process.BlockedProcess = .{ .p = &blocked_process, .ellapsed_ms = 0 };
    try planner.ready_queue.enqueue(&ready);
    try planner.blocked_queue.enqueue(&blocked);
    try panel.updateExecutingCard();
    var offset = try panel.updateReadyCards();
    try panel.updateBlockedCards(offset);
    try std.testing.expect(panel.cards[0].process == null);
    try std.testing.expect(panel.cards[1].process == &ready);
    try std.testing.expect(panel.cards[2].process == &blocked_process);

    panel.scroll(1);
    for (panel.cards) |*card| card.process = null;
    offset = try panel.updateReadyCards();
    try panel.updateBlockedCards(offset);
    try std.testing.expectEqual(@as(usize, 1), offset);
    try std.testing.expect(panel.cards[1].process == &blocked_process);
    try std.testing.expect(panel.cards[2].process == null);

    // An outdated viewport is clamped before its next update.
    panel.scroll_offset = 100;
    panel.scroll(0);
    try std.testing.expectEqual(@as(usize, 1), panel.scroll_offset);
    try panel.ensureSufficientCards(0);
}
