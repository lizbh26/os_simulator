const std = @import("std");

const Self = @This();

io: std.Io,
dir: std.Io.Dir,

/// Borrows the directory; the caller keeps it open for the storage lifetime.
/// Use std.Io.Dir.cwd() to store files in the current folder.
pub fn init(io: std.Io, dir: std.Io.Dir) Self {
    return .{ .io = io, .dir = dir };
}

/// Creates or replaces a file in this folder.
pub fn write(self: Self, filename: []const u8, content: []const u8) !void {
    try validateFilename(filename);
    try self.dir.writeFile(
        self.io,
        .{
            .sub_path = filename,
            .data = content,
        },
    );
}

/// The caller owns the returned bytes and frees them with alloc.free().
pub fn read(self: Self, alloc: std.mem.Allocator, filename: []const u8) ![]u8 {
    try validateFilename(filename);
    return self.dir.readFileAlloc(self.io, filename, alloc, .limited(1024 * 1024));
}

/// Missing files are already clean; other deletion failures are reported.
pub fn remove(self: Self, filename: []const u8) !void {
    try validateFilename(filename);
    self.dir.deleteFile(self.io, filename) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
}

fn validateFilename(filename: []const u8) !void {
    if (filename.len == 0 or std.mem.eql(u8, filename, ".") or
        std.mem.eql(u8, filename, "..") or
        std.mem.indexOfAny(u8, filename, "/\\\x00") != null)
        return error.InvalidFilename;
}

test "write and read files in the same folder" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const storage = Self.init(std.testing.io, tmp.dir);
    try storage.write("sample.txt", "long original content");
    try storage.write("sample.txt", "new");
    const content = try storage.read(std.testing.allocator, "sample.txt");
    defer std.testing.allocator.free(content);
    try std.testing.expectEqualStrings("new", content);
    try std.testing.expectError(error.FileNotFound, storage.read(std.testing.allocator, "missing.txt"));
    try std.testing.expectError(error.InvalidFilename, storage.write("../outside.txt", ""));
}
