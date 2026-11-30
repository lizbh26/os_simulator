pub fn getColorCode(text: []const u8) u8 {
    var code: u8 = 0;
    for (text) |char| {
        code +%= char;
    }
    return 16 + code % 216;
}
