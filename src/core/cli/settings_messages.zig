//! Messages about settings keys fx doesn't know or reads under an older name,
//! shared by `fx doctor` and `fx config`.

const std = @import("std");
const fmt_rt = @import("../shared/fmt_rt.zig");
const cli_flags = @import("cli_flags.zig");
const settings_keys = @import("../config/settings_keys.zig");
const text_utils = @import("../shared/text_utils.zig");

const Allocator = std.mem.Allocator;

/// The current name of the known key closest to `name` within two edits, if
/// any. A typo of an older name, such as `statusLin`, suggests `status_line`.
pub fn closest(name: []const u8, known: []const []const u8) ?[]const u8 {
    var nearest: cli_flags.Nearest = .{ .word = name };
    for (known) |candidate| nearest.offer(candidate);
    return settings_keys.currentPath(nearest.best orelse return null);
}

/// `unknown setting status_line.contxt in ~/.fx/settings.json (did you mean
/// status_line.context?)`, for a key found in a settings file. Caller owns the
/// result.
pub fn formatUnknownSetting(alloc: Allocator, key: settings_keys.UnknownKey, display_path: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const writer = &out.writer;
    try writer.writeAll("unknown setting ");
    try writeDotted(writer, key.parent, key.name);
    try fmt_rt.print(writer, " in {s}", .{display_path});
    try writeSuggestion(writer, key.parent, closest(key.name, key.known));
    return out.toOwnedSlice();
}

/// `fx reads statusLine in ~/.fx/settings.json as status_line and renames it
/// at its next save`, with `; status_line wins where both set a value` when
/// the current name is set too. Caller owns the result.
pub fn formatOlderName(alloc: Allocator, older: settings_keys.OlderName, display_path: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const writer = &out.writer;
    try fmt_rt.print(writer, "fx reads {s} in {s} as {s} and renames it at its next save", .{ older.older, display_path, older.current });
    if (older.both()) try fmt_rt.print(writer, "; {s} wins where both set a value", .{older.current});
    return out.toOwnedSlice();
}

/// `statusLine.context in ~/.fx/settings.json is text, not true or false; fx
/// ignores it and drops it at its next save`, for a bad switch in a group
/// saved under its older name. Caller owns the result.
pub fn formatBadOlderSwitch(alloc: Allocator, older: settings_keys.OlderName, child: []const u8, value: std.json.Value, display_path: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    const writer = &out.writer;
    try writeDotted(writer, older.older, child);
    try fmt_rt.print(writer, " in {s} is {s}, not true or false; fx ignores it and drops it at its next save", .{ display_path, jsonKindText(value) });
    return out.toOwnedSlice();
}

fn jsonKindText(value: std.json.Value) []const u8 {
    return switch (value) {
        .null => "null",
        .bool => "true or false",
        .integer, .float, .number_string => "a number",
        .string => "text",
        .array => "a list",
        .object => "an object",
    };
}

/// `unknown setting fast_mdoe (did you mean fast_mode?)`, for a key typed on
/// the command line. Caller owns the result.
pub fn formatUnknownPath(alloc: Allocator, part: settings_keys.UnknownPart) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    try out.writer.writeAll("unknown setting ");
    try writeDotted(&out.writer, part.parent, part.name);
    try writeSuggestion(&out.writer, part.parent, closest(part.name, part.known));
    return out.toOwnedSlice();
}

/// Keys can contain untrusted text from the command line or a settings file.
fn writeDotted(writer: *std.Io.Writer, parent: ?[]const u8, name: []const u8) !void {
    if (parent) |value| try writer.print("{f}.", .{text_utils.terminalSafe(value)});
    try writer.print("{f}", .{text_utils.terminalSafe(name)});
}

fn writeSuggestion(writer: *std.Io.Writer, parent: ?[]const u8, suggestion: ?[]const u8) !void {
    const name = suggestion orelse return;
    try writer.writeAll(" (did you mean ");
    try writeDotted(writer, parent, name);
    try writer.writeAll("?)");
}

