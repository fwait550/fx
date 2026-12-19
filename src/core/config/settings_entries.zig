//! The values set in fx's settings files as dotted `key=value` entries, for
//! `fx config list` and `fx config get`.

const std = @import("std");
const env_settings = @import("env_settings.zig");
const experiment_build = @import("experiment_build.zig");
const settings_keys = @import("settings_keys.zig");

const Allocator = std.mem.Allocator;

pub const Origin = enum {
    /// A project `.fx.json`.
    project,
    /// The top level of the profile `settings.json`.
    global,
    /// An `FX_*` variable set for this process.
    env,
    /// Nothing sets it, so fx uses its built-in value.
    default,
};

pub const Scope = enum { all, global };

pub const Entry = struct {
    /// Dotted key under its current name, such as `status_line.context`.
    key: []const u8,
    /// Borrowed from the parsed file or the environment.
    value: std.json.Value,
    origin: Origin,
    /// The variable an `env` entry comes from, such as `FX_MAX_AGENT_STEPS`.
    variable: ?[]const u8 = null,
};

pub const Files = struct {
    /// The parsed profile `settings.json`, or null when it is absent.
    profile: ?std.json.Value = null,
    /// The parsed project `.fx.json`, or null when it is absent.
    project: ?std.json.Value = null,
};

pub const Entries = struct {
    items: []Entry,

    pub fn deinit(self: *Entries, alloc: Allocator) void {
        for (self.items) |entry| alloc.free(entry.key);
        alloc.free(self.items);
        self.* = undefined;
    }
};

/// Collects project-safe values from `.fx.json` for `.all`, followed by
/// profile settings. The last entry wins. Unknown and retired keys are omitted.
/// Caller deinits the result, whose values borrow from `files`.
pub fn collect(alloc: Allocator, files: Files, scope: Scope) !Entries {
    return collectFor(alloc, files, scope, experiment_build.included);
}

fn collectFor(alloc: Allocator, files: Files, scope: Scope, comptime include_experiments: bool) !Entries {
    var list: std.ArrayList(Entry) = .empty;
    errdefer {
        for (list.items) |entry| alloc.free(entry.key);
        list.deinit(alloc);
    }

    if (scope == .all) {
        if (files.project) |project| {
            if (project == .object) try appendSettings(alloc, &list, project.object, .project, include_experiments);
        }
    }
    if (files.profile) |profile| {
        if (profile == .object) try appendSettings(alloc, &list, profile.object, .global, include_experiments);
    }
    return .{ .items = try list.toOwnedSlice(alloc) };
}

/// Adds the `FX_*` setting overrides as the last, highest-precedence entries,
/// as fx applies them. Their values stay borrowed from `overrides`.
pub fn appendEnv(alloc: Allocator, entries: *Entries, overrides: []const env_settings.Override) !void {
    if (overrides.len == 0) return;
    const start = entries.items.len;
    const grown = try alloc.alloc(Entry, start + overrides.len);
    errdefer alloc.free(grown);
    @memcpy(grown[0..start], entries.items);
    var added: usize = 0;
    errdefer for (grown[start..][0..added]) |entry| alloc.free(entry.key);
    for (overrides, grown[start..]) |override, *slot| {
        slot.* = .{ .key = try alloc.dupe(u8, override.key), .value = override.value, .origin = .env, .variable = override.variable };
        added += 1;
    }
    alloc.free(entries.items);
    entries.items = grown;
}

/// The entries for `key` and the keys under it, such as every `status_line.*`
/// for `status_line`, keeping only the entry fx uses for each. Caller frees the
/// returned slice; its entries borrow from `entries`.
pub fn lookup(alloc: Allocator, entries: []const Entry, key: []const u8) ![]Entry {
    var found: std.ArrayList(Entry) = .empty;
    errdefer found.deinit(alloc);
    for (entries, 0..) |entry, index| {
        if (!coveredBy(entry.key, key)) continue;
        if (overriddenLater(entries[index + 1 ..], entry.key)) continue;
        try found.append(alloc, entry);
    }
    return found.toOwnedSlice(alloc);
}

