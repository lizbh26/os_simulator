//! By convention, root.zig is the root source file when making a package.

pub const models = @import("models/index.zig");
pub const utils = @import("utils/index.zig");

test {
    _ = @import("models/system_memory.zig");
    _ = @import("models/system_planner.zig");
}