test "unknown settings name the file and the closest key" {
    const alloc = std.testing.allocator;
    const cases = [_]struct { key: settings_keys.UnknownKey, file: []const u8, expected: []const u8 }{
        .{
            .key = .{ .name = "fast_mdoe", .known = &.{ "fast_mode", "model" } },
            .file = "~/.fx/settings.json",
            .expected = "unknown setting fast_mdoe in ~/.fx/settings.json (did you mean fast_mode?)",
        },
        .{
            .key = .{ .name = "contxt", .parent = "status_line", .known = &.{ "context", "session" } },
            .file = "~/.fx/settings.json",
            .expected = "unknown setting status_line.contxt in ~/.fx/settings.json (did you mean status_line.context?)",
        },
        .{
            .key = .{ .name = "colour", .known = &.{ "model", "theme" } },
            .file = ".fx.json",
            .expected = "unknown setting colour in .fx.json",
        },
    };
    for (cases) |case| {
        const detail = try formatUnknownSetting(alloc, case.key, case.file);
        defer alloc.free(detail);
        try std.testing.expectEqualStrings(case.expected, detail);
    }
}

test "a setting under its older name says fx reads it as the current one and renames it" {
    const alloc = std.testing.allocator;
    const alone = try formatOlderName(alloc, .{ .older = "statusLine", .current = "status_line" }, "~/.fx/settings.json");
    defer alloc.free(alone);
    try std.testing.expectEqualStrings("fx reads statusLine in ~/.fx/settings.json as status_line and renames it at its next save", alone);
    const both = try formatOlderName(alloc, .{ .older = "notifications", .current = "sound", .shadow = .empty }, "~/.fx/settings.json");
    defer alloc.free(both);
    try std.testing.expectEqualStrings("fx reads notifications in ~/.fx/settings.json as sound and renames it at its next save; sound wins where both set a value", both);
}

test "a bad switch under an older name names its path, its type, and what fx does" {
    const alloc = std.testing.allocator;
    const top = try formatBadOlderSwitch(alloc, .{ .older = "statusLine", .current = "status_line" }, "context", .{ .integer = 1 }, "~/.fx/settings.json");
    defer alloc.free(top);
    try std.testing.expectEqualStrings("statusLine.context in ~/.fx/settings.json is a number, not true or false; fx ignores it and drops it at its next save", top);
    const notification = try formatBadOlderSwitch(alloc, .{ .older = "notifications", .current = "sound" }, "max", .{ .string = "yes" }, "~/.fx/settings.json");
    defer alloc.free(notification);
    try std.testing.expectEqualStrings("notifications.max in ~/.fx/settings.json is text, not true or false; fx ignores it and drops it at its next save", notification);
}

test "a mistyped key on the command line gets the closest known key" {
    const alloc = std.testing.allocator;
    const cases = [_]struct { path: []const u8, expected: []const u8 }{
        .{ .path = "fast_mdoe", .expected = "unknown setting fast_mdoe (did you mean fast_mode?)" },
        .{ .path = "status_line.sesion", .expected = "unknown setting status_line.sesion (did you mean status_line.session?)" },
        .{ .path = "statusLine.sesion", .expected = "unknown setting status_line.sesion (did you mean status_line.session?)" },
        .{ .path = "statusLin", .expected = "unknown setting statusLin (did you mean status_line?)" },
        .{ .path = "notifictions", .expected = "unknown setting notifictions (did you mean sound?)" },
        .{ .path = "fast_mode.on", .expected = "unknown setting fast_mode.on" },
    };
    for (cases) |case| {
        const message = try formatUnknownPath(alloc, settings_keys.unknownPart(case.path).?);
        defer alloc.free(message);
        try std.testing.expectEqualStrings(case.expected, message);
    }
}