fn coveredBy(entry_key: []const u8, key: []const u8) bool {
    if (!std.mem.startsWith(u8, entry_key, key)) return false;
    return entry_key.len == key.len or entry_key[key.len] == '.';
}

fn overriddenLater(rest: []const Entry, key: []const u8) bool {
    for (rest) |later| {
        if (std.mem.eql(u8, later.key, key)) return true;
    }
    return false;
}

fn appendSettings(alloc: Allocator, list: *std.ArrayList(Entry), object: std.json.ObjectMap, origin: Origin, comptime include_experiments: bool) !void {
    const key_list = comptime settings_keys.keysFor(include_experiments);
    var iterator = object.iterator();
    while (iterator.next()) |entry| {
        const name = entry.key_ptr.*;
        const key = settings_keys.findIn(&key_list, name) orelse continue;
        switch (key.where) {
            .retired, .editor => continue,
            .profile => if (origin == .project) continue,
            .project_safe => {},
        }
        if (key.renamedTo()) |current| {
            try appendRenamed(alloc, list, entry.value_ptr.*, object.get(current), settings_keys.findIn(&key_list, current).?, origin);
            continue;
        }
        try appendValue(alloc, list, name, entry.value_ptr.*, origin, key);
    }
}

/// Shows a setting saved under its older name, such as `statusLine`, under its
/// current one, leaving out each value the current key also sets, since that
/// one wins, and each bad switch, which fx ignores.
fn appendRenamed(
    alloc: Allocator,
    list: *std.ArrayList(Entry),
    older: std.json.Value,
    current: ?std.json.Value,
    key: settings_keys.Key,
    origin: Origin,
) !void {
    if (older != .object) {
        if (current == null) try appendValue(alloc, list, key.name, older, origin, key);
        return;
    }
    const shadow: ?std.json.ObjectMap = if (current) |value| (if (value == .object) value.object else null) else null;
    var iterator = older.object.iterator();
    while (iterator.next()) |child| {
        const name = key.visibleChild(older.object, child.key_ptr.*, shadow) orelse continue;
        if (!key.hasChild(name)) continue;
        if (settings_keys.badOlderSwitch(key, name, child.value_ptr.*)) continue;
        const child_key = try std.mem.concat(alloc, u8, &.{ key.name, ".", name });
        defer alloc.free(child_key);
        try appendValue(alloc, list, child_key, child.value_ptr.*, origin, null);
    }
}

fn appendValue(
    alloc: Allocator,
    list: *std.ArrayList(Entry),
    key: []const u8,
    value: std.json.Value,
    origin: Origin,
    setting: ?settings_keys.Key,
) !void {
    if (value == .object and value.object.count() > 0) {
        var iterator = value.object.iterator();
        while (iterator.next()) |child| {
            if (std.mem.eql(u8, key, "tool_placement") and @import("tool_placement.zig").disabled(child.key_ptr.*)) continue;
            var name = child.key_ptr.*;
            if (setting) |known| {
                if (known.children().len > 0 and !known.hasChild(name)) continue;
                name = known.visibleChild(value.object, name, null) orelse continue;
            }
            const child_key = try std.mem.concat(alloc, u8, &.{ key, ".", name });
            defer alloc.free(child_key);
            try appendValue(alloc, list, child_key, child.value_ptr.*, origin, null);
        }
        return;
    }
    try list.ensureUnusedCapacity(alloc, 1);
    list.appendAssumeCapacity(.{ .key = try alloc.dupe(u8, key), .value = value, .origin = origin });
}

fn parseForTest(text: []const u8) !std.json.Parsed(std.json.Value) {
    return std.json.parseFromSlice(std.json.Value, std.testing.allocator, text, .{});
}

test "entries follow precedence and flatten nested values" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"fast_mode":true,"maxxing_mode":1,"fast_mdoe":2,"model":"a/b",
        \\ "status_line":{"context":true,"contxt":false},
        \\ "models":{"codex":"gpt"},"provider_order":["x","y"],
        \\ "workspaces":{"/w":{"fast_mode":false,"effort":"high"},"/other":{"effort":"low"}}}
    );
    defer profile.deinit();
    var project = try parseForTest(
        \\{"max_agent_steps":5,"model":"ignored/in-project","fast_mdoe":1}
    );
    defer project.deinit();

    var entries = try collect(alloc, .{ .profile = profile.value, .project = project.value }, .all);
    defer entries.deinit(alloc);

    const expected = [_]struct { key: []const u8, origin: Origin }{
        .{ .key = "max_agent_steps", .origin = .project },
        .{ .key = "fast_mode", .origin = .global },
        .{ .key = "model", .origin = .global },
        .{ .key = "status_line.context", .origin = .global },
        .{ .key = "models.codex", .origin = .global },
        .{ .key = "provider_order", .origin = .global },
    };
    try std.testing.expectEqual(expected.len, entries.items.len);
    for (expected, entries.items) |want, got| {
        try std.testing.expectEqualStrings(want.key, got.key);
        try std.testing.expectEqual(want.origin, got.origin);
    }
    try std.testing.expect(entries.items[5].value == .array);
}

test "an older name shows under the current one, which wins any value both set" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"status_line":{"context":true},"statusLine":{"context":false,"session":true,"workspace":"yes"},
        \\ "notifications":{"max":true},
        \\ "workspaces":{"/w":{"notifications":{"turn_end":true}}}}
    );
    defer profile.deinit();
    var entries = try collect(alloc, .{ .profile = profile.value }, .all);
    defer entries.deinit(alloc);

    const expected = [_]struct { key: []const u8, value: bool, origin: Origin }{
        .{ .key = "status_line.context", .value = true, .origin = .global },
        .{ .key = "status_line.session", .value = true, .origin = .global },
        .{ .key = "sound.max", .value = true, .origin = .global },
    };
    try std.testing.expectEqual(expected.len, entries.items.len);
    for (expected, entries.items) |want, got| {
        try std.testing.expectEqualStrings(want.key, got.key);
        try std.testing.expectEqual(want.value, got.value.bool);
        try std.testing.expectEqual(want.origin, got.origin);
    }
}

test "statusline folder is listed once under the current name" {
    const alloc = std.testing.allocator;
    for ([_][]const u8{
        "{\"status_line\":{\"workspace\":false}}",
        "{\"statusLine\":{\"workspace\":false}}",
        "{\"statusLine\":{\"workspace\":true},\"status_line\":{\"workspace\":false}}",
        "{\"status_line\":{\"workspace\":true,\"folder\":false},\"statusLine\":{\"workspace\":true}}",
    }) |text| {
        var profile = try parseForTest(text);
        defer profile.deinit();
        var entries = try collect(alloc, .{ .profile = profile.value }, .all);
        defer entries.deinit(alloc);
        try std.testing.expectEqual(1, entries.items.len);
        try std.testing.expectEqualStrings("status_line.folder", entries.items[0].key);
        try std.testing.expect(!entries.items[0].value.bool);
    }
}

test "global scope includes only profile settings" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"fast_mode":true,"workspaces":{"/w":{"effort":"high"}}}
    );
    defer profile.deinit();
    var project = try parseForTest(
        \\{"max_agent_steps":5}
    );
    defer project.deinit();
    const files: Files = .{ .profile = profile.value, .project = project.value };

    var global = try collect(alloc, files, .global);
    defer global.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 1), global.items.len);
    try std.testing.expectEqualStrings("fast_mode", global.items[0].key);

    var none = try collect(alloc, .{}, .all);
    defer none.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 0), none.items.len);
}

test "retired settings never appear in collected entries" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"fast_talker":{"codex":{"model":"top/model"}},"additional_directories":["/other"],
        \\ "permission":{"allow":["Read"]},"permission_mode":"yolo","review_model":"ignored/model","yolo_acknowledged":true,
        \\ "workspaces":{"/w":{"fast_talker":{"codex":{"model":"ignored/model"}},
        \\ "gateway_endpoint":{"base_url":"http://127.0.0.1:1"},"providers":{"local":{}},
        \\ "shortcuts":{"alt+m":"/fast"},"effort":"high"}}}
    );
    defer profile.deinit();
    var all = try collect(alloc, .{ .profile = profile.value }, .all);
    defer all.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 1), all.items.len);
    try std.testing.expectEqualStrings("fast_talker.codex.model", all.items[0].key);
    try std.testing.expectEqualStrings("top/model", all.items[0].value.string);
    try std.testing.expectEqual(Origin.global, all.items[0].origin);
}

test "lookup keeps the entry fx uses for each key under the name" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"fast_mode":true,"status_line":{"context":true,"session":true},
        \\ "provider":"codex","provider_order":["x"],
        \\ "workspaces":{"/w":{"fast_mode":false,"status_line":{"context":false}}}}
    );
    defer profile.deinit();
    var project = try parseForTest(
        \\{"provider_order":["y"]}
    );
    defer project.deinit();
    var entries = try collect(alloc, .{ .profile = profile.value, .project = project.value }, .all);
    defer entries.deinit(alloc);

    const order = try lookup(alloc, entries.items, "provider_order");
    defer alloc.free(order);
    try std.testing.expectEqual(@as(usize, 1), order.len);
    try std.testing.expectEqual(Origin.global, order[0].origin);
    try std.testing.expectEqualStrings("x", order[0].value.array.items[0].string);

    const fast = try lookup(alloc, entries.items, "fast_mode");
    defer alloc.free(fast);
    try std.testing.expectEqual(@as(usize, 1), fast.len);
    try std.testing.expectEqual(Origin.global, fast[0].origin);
    try std.testing.expect(fast[0].value.bool);

    const status = try lookup(alloc, entries.items, "status_line");
    defer alloc.free(status);
    try std.testing.expectEqual(@as(usize, 2), status.len);
    try std.testing.expectEqualStrings("status_line.context", status[0].key);
    try std.testing.expectEqual(Origin.global, status[0].origin);
    try std.testing.expect(status[0].value.bool);
    try std.testing.expectEqualStrings("status_line.session", status[1].key);
    try std.testing.expectEqual(Origin.global, status[1].origin);

    const provider = try lookup(alloc, entries.items, "provider");
    defer alloc.free(provider);
    try std.testing.expectEqual(@as(usize, 1), provider.len);
    try std.testing.expectEqualStrings("codex", provider[0].value.string);

    const missing = try lookup(alloc, entries.items, "effort");
    defer alloc.free(missing);
    try std.testing.expectEqual(@as(usize, 0), missing.len);
}

test "collect frees its keys when it runs out of memory" {
    var profile = try parseForTest(
        \\{"fast_mode":true,"status_line":{"context":true},"models":{"codex":"gpt"},
        \\ "workspaces":{"/w":{"effort":"high"}}}
    );
    defer profile.deinit();
    try std.testing.checkAllAllocationFailures(
        @import("../shared/testing_allocator.zig").no_resize,
        struct {
            fn run(alloc: Allocator, value: std.json.Value) !void {
                var entries = try collect(alloc, .{ .profile = value }, .all);
                entries.deinit(alloc);
            }
        }.run,
        .{profile.value},
    );
}

test "stable collect omits experimental and experimental-only secondary settings" {
    const alloc = std.testing.allocator;
    var profile = try parseForTest(
        \\{"fast_mode":true,"env_allow":["GH_TOKEN"],"sandbox_team":"acme","sandbox_project":"web",
        \\ "experimental":{"hooks":true,"mods":true,"sandbox_execution":true}}
    );
    defer profile.deinit();
    var entries = try collectFor(alloc, .{ .profile = profile.value }, .all, false);
    defer entries.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 1), entries.items.len);
    try std.testing.expectEqualStrings("fast_mode", entries.items[0].key);
}
