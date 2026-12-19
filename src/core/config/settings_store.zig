const std = @import("std");
const fmt_rt = @import("../shared/fmt_rt.zig");
const text_utils = @import("../shared/text_utils.zig");
const debug_trace = @import("../shared/debug_trace.zig");
const io_mod = @import("../shared/io.zig");
const host_target = @import("../hosts/target.zig");
const mem_utils = @import("../shared/mem_utils.zig");
const provider_order = @import("../shared/provider_order.zig");
const profile_paths = @import("../shared/profile_paths.zig");
const types = @import("../shared/types.zig");
const tool_result_limits = @import("../tooling/tool_result_limits.zig");
const compactor = @import("../compactor/compactor.zig");
const context_limits = @import("context_limits.zig");
const project_config = @import("../mcp/project_config.zig");
const model_provider = @import("model_provider.zig");
const sort_utils = @import("../shared/sort_utils.zig");
const update_target = @import("../upgrade/update_target.zig");
const tool_placement = @import("tool_placement.zig");
const shortcut_rules = @import("../shortcuts/shortcuts.zig");
const durable_model = @import("../shared/durable_model.zig");
const settings_keys = @import("settings_keys.zig");
const experiment_build = @import("experiment_build.zig");
const themes = @import("../themes/themes.zig");

const Allocator = std.mem.Allocator;
const max_settings_bytes: usize = 64 * 1024;
pub const max_model_bytes: usize = durable_model.max_bytes;
const lock_deadline_ms: u64 = 2000;
const backup_keep_count: usize = 5;
const corrupt_keep_count: usize = 3;

pub const OpenMode = enum {
    read_only,
    writable,
};

pub const Availability = union(enum) {
    read_only_absent,
    writable,
    unavailable,
};

pub const StatuslineItem = enum {
    context,
    session,
    folder,
};

const StatuslineItemPatch = struct {
    item: StatuslineItem,
    enabled: bool,
};

const ProjectMcpMutation = struct {
    workspace_root: []const u8,
    action: project_config.ProjectMcpAction,
};

pub const UserSettingsPatch = struct {
    model_preference: ?ModelPreferencePatch = null,
    provider: ?model_provider.ProviderId = null,
    /// Retained for older callers. The store ignores this field.
    permission_mode: ?types.PermissionMode = null,
    credential_source: ?types.CredentialSource = null,
    /// Removes the key entirely so resolution returns to plain precedence.
    /// Distinct from a null `credential_source`, which means "leave unchanged".
    clear_credential_source: bool = false,
    effort: ?types.ReasoningEffort = null,
    fast_mode: ?bool = null,
    ultrafast_mode: ?bool = null,
    slash_menu_categories: ?bool = null,
    collapse_tool_calls: ?bool = null,
    update_channel: ?update_target.Channel = null,
    prompt_history_enabled: ?bool = null,
    statusline_item: ?StatuslineItemPatch = null,
    session_titles: ?bool = null,
    notification_turn_end: ?bool = null,
    notification_attention_required: ?bool = null,
    notification_max: ?bool = null,
    experimental_hooks: ?bool = null,
    /// `light`, `dark`, or a theme file name under ~/.fx/themes.
    theme: ?[]const u8 = null,
    /// `sandbox_team` and `sandbox_project`, Vercel names the remote runner copies to.
    sandbox_team: ?[]const u8 = null,
    sandbox_project: ?[]const u8 = null,
    auto_upgrade: ?bool = null,
    rex_resume_rule: ?bool = null,
    max_agent_steps: ?u32 = null,
    max_tool_result_bytes: ?u32 = null,
    auto_compact_percent: ?u8 = null,
    provider_strict: ?bool = null,
    context: ?bool = null,
    cache_warming: ?bool = null,
    rex_session_rename: ?bool = null,
    message_background: ?bool = null,
    /// `experimental.sandbox_execution`, the profile-only switch for sandboxed shell runs.
    experimental_sandbox_execution: ?bool = null,
    /// `experimental.monitor`, the profile-only switch for the monitor tool.
    experimental_monitor: ?bool = null,
    /// `experimental.intercom`, the profile-only switch for Intercom.
    experimental_intercom: ?bool = null,
    /// `experimental.respond_style_short`, the profile-only switch that asks for shorter replies.
    experimental_respond_style_short: ?bool = null,
    /// `experimental.mods`, the secret switch in `experiments.zig`.
    experimental_mods: ?bool = null,
    /// `experimental.inline_tool_images`, the secret switch in `experiments.zig`.
    experimental_inline_tool_images: ?bool = null,
    /// `experimental.child_cooperation`, the secret switch in `experiments.zig`.
    experimental_child_cooperation: ?bool = null,
    /// `experimental.remove_env_secrets`, the secret switch in `experiments.zig`.
    experimental_remove_env_secrets: ?bool = null,
    /// `experimental.provider_usage`, the secret switch in `experiments.zig`.
    experimental_provider_usage: ?bool = null,
    /// `experimental.live_steering`, the secret switch in `experiments.zig`.
    experimental_live_steering: ?bool = null,
    /// One `tool_placement.<tool>` entry.
    tool_placement: ?ToolPlacementPatch = null,
    /// One `shortcuts.<key>` entry: added, or removed when `action_json` is null.
    shortcut: ?ShortcutPatch = null,
    /// Removes a plain setting, such as `fast_mode` or `status_line.context`,
    /// so it falls back to its default. Distinct from the fields above, where
    /// null means "leave unchanged".
    remove: ?[]const u8 = null,
    /// Kept for callers that still mark patches from `fx config`.
    from_fx_config: bool = false,

    fn isEmpty(self: UserSettingsPatch) bool {
        return self.model_preference == null and
            self.provider == null and
            self.credential_source == null and
            !self.clear_credential_source and
            self.effort == null and
            self.fast_mode == null and
            self.ultrafast_mode == null and
            self.slash_menu_categories == null and
            self.collapse_tool_calls == null and
            self.update_channel == null and
            self.prompt_history_enabled == null and
            self.statusline_item == null and
            self.session_titles == null and
            self.notification_turn_end == null and
            self.notification_attention_required == null and
            self.notification_max == null and
            self.experimental_hooks == null and
            self.theme == null and
            self.sandbox_team == null and
            self.sandbox_project == null and
            self.auto_upgrade == null and
            self.rex_resume_rule == null and
            self.max_agent_steps == null and
            self.max_tool_result_bytes == null and
            self.auto_compact_percent == null and
            self.provider_strict == null and
            self.context == null and
            self.cache_warming == null and
            self.rex_session_rename == null and
            self.message_background == null and
            self.experimental_sandbox_execution == null and
            self.experimental_monitor == null and
            self.experimental_intercom == null and
            self.experimental_respond_style_short == null and
            self.experimental_mods == null and
            self.experimental_inline_tool_images == null and
            self.experimental_child_cooperation == null and
            self.experimental_remove_env_secrets == null and
            self.experimental_provider_usage == null and
            self.experimental_live_steering == null and
            self.tool_placement == null and
            self.shortcut == null and
            self.remove == null;
    }
};

const ToolPlacementPatch = struct {
    /// A built-in tool that can move, `tool_placement.Tool`.
    tool: []const u8,
    /// `toolbox` or `direct`.
    placement: []const u8,
};

/// Decides whether a whole `shortcuts` object is valid after a change. The
/// shortcut grammar lives above this module, so the caller passes it in.
const ShortcutCheck = *const fn (object: std.json.Value) bool;

pub const ShortcutPatch = struct {
    /// The chord to write, spelled canonically when the store writes it. When
    /// it is null, `key` is used as the raw entry name, such as a malformed
    /// entry that `unset` removes.
    chord: ?shortcut_rules.Chord = null,
    key: []const u8 = "",
    /// A model preset as JSON text to add, or null. Null with `command` null
    /// removes the key.
    action_json: ?[]const u8,
    /// One fx command line to add, written as a JSON string such as "/fast". The
    /// store builds the string itself, so the caller's text needs no encoding.
    command: ?[]const u8 = null,
    /// Run on the whole object after the change; a false result refuses it.
    check: ShortcutCheck,
};

const ModelPreferencePatch = struct {
    provider: model_provider.ProviderId,
    model: []const u8,
};

const SettingsScope = enum {
    user,
    local,
};

pub const LegacyCleanup = struct {
    fields_removed: usize = 0,
    workspaces_changed: usize = 0,
    recovery_paths: []const []const u8 = &.{},

    pub fn deinit(self: *LegacyCleanup, alloc: Allocator) void {
        if (self.recovery_paths.len > 0) {
            for (self.recovery_paths) |path| alloc.free(path);
            alloc.free(self.recovery_paths);
        }
        self.* = undefined;
    }
};

const CommittedSettings = struct {
    scope: SettingsScope,
    cleanup: LegacyCleanup = .{},
    authority_reduced: bool = false,
};

pub const CommitOutcome = union(enum) {
    unchanged,
    committed: CommittedSettings,

    pub fn deinit(self: *CommitOutcome, alloc: Allocator) void {
        switch (self.*) {
            .unchanged => {},
            .committed => |*committed| committed.cleanup.deinit(alloc),
        }
        self.* = undefined;
    }
};

pub const PrimaryLoad = union(enum) {
    absent,
    valid: []u8,
    invalid,
    oversized,

    pub fn deinit(self: *PrimaryLoad, alloc: Allocator) void {
        if (self.* == .valid) alloc.free(self.valid);
        self.* = undefined;
    }
};

const RawPrimary = union(enum) {
    absent,
    bytes: []u8,
    oversized,

    fn deinit(self: *RawPrimary, alloc: Allocator) void {
        if (self.* == .bytes) alloc.free(self.bytes);
        self.* = undefined;
    }
};

const PatchApplication = struct {
    changed: bool = false,
    authority_reduced: bool = false,
};

const SettingsMutation = union(enum) {
    user: UserSettingsPatch,
    project_mcp: ProjectMcpMutation,

    fn operation(self: SettingsMutation) []const u8 {
        return switch (self) {
            .user => "user_patch",
            .project_mcp => "project_mcp_patch",
        };
    }

    fn scope(self: SettingsMutation) SettingsScope {
        return switch (self) {
            .user => .user,
            .project_mcp => .local,
        };
    }

    fn mutationMode(self: SettingsMutation) []const u8 {
        return switch (self) {
            .user => |patch| if (patch.prompt_history_enabled != null)
                "commit_first"
            else
                "runtime_first",
            .project_mcp => "commit_first",
        };
    }

    fn isEmpty(self: SettingsMutation) bool {
        return switch (self) {
            .user => |patch| patch.isEmpty(),
            .project_mcp => false,
        };
    }
};

/// What a tightening read-only open changed: `~/.fx` or `settings.json` let
/// group or others write, and the open took that write access away.
const Tightened = struct {
    home: bool = false,
    settings: bool = false,

    pub fn any(self: Tightened) bool {
        return self.home or self.settings;
    }
};

/// The path a failed save could not use: fx's folder, the lock that keeps two saves apart, or the settings file. A
/// failure to write the temporary file that replaces the settings file counts as the settings file.
pub const SavePath = enum { folder, lock, file };

pub const Store = struct {
    durable_home: ?io_mod.VerifiedDir,
    display_root: []u8,
    availability: Availability,
    mode: OpenMode,
    /// A read-only open removes group and other write access instead of
    /// refusing it. Only `initFromHomeTighteningReadOnly` sets it.
    tighten_loose_modes: bool = false,
    tightened: Tightened = .{},
    commit_count: usize = 0,
    forced_fingerprint_conflicts: usize = 0,
    fail_parent_sync_after_rename: bool = false,
    /// The path the last failed mutation could not use. A failed open is always the folder's, so the caller names it.
    last_failed_path: SavePath = .file,

    fn initReadOnlyAbsent(alloc: Allocator, home_path: []const u8) !Store {
        return .{
            .durable_home = null,
            .display_root = try profile_paths.rootDir(alloc, home_path),
            .availability = .read_only_absent,
            .mode = .read_only,
        };
    }

    pub fn initFromHome(alloc: Allocator, home_path: []const u8, mode: OpenMode) !Store {
        return openFromHome(alloc, home_path, mode, false);
    }

    /// A read-only open for startup: when `~/.fx` or `settings.json` lets
    /// group or others write, it removes that access and records it in
    /// `tightened` so startup can tell the user, instead of refusing to load.
    /// It still refuses when the change fails, for example on a folder the
    /// user does not own.
    pub fn initFromHomeTighteningReadOnly(alloc: Allocator, home_path: []const u8) !Store {
        return openFromHome(alloc, home_path, .read_only, true);
    }

    fn openFromHome(alloc: Allocator, home_path: []const u8, mode: OpenMode, tighten: bool) !Store {
        const zio = io_mod.getIo();
        var home = std.Io.Dir.openDirAbsolute(zio, profile_paths.rootParent(home_path), .{ .iterate = true }) catch |err| switch (err) {
            error.FileNotFound => {
                if (mode == .read_only) return initReadOnlyAbsent(alloc, home_path);
                return err;
            },
            else => return err,
        };
        defer home.close(zio);

        var durable_home = home.openDir(zio, profile_paths.rootName(), .{
            .iterate = true,
            .follow_symlinks = false,
        }) catch |err| switch (err) {
            error.FileNotFound => blk: {
                if (mode == .read_only) return initReadOnlyAbsent(alloc, home_path);

                var verified_home = io_mod.VerifiedDir{
                    .dir = try std.Io.Dir.openDirAbsolute(zio, profile_paths.rootParent(home_path), .{ .iterate = true }),
                };
                defer verified_home.close();
                const created = try io_mod.openOrCreateVerifiedPrivateDir(&verified_home, profile_paths.rootName());
                break :blk created.dir;
            },
            error.NotDir, error.SymLinkLoop => return error.DurablePathUnsafe,
            else => return err,
        };
        errdefer durable_home.close(zio);

        if (mode == .writable) {
            durable_home.setPermissions(zio, std.Io.File.Permissions.fromMode(0o700)) catch {
                return error.PrivateStatePermissionsUnsupported;
            };
        }
        const stat = try durable_home.stat(zio);
        if (stat.kind != .directory) return error.DurablePathUnsafe;
        var durable_mode = stat.permissions.toMode() & 0o777;
        if (mode == .writable and durable_mode != 0o700) {
            return error.PrivateStatePermissionsUnsupported;
        }
        var tightened_home = false;
        if (mode == .read_only and tighten and io_mod.othersCanWrite(.fromMode(durable_mode))) {
            durable_home.setPermissions(zio, io_mod.withoutOthersWrite(.fromMode(durable_mode))) catch {
                return error.PrivateStatePermissionsUnsupported;
            };
            durable_mode = (try durable_home.stat(zio)).permissions.toMode() & 0o777;
            tightened_home = true;
        }
        if (mode == .read_only and io_mod.othersCanWrite(.fromMode(durable_mode))) {
            return error.PrivateStatePermissionsUnsupported;
        }

        return .{
            .durable_home = .{ .dir = durable_home },
            .display_root = try io_mod.dirRealpathAlloc(alloc, durable_home, "."),
            .availability = .writable,
            .mode = mode,
            .tighten_loose_modes = tighten,
            .tightened = .{ .home = tightened_home },
        };
    }

    pub fn deinit(self: *Store, alloc: Allocator) void {
        if (self.durable_home) |*dir| dir.close();
        alloc.free(self.display_root);
        self.* = undefined;
    }

    pub fn loadPrimary(self: *Store, alloc: Allocator) !PrimaryLoad {
        var raw = try self.loadRawPrimary(alloc);
        switch (raw) {
            .absent => return .absent,
            .oversized => return .oversized,
            .bytes => |bytes| {
                raw = .absent;
                errdefer alloc.free(bytes);
                var parsed = std.json.parseFromSlice(std.json.Value, alloc, bytes, .{}) catch {
                    alloc.free(bytes);
                    return .invalid;
                };
                defer parsed.deinit();
                if (parsed.value != .object) {
                    alloc.free(bytes);
                    return .invalid;
                }
                return .{ .valid = bytes };
            },
        }
    }

    pub fn applyUserPatch(
        self: *Store,
        alloc: Allocator,
        patch: UserSettingsPatch,
    ) !CommitOutcome {
        return self.applyMutation(alloc, .{ .user = patch });
    }

    pub fn applyProjectMcpMutation(
        self: *Store,
        alloc: Allocator,
        mutation: ProjectMcpMutation,
    ) !CommitOutcome {
        return self.applyMutation(alloc, .{ .project_mcp = mutation });
    }

    fn applyMutation(
        self: *Store,
        alloc: Allocator,
        mutation: SettingsMutation,
    ) !CommitOutcome {
        self.last_failed_path = .file;
        const operation = mutation.operation();
        const mutation_mode = mutation.mutationMode();
        return self.applyMutationImpl(alloc, mutation, operation, mutation_mode) catch |err| {
            debug_trace.logf(
                "config",
                "settings operation={s} path_category=user_settings scope={s} mutation_mode={s} outcome=failed error={s}",
                .{ operation, @tagName(mutation.scope()), mutation_mode, @errorName(err) },
            );
            return err;
        };
    }

    fn applyMutationImpl(
        self: *Store,
        alloc: Allocator,
        mutation: SettingsMutation,
        operation: []const u8,
        mutation_mode: []const u8,
    ) !CommitOutcome {
        if (self.mode != .writable or self.durable_home == null) return error.SettingsStoreUnavailable;
        try validateMutation(mutation);
        if (mutation.isEmpty()) {
            debug_trace.logf(
                "config",
                "settings operation={s} path_category=user_settings scope={s} mutation_mode={s} outcome=unchanged error=none",
                .{ operation, @tagName(mutation.scope()), mutation_mode },
            );
            return .unchanged;
        }

        var lock = io_mod.acquireTimedAdvisoryLock(&self.durable_home.?, profile_paths.settings_lock_file_name, lock_deadline_ms) catch |err| {
            self.last_failed_path = .lock;
            return switch (err) {
                error.LockBusy => error.SettingsLockBusy,
                error.LockUnsupported => error.SettingsLockUnsupported,
                else => err,
            };
        };
        defer lock.release();

        var attempt: usize = 0;
        while (attempt < 3) : (attempt += 1) {
            var primary = try self.loadRawPrimary(alloc);
            defer primary.deinit(alloc);

            const existing = switch (primary) {
                .absent => null,
                .oversized => return error.SettingsPrimaryTooLarge,
                .bytes => |bytes| bytes,
            };

            const original_fingerprint = fingerprintOptional(existing);
            var arena_state = std.heap.ArenaAllocator.init(alloc);
            defer mem_utils.deinit_arena(arena_state);
            const arena = arena_state.allocator();

            var root = if (existing) |bytes|
                (std.json.parseFromSlice(std.json.Value, arena, bytes, .{}) catch {
                    self.copyCorruptBestEffort(alloc, bytes);
                    return error.InvalidSettingsFormat;
                }).value
            else
                std.json.Value{ .object = .empty };
            if (root != .object) {
                if (existing) |bytes| self.copyCorruptBestEffort(alloc, bytes);
                return error.InvalidSettingsFormat;
            }

            const application = try applyMutationToRoot(arena, &root, mutation);
            if (!application.changed) {
                debug_trace.logf(
                    "config",
                    "settings operation={s} path_category=user_settings scope={s} mutation_mode={s} outcome=unchanged error=none",
                    .{ operation, @tagName(mutation.scope()), mutation_mode },
                );
                return .unchanged;
            }

            const candidate = try serializeJson(alloc, root);
            defer alloc.free(candidate);
            if (candidate.len > max_settings_bytes) return error.SettingsTooLarge;
            try validateCandidate(alloc, candidate, mutation);

            if (self.forced_fingerprint_conflicts > 0) {
                self.forced_fingerprint_conflicts -= 1;
                continue;
            }

            var latest = try self.loadRawPrimary(alloc);
            defer latest.deinit(alloc);
            const latest_bytes = switch (latest) {
                .absent => null,
                .oversized => return error.SettingsPrimaryTooLarge,
                .bytes => |bytes| bytes,
            };
            const latest_fingerprint = fingerprintOptional(latest_bytes);
            if (!std.mem.eql(u8, &original_fingerprint, &latest_fingerprint)) continue;

            if (existing) |bytes| self.createBackupBestEffort(alloc, bytes);

            var precommit = try self.loadRawPrimary(alloc);
            defer precommit.deinit(alloc);
            const precommit_bytes = switch (precommit) {
                .absent => null,
                .oversized => return error.SettingsPrimaryTooLarge,
                .bytes => |bytes| bytes,
            };
            const precommit_fingerprint = fingerprintOptional(precommit_bytes);
            if (!std.mem.eql(u8, &original_fingerprint, &precommit_fingerprint)) continue;

            const durable_ops = if (self.fail_parent_sync_after_rename)
                io_mod.DurableOps{ .ctx = self, .sync_dir = failStoreParentSync }
            else
                io_mod.DurableOps{};
            io_mod.durableReplaceVerifiedWithOps(
                alloc,
                &self.durable_home.?,
                "settings.json",
                candidate,
                durable_ops,
            ) catch |err| switch (err) {
                error.DurableReplacePostRenameFailed => return error.SettingsCommitIndeterminate,
                error.DurableReplacePreRenameFailed => return error.SettingsCommitFailed,
                else => return err,
            };
            self.commit_count += 1;
            debug_trace.logf(
                "config",
                "settings operation={s} path_category=user_settings scope={s} mutation_mode={s} outcome=committed error=none",
                .{ operation, @tagName(mutation.scope()), mutation_mode },
            );
            return .{ .committed = .{
                .scope = mutation.scope(),
                .authority_reduced = application.authority_reduced,
            } };
        }
        return error.SettingsConcurrentModification;
    }

    pub fn failedPath(self: *const Store) SavePath {
        return self.last_failed_path;
    }

    pub fn takeFailureCleanup(_: *Store) LegacyCleanup {
        return .{};
    }

    pub fn readPrimaryForTest(self: *Store, alloc: Allocator) ![]u8 {
        var raw = try self.loadRawPrimary(alloc);
        defer raw.deinit(alloc);
        return switch (raw) {
            .bytes => |bytes| blk: {
                raw = .absent;
                break :blk bytes;
            },
            .absent => error.FileNotFound,
            .oversized => error.SettingsPrimaryTooLarge,
        };
    }

    pub fn primaryStatForTest(self: *Store) !std.Io.File.Stat {
        const dir = self.durable_home orelse return error.FileNotFound;
        return dir.dir.statFile(io_mod.getIo(), "settings.json", .{ .follow_symlinks = false });
    }

    pub fn commitCountForTest(self: *const Store) usize {
        return self.commit_count;
    }

    pub fn forceFingerprintConflictsForTest(self: *Store, count: usize) void {
        self.forced_fingerprint_conflicts = count;
    }

    pub fn failParentSyncAfterRenameForTest(self: *Store) void {
        self.fail_parent_sync_after_rename = true;
    }

    pub fn newestValidBackupPath(self: *Store, alloc: Allocator) !?[]u8 {
        if (self.durable_home == null) return null;
        var backups = self.durable_home.?.dir.openDir(io_mod.getIo(), profile_paths.backups_dir_name, .{
            .iterate = true,
            .follow_symlinks = false,
        }) catch |err| switch (err) {
            error.FileNotFound => return null,
            error.NotDir, error.SymLinkLoop => return error.DurablePathUnsafe,
            else => return err,
        };
        defer backups.close(io_mod.getIo());

        var names: std.ArrayList([]u8) = .empty;
        defer {
            for (names.items) |name| alloc.free(name);
            names.deinit(alloc);
        }
        var iterator = backups.iterate();
        while (try iterator.next(io_mod.getIo())) |entry| {
            if (!std.mem.startsWith(u8, entry.name, "settings.json.backup.")) continue;
            if (parseBackupTimestamp(entry.name) == null) continue;
            try names.append(alloc, try alloc.dupe(u8, entry.name));
        }
        sort_utils.sort([]u8, names.items, {}, struct {
            fn lessThan(_: void, lhs: []u8, rhs: []u8) bool {
                return backupNameNewerThan(lhs, rhs);
            }
        }.lessThan);

        for (names.items) |name| {
            const stat = backups.statFile(io_mod.getIo(), name, .{ .follow_symlinks = false }) catch continue;
            if (stat.kind != .file or stat.nlink != 1 or stat.size > max_settings_bytes) continue;
            var file = backups.openFile(io_mod.getIo(), name, .{
                .allow_directory = false,
                .follow_symlinks = false,
                .resolve_beneath = true,
            }) catch continue;
            defer file.close(io_mod.getIo());
            const bytes = io_mod.readFileToEnd(alloc, &file, max_settings_bytes + 1) catch continue;
            defer alloc.free(bytes);
            var parsed = std.json.parseFromSlice(std.json.Value, alloc, bytes, .{}) catch continue;
            defer parsed.deinit();
            if (parsed.value != .object) continue;
            return try std.Io.Dir.path.join(alloc, &.{ self.display_root, profile_paths.backups_dir_name, name });
        }
        return null;
    }

    fn loadRawPrimary(self: *Store, alloc: Allocator) !RawPrimary {
        if (self.durable_home == null) return .absent;
        const zio = io_mod.getIo();
        const open_mode: std.Io.Dir.OpenFileOptions.Mode =
            if (self.mode == .writable) .read_write else .read_only;
        var file = io_mod.openExistingRegularFile(
            self.durable_home.?.dir,
            "settings.json",
            open_mode,
        ) catch |err| switch (err) {
            error.FileNotFound => return .absent,
            error.SymLinkLoop, error.IsDir, error.NotDir => return error.DurablePathUnsafe,
            else => return err,
        };
        defer file.close(zio);

        const stat = try file.stat(zio);
        try io_mod.verifyOpenedRegularFile(stat, open_mode);
        if (self.mode == .writable) {
            file.setPermissions(zio, std.Io.File.Permissions.fromMode(0o600)) catch {
                return error.PrivateStatePermissionsUnsupported;
            };
        }
        const verified_stat = if (self.mode == .writable) try file.stat(zio) else stat;
        var primary_mode = verified_stat.permissions.toMode() & 0o777;
        if (self.mode == .writable and primary_mode != 0o600) {
            return error.PrivateStatePermissionsUnsupported;
        }
        if (self.mode == .read_only and self.tighten_loose_modes and io_mod.othersCanWrite(.fromMode(primary_mode))) {
            file.setPermissions(zio, io_mod.withoutOthersWrite(.fromMode(primary_mode))) catch {
                return error.PrivateStatePermissionsUnsupported;
            };
            primary_mode = (try file.stat(zio)).permissions.toMode() & 0o777;
            self.tightened.settings = true;
        }
        if (self.mode == .read_only and io_mod.othersCanWrite(.fromMode(primary_mode))) {
            return error.PrivateStatePermissionsUnsupported;
        }
        if (verified_stat.size > max_settings_bytes) return .oversized;
        return .{ .bytes = try io_mod.readFileToEndPassingCancel(alloc, &file, max_settings_bytes + 1) };
    }

    fn createBackupBestEffort(self: *Store, alloc: Allocator, bytes: []const u8) void {
        self.createSequencedCopy(alloc, "backup", bytes, backup_keep_count) catch |err| {
            debug_trace.logf("config", "settings backup skipped err={s}", .{@errorName(err)});
        };
    }

    fn copyCorruptBestEffort(self: *Store, alloc: Allocator, bytes: []const u8) void {
        self.createSequencedCopy(alloc, "corrupt", bytes, corrupt_keep_count) catch |err| {
            debug_trace.logf("config", "settings corrupt copy skipped err={s}", .{@errorName(err)});
        };
    }

    fn createSequencedCopy(
        self: *Store,
        alloc: Allocator,
        kind: []const u8,
        bytes: []const u8,
        keep_count: usize,
    ) !void {
        var backups = try io_mod.openOrCreateVerifiedPrivateDir(&self.durable_home.?, profile_paths.backups_dir_name);
        defer backups.close();
        if (std.mem.eql(u8, kind, "corrupt") and try containsCopyWithFingerprint(alloc, backups.dir, kind, bytes)) return;

        const sequence = try nextBackupSequence(backups.dir);
        var random_bytes: [16]u8 = undefined;
        io_mod.getIo().random(&random_bytes);
        const random_hex = std.fmt.bytesToHex(random_bytes, .lower);
        const name = try fmt_rt.allocPrint(
            alloc,
            "settings.json.{s}.{d}-{x:0>16}-{s}",
            .{ kind, io_mod.milliTimestamp(), sequence, random_hex },
        );
        defer alloc.free(name);
        try io_mod.durableReplaceVerified(alloc, &backups, name, bytes);
        try pruneSequencedCopies(alloc, backups.dir, kind, keep_count);
    }
};

fn failStoreParentSync(_: ?*anyopaque, _: std.Io.Dir) anyerror!void {
    return error.InjectedParentSyncFailure;
}

fn validateWorkspaceRoot(workspace_root: []const u8) !void {
    if (workspace_root.len == 0 or workspace_root.len > std.Io.Dir.max_path_bytes) return error.InvalidDurableField;
    if (!std.Io.Dir.path.isAbsolute(workspace_root) or !std.unicode.utf8ValidateSlice(workspace_root)) {
        return error.InvalidDurableField;
    }
}

fn validateMutation(mutation: SettingsMutation) !void {
    switch (mutation) {
        .user => |patch| try validateUserPatch(patch),
        .project_mcp => |project_mcp| {
            try validateWorkspaceRoot(project_mcp.workspace_root);
            switch (project_mcp.action) {
                .approve, .reject => |name| {
                    if (name.len == 0 or name.len > 1024 or
                        !std.unicode.utf8ValidateSlice(name) or
                        std.mem.findScalar(u8, name, 0) != null)
                    {
                        return error.InvalidDurableField;
                    }
                },
                .reset => {},
            }
        },
    }
}

pub const validateModel = durable_model.validate;

fn validateUserPatch(patch: UserSettingsPatch) !void {
    return validateUserPatchFor(patch, experiment_build.included);
}

fn validateUserPatchFor(patch: UserSettingsPatch, comptime include_experiments: bool) !void {
    if (patch.model_preference) |preference| try validateModel(preference.model);
    if (patch.theme) |theme| {
        const value = themes.parseValue(theme) orelse return error.InvalidSettingsFormat;
        if (value == .named and !themes.validThemeName(value.named)) return error.InvalidSettingsFormat;
    }
    if (comptime include_experiments) {
        if (patch.sandbox_team) |team| {
            if (!settings_keys.fitsText(.resource_name, team)) return error.InvalidSettingsFormat;
        }
        if (patch.sandbox_project) |project| {
            if (!settings_keys.fitsText(.resource_name, project)) return error.InvalidSettingsFormat;
        }
    } else if (patch.sandbox_team != null or
        patch.sandbox_project != null or
        patch.experimental_hooks != null or
        patch.experimental_sandbox_execution != null or
        patch.experimental_monitor != null or
        patch.experimental_intercom != null or
        patch.experimental_respond_style_short != null or
        patch.experimental_mods != null or
        patch.experimental_inline_tool_images != null or
        patch.experimental_child_cooperation != null or
        patch.experimental_remove_env_secrets != null or
        patch.experimental_provider_usage != null or
        patch.experimental_live_steering != null)
    {
        return error.InvalidSettingsFormat;
    }
    if (patch.max_tool_result_bytes) |bytes| {
        if (bytes < tool_result_limits.min_configured_tool_result_bytes) return error.InvalidSettingsFormat;
    }
    if (patch.auto_compact_percent) |percent| {
        if (!compactor.isValidPercent(percent)) return error.InvalidSettingsFormat;
    }
    if (patch.tool_placement) |entry| {
        if (tool_placement.Tool.parse(entry.tool) == null or tool_placement.Placement.parse(entry.placement) == null) {
            return error.InvalidSettingsFormat;
        }
    }
    if (patch.shortcut) |shortcut| {
        var buffer: [max_shortcut_key_bytes]u8 = undefined;
        if (shortcutKeyText(shortcut, &buffer) == null) return error.InvalidSettingsFormat;
    }
    if (patch.remove) |path| {
        if (!removablePathFor(path, include_experiments)) return error.InvalidSettingsFormat;
    }
}

fn removablePathFor(any_path: []const u8, comptime include_experiments: bool) bool {
    const key_list = comptime settings_keys.keysFor(include_experiments);
    const path = settings_keys.currentPath(any_path);
    if (settings_keys.unknownPartFor(path, include_experiments) != null) return false;
    const dot = std.mem.findScalar(u8, path, '.');
    const key = settings_keys.findIn(&key_list, path[0 .. dot orelse path.len]) orelse return false;
    // A map's entries are free-form; only a tool's placement is one fx sets.
    if (key.map) return tool_placement.toolOfKey(path) != null;
    return dot == null or key.children().len > 0;
}

/// Removes `path`, under its current name, and reports whether it was set. A
/// parent object left empty goes too, and clearing `fast_mode` drops the
/// fx-managed `fast_mode_model_bound` that belongs to it.
fn removePath(object: *std.json.ObjectMap, any_path: []const u8) bool {
    const path = settings_keys.currentPath(any_path);
    const dot = std.mem.findScalar(u8, path, '.') orelse {
        const removed = object.orderedRemove(path);
        if (removed and std.mem.eql(u8, path, "fast_mode")) _ = object.orderedRemove("fast_mode_model_bound");
        return removed;
    };
    return removeChild(object, path[0..dot], path[dot + 1 ..]);
}

/// Remove the old spelling before renaming the group so clearing an invalid
/// switch still counts as a change.
fn removeOlderSpelling(root: *std.json.ObjectMap, any_path: []const u8) bool {
    const path = settings_keys.currentPath(any_path);
    const dot = std.mem.findScalar(u8, path, '.');
    const older = settings_keys.olderName(path[0 .. dot orelse path.len]) orelse return false;
    const at = dot orelse return root.orderedRemove(older);
    const removed = removeChild(root, older, path[at + 1 ..]);
    return if (std.mem.eql(u8, path, "status_line.folder")) removeChild(root, older, "workspace") or removed else removed;
}

fn removeChild(object: *std.json.ObjectMap, parent_key: []const u8, child: []const u8) bool {
    const parent = object.getPtr(parent_key) orelse return false;
    if (parent.* != .object) return false;
    if (!parent.object.orderedRemove(child)) return false;
    if (parent.object.count() == 0) _ = object.orderedRemove(parent_key);
    return true;
}

/// Longest key under `shortcuts`, in bytes. The shortcut map owns the limit;
/// this store reads it from there.
const max_shortcut_key_bytes = shortcut_rules.max_key_bytes;

/// A key that names one `shortcuts` entry: printable ASCII without spaces. A
/// dot is allowed, since a chord may be `ctrl+.`: the key is stored as one JSON
/// object key, never as a path, so it can't reach a sibling entry. The caller
/// spells the key canonically before it gets here.
fn validShortcutKey(key: []const u8) bool {
    if (key.len == 0 or key.len > max_shortcut_key_bytes) return false;
    for (key) |byte| {
        if (!std.ascii.isPrint(byte) or byte == ' ') return false;
    }
    return true;
}

/// The entry name a patch writes: its chord spelled canonically into `buffer`,
/// or its raw key when no chord is set. Null for a raw key that isn't valid.
fn shortcutKeyText(patch: ShortcutPatch, buffer: *[max_shortcut_key_bytes]u8) ?[]const u8 {
    if (patch.chord) |chord| return chord.format(buffer);
    return if (validShortcutKey(patch.key)) patch.key else null;
}

/// Whether one existing key is the entry a patch names: the same chord in any
/// spelling, or the exact raw name for a patch that carries no chord.
fn keyNamesPatch(key: []const u8, patch: ShortcutPatch) bool {
    if (patch.chord) |chord| {
        const parsed = shortcut_rules.Chord.parseChecked(key) catch |err| switch (err) {
            error.Malformed => return false,
            error.Reserved => return reservedNameIs(key, chord),
        };
        return parsed.eql(chord);
    }
    return std.mem.eql(u8, key, patch.key);
}

/// Whether a reserved key's text spells `chord`'s canonical name in any case.
/// The chord module parses case-insensitively, so this is exact: a key that
/// spells the name of a non-reserved chord can't be reserved.
fn reservedNameIs(key: []const u8, chord: shortcut_rules.Chord) bool {
    var buffer: [max_shortcut_key_bytes]u8 = undefined;
    const name = chord.format(&buffer) orelse return false;
    return std.ascii.eqlIgnoreCase(key, name);
}

/// The JSON value a set writes: a command line as a string, or a preset parsed
/// from its JSON text, so a malformed preset never reaches the file.
fn actionValue(arena: Allocator, patch: ShortcutPatch) !std.json.Value {
    if (patch.command) |command| return .{ .string = try arena.dupe(u8, command) };
    return std.json.parseFromSliceLeaky(std.json.Value, arena, patch.action_json.?, .{}) catch error.InvalidSettingsFormat;
}

/// Adds or removes one `shortcuts` entry in the fresh file, under the lock.
/// A set refuses a key that already names the chord, in any spelling; a removal
/// removes every key that names it and changes nothing when there is none.
/// Either way the whole object must pass the caller's check, so a write never
/// leaves an invalid map behind.
fn applyShortcutPatch(arena: Allocator, root: *std.json.ObjectMap, patch: ShortcutPatch) !bool {
    var buffer: [max_shortcut_key_bytes]u8 = undefined;
    const key = shortcutKeyText(patch, &buffer) orelse return error.InvalidSettingsFormat;
    if (root.get("shortcuts")) |value| {
        if (value != .object) return error.ShortcutsMalformed;
    }
    if (patch.action_json != null or patch.command != null) {
        if (!root.contains("shortcuts")) try root.put(arena, "shortcuts", .{ .object = .empty });
        const shortcut_entries = root.getPtr("shortcuts").?;
        for (shortcut_entries.object.keys()) |existing| {
            if (keyNamesPatch(existing, patch)) return error.ShortcutOccupied;
        }
        try shortcut_entries.object.put(arena, try arena.dupe(u8, key), try actionValue(arena, patch));
    } else {
        const shortcut_entries = root.getPtr("shortcuts") orelse return false;
        var removed = false;
        var found = true;
        while (found) {
            found = false;
            for (shortcut_entries.object.keys()) |existing| {
                if (!keyNamesPatch(existing, patch)) continue;
                _ = shortcut_entries.object.orderedRemove(existing);
                removed = true;
                found = true;
                break;
            }
        }
        if (!removed) return false;
        // An empty map is the same as no map, so the last unset drops the key.
        if (shortcut_entries.object.count() == 0) {
            _ = root.orderedRemove("shortcuts");
            return true;
        }
    }
    if (!patch.check(root.get("shortcuts").?)) return error.ShortcutInvalid;
    return true;
}

test "plain preference patches write their keys and report no change when equal" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();

    var root = try std.json.parseFromSliceLeaky(std.json.Value, arena.allocator(), "{\"theme\":\"dark\"}", .{});
    const patch: UserSettingsPatch = .{
        .theme = "dark",
        .auto_upgrade = false,
        .rex_resume_rule = false,
        .max_agent_steps = 40,
        .max_tool_result_bytes = 4096,
        .auto_compact_percent = 70,
        .provider_strict = true,
        .context = false,
        .cache_warming = false,
    };
    const first = try applyUserPatchToRoot(arena.allocator(), &root, patch);
    try std.testing.expect(first.changed);
    try std.testing.expect(!root.object.get("cache_warming").?.bool);
    try std.testing.expectEqual(false, root.object.get("auto_upgrade").?.bool);
    try std.testing.expectEqual(false, root.object.get("rex_resume_rule").?.bool);
    try std.testing.expectEqual(@as(i64, 40), root.object.get("max_agent_steps").?.integer);
    try std.testing.expectEqual(@as(i64, 4096), root.object.get("max_tool_result_bytes").?.integer);
    try std.testing.expectEqual(@as(i64, 70), root.object.get("auto_compact_percent").?.integer);
    try std.testing.expect(root.object.get("provider_strict").?.bool);
    try std.testing.expect(!root.object.get("context").?.bool);

    const again = try applyUserPatchToRoot(arena.allocator(), &root, patch);
    try std.testing.expect(!again.changed);
}

test "removing a plain preference clears it and an emptied parent" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();

    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"fast_mode\":true,\"fast_mode_model_bound\":true,\"status_line\":{\"context\":true},\"sound\":{\"max\":true,\"turn_end\":true}}",
        .{},
    );
    try std.testing.expect((try applyUserPatchToRoot(arena.allocator(), &root, .{ .remove = "fast_mode" })).changed);
    try std.testing.expect(!root.object.contains("fast_mode") and !root.object.contains("fast_mode_model_bound"));

    try std.testing.expect((try applyUserPatchToRoot(arena.allocator(), &root, .{ .remove = "status_line.context" })).changed);
    try std.testing.expect(!root.object.contains("status_line"));

    try std.testing.expect((try applyUserPatchToRoot(arena.allocator(), &root, .{ .remove = "sound.max" })).changed);
    try std.testing.expect(root.object.get("sound").?.object.contains("turn_end"));

    try std.testing.expect(!(try applyUserPatchToRoot(arena.allocator(), &root, .{ .remove = "theme" })).changed);
}

test "plain preference patches reject values the parser would refuse" {
    try validateUserPatch(.{ .theme = "light" });
    try validateUserPatch(.{ .theme = "my-theme.v2" });
    try validateUserPatch(.{ .remove = "status_line.folder" });
    const bad = [_]UserSettingsPatch{
        .{ .theme = "" },
        .{ .theme = "../escape" },
        .{ .max_tool_result_bytes = 10 },
        .{ .auto_compact_percent = 95 },
        .{ .remove = "models" },
        .{ .remove = "models.codex" },
        .{ .remove = "workspaces" },
        .{ .remove = "additional_directories" },
        .{ .remove = "permission_mode" },
        .{ .remove = "permission" },
        .{ .remove = "review_model" },
        .{ .remove = "yolo_acknowledged" },
        .{ .remove = "status_line.contxt" },
        .{ .remove = "fast_mdoe" },
    };
    for (bad) |patch| try std.testing.expectError(error.InvalidSettingsFormat, validateUserPatch(patch));
}

test "clearing the credential choice removes the key rather than blanking it" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();

    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"model\":\"m\",\"credential_source\":\"fx_login\"}",
        .{},
    );
    var application = try applyUserPatchToRoot(arena.allocator(), &root, .{ .clear_credential_source = true });
    try std.testing.expect(application.changed);
    try std.testing.expect(!root.object.contains("credential_source"));
    try std.testing.expect(root.object.contains("model"));

    application = try applyUserPatchToRoot(arena.allocator(), &root, .{ .clear_credential_source = true });
    try std.testing.expect(!application.changed);
}

test "ultrafast user patch writes a profile-owned bool" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var parsed = try std.json.parseFromSlice(std.json.Value, arena.allocator(), "{}", .{});
    defer parsed.deinit();
    var root = parsed.value;

    const application = try applyUserPatchToRoot(arena.allocator(), &root, .{ .ultrafast_mode = false });
    try std.testing.expect(application.changed);
    try std.testing.expect(!root.object.get("ultrafast_mode").?.bool);
}

test "collapse tool calls user patch writes the profile preference" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var parsed = try std.json.parseFromSlice(std.json.Value, arena.allocator(), "{}", .{});
    defer parsed.deinit();
    var root = parsed.value;

    const application = try applyUserPatchToRoot(arena.allocator(), &root, .{ .collapse_tool_calls = true });
    try std.testing.expect(application.changed);
    try std.testing.expect(root.object.get("collapse_tool_calls").?.bool);
}

test "message background user patch writes the profile preference" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var parsed = try std.json.parseFromSlice(std.json.Value, arena.allocator(), "{}", .{});
    defer parsed.deinit();
    var root = parsed.value;

    const on = try applyUserPatchToRoot(arena.allocator(), &root, .{ .message_background = true });
    try std.testing.expect(on.changed);
    try std.testing.expect(root.object.get("message_background").?.bool);
    const off = try applyUserPatchToRoot(arena.allocator(), &root, .{ .message_background = false });
    try std.testing.expect(off.changed);
    try std.testing.expect(!root.object.get("message_background").?.bool);
}

test "provider patch writes one bounded provider model collection" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();

    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"model\":\"gateway/model\"}",
        .{},
    );
    const application = try applyUserPatchToRoot(arena.allocator(), &root, .{
        .provider = .codex,
        .model_preference = .{ .provider = .codex, .model = "gpt-5.4-mini" },
    });
    try std.testing.expect(application.changed);
    try std.testing.expectEqualStrings("gateway/model", root.object.get("model").?.string);
    try std.testing.expectEqualStrings("codex", root.object.get("provider").?.string);
    try std.testing.expectEqualStrings("gpt-5.4-mini", root.object.get("models").?.object.get("codex").?.string);
    try std.testing.expect(!root.object.contains("codex_model"));
    try std.testing.expectEqual(model_provider.ProviderId.codex, model_provider.parse(root.object.get("provider").?.string).?);
}

test "model and fast patch binds the fast preference atomically" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();

    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"models\":{\"gateway\":\"provider/old\"},\"fast_mode\":true}",
        .{},
    );
    _ = try applyUserPatchToRoot(arena.allocator(), &root, .{
        .model_preference = .{ .provider = .gateway, .model = "provider/fast-toggle" },
        .fast_mode = true,
    });
    const binding = root.object.get("fast_mode_model_bound");
    try std.testing.expect(binding != null);
    try std.testing.expect(binding.?.bool);

    _ = try applyUserPatchToRoot(arena.allocator(), &root, .{
        .model_preference = .{ .provider = .gateway, .model = "provider/default" },
    });
    try std.testing.expect(!root.object.contains("fast_mode_model_bound"));
}

fn applyMutationToRoot(
    arena: Allocator,
    root: *std.json.Value,
    mutation: SettingsMutation,
) !PatchApplication {
    const older_removed = switch (mutation) {
        .user => |patch| if (patch.remove) |path| removeOlderSpelling(&root.object, path) else false,
        else => false,
    };
    // Renamed first, so the mutation sees each value where fx reads it. The
    // rename alone is not a change: a save that changes nothing writes nothing.
    try renameOlderSettings(arena, &root.object);
    const retired_settings_removed = removeRetiredPresentationSettings(&root.object);
    var application = try switch (mutation) {
        .user => |patch| applyUserPatchToRoot(arena, root, patch),
        .project_mcp => |project_mcp| applyProjectMcpMutationToRoot(arena, root, project_mcp),
    };
    application.changed = application.changed or retired_settings_removed or older_removed;
    return application;
}

fn applyUserPatchToRoot(
    arena: Allocator,
    root: *std.json.Value,
    patch: UserSettingsPatch,
) !PatchApplication {
    return applyUserPatchToRootFor(arena, root, patch, experiment_build.included);
}

fn applyUserPatchToRootFor(
    arena: Allocator,
    root: *std.json.Value,
    patch: UserSettingsPatch,
    comptime include_experiments: bool,
) !PatchApplication {
    var application = PatchApplication{};
    if (patch.model_preference) |preference| {
        application.changed = try putModelPreference(arena, &root.object, preference) or application.changed;
    }
    if (patch.provider) |value| application.changed = try putString(arena, &root.object, "provider", value.label()) or application.changed;
    if (patch.credential_source) |value| application.changed = try putString(arena, &root.object, "credential_source", @tagName(value)) or application.changed;
    if (patch.clear_credential_source and root.object.contains("credential_source")) {
        _ = root.object.orderedRemove("credential_source");
        application.changed = true;
    }
    if (patch.effort) |value| application.changed = try putString(arena, &root.object, "effort", value.label()) or application.changed;
    if (patch.fast_mode) |value| application.changed = try putBool(arena, &root.object, "fast_mode", value) or application.changed;
    if (patch.ultrafast_mode) |value| application.changed = try putBool(arena, &root.object, "ultrafast_mode", value) or application.changed;
    if (patch.model_preference != null and patch.fast_mode != null) {
        application.changed = try putBool(arena, &root.object, "fast_mode_model_bound", true) or application.changed;
    } else if ((patch.model_preference != null or patch.fast_mode != null) and root.object.contains("fast_mode_model_bound")) {
        _ = root.object.orderedRemove("fast_mode_model_bound");
        application.changed = true;
    }
    if (patch.slash_menu_categories) |value| application.changed = try putBool(arena, &root.object, "slash_menu_categories", value) or application.changed;
    if (patch.collapse_tool_calls) |value| application.changed = try putBool(arena, &root.object, "collapse_tool_calls", value) or application.changed;
    if (patch.update_channel) |value| application.changed = try putString(arena, &root.object, "update_channel", value.label()) or application.changed;
    if (patch.session_titles) |value| application.changed = try putBool(arena, &root.object, "session_titles", value) or application.changed;

    if (patch.prompt_history_enabled) |enabled| {
        var prompt_history = if (root.object.getPtr("prompt_history")) |value| blk: {
            if (value.* != .object) return error.InvalidSettingsFormat;
            break :blk value;
        } else blk: {
            try root.object.put(arena, "prompt_history", .{ .object = .empty });
            break :blk root.object.getPtr("prompt_history").?;
        };
        application.changed = try putBool(arena, &prompt_history.object, "enabled", enabled) or application.changed;
    }

    if (comptime include_experiments) {
        for ([_]struct { name: []const u8, enabled: ?bool }{
            .{ .name = "hooks", .enabled = patch.experimental_hooks },
            .{ .name = "intercom", .enabled = patch.experimental_intercom },
            .{ .name = "sandbox_execution", .enabled = patch.experimental_sandbox_execution },
            .{ .name = "respond_style_short", .enabled = patch.experimental_respond_style_short },
            .{ .name = "mods", .enabled = patch.experimental_mods },
            .{ .name = "inline_tool_images", .enabled = patch.experimental_inline_tool_images },
            .{ .name = "child_cooperation", .enabled = patch.experimental_child_cooperation },
            .{ .name = "remove_env_secrets", .enabled = patch.experimental_remove_env_secrets },
            .{ .name = "provider_usage", .enabled = patch.experimental_provider_usage },
            .{ .name = "live_steering", .enabled = patch.experimental_live_steering },
            .{ .name = "monitor", .enabled = if (host_target.is_wasm) null else patch.experimental_monitor },
        }) |setting| {
            const enabled = setting.enabled orelse continue;
            var experimental = if (root.object.getPtr("experimental")) |value| blk: {
                if (value.* != .object) return error.InvalidSettingsFormat;
                break :blk value;
            } else blk: {
                try root.object.put(arena, "experimental", .{ .object = .empty });
                break :blk root.object.getPtr("experimental").?;
            };
            application.changed = try putBool(arena, &experimental.object, setting.name, enabled) or application.changed;
        }
    }

    if (patch.statusline_item) |item_patch| {
        const statusline = try ensureGroup(arena, &root.object, "status_line", &application.changed);
        application.changed = try putBool(arena, statusline, @tagName(item_patch.item), item_patch.enabled) or application.changed;
    }

    if (patch.notification_turn_end != null or
        patch.notification_attention_required != null or
        patch.notification_max != null)
    {
        const notifications = try ensureGroup(arena, &root.object, "sound", &application.changed);
        if (patch.notification_turn_end) |enabled| {
            application.changed = try putBool(arena, notifications, "turn_end", enabled) or application.changed;
        }
        if (patch.notification_attention_required) |enabled| {
            application.changed = try putBool(arena, notifications, "attention_required", enabled) or application.changed;
        }
        if (patch.notification_max) |enabled| {
            application.changed = try putBool(arena, notifications, "max", enabled) or application.changed;
        }
    }
    if (patch.theme) |value| application.changed = try putString(arena, &root.object, "theme", value) or application.changed;
    if (comptime include_experiments) {
        if (patch.sandbox_team) |value| application.changed = try putString(arena, &root.object, "sandbox_team", value) or application.changed;
        if (patch.sandbox_project) |value| application.changed = try putString(arena, &root.object, "sandbox_project", value) or application.changed;
    }
    if (patch.auto_upgrade) |value| application.changed = try putBool(arena, &root.object, "auto_upgrade", value) or application.changed;
    if (patch.rex_resume_rule) |value| application.changed = try putBool(arena, &root.object, "rex_resume_rule", value) or application.changed;
    if (patch.max_agent_steps) |value| application.changed = try putInteger(arena, &root.object, "max_agent_steps", value) or application.changed;
    if (patch.max_tool_result_bytes) |value| application.changed = try putInteger(arena, &root.object, "max_tool_result_bytes", value) or application.changed;
    if (patch.auto_compact_percent) |value| application.changed = try putInteger(arena, &root.object, "auto_compact_percent", value) or application.changed;
    if (patch.provider_strict) |value| application.changed = try putBool(arena, &root.object, "provider_strict", value) or application.changed;
    if (patch.context) |value| application.changed = try putBool(arena, &root.object, "context", value) or application.changed;
    if (patch.cache_warming) |value| application.changed = try putBool(arena, &root.object, "cache_warming", value) or application.changed;
    if (patch.rex_session_rename) |value| application.changed = try putBool(arena, &root.object, "rex_session_rename", value) or application.changed;
    if (patch.message_background) |value| application.changed = try putBool(arena, &root.object, "message_background", value) or application.changed;
    if (patch.tool_placement) |entry| {
        const placements = if (root.object.getPtr("tool_placement")) |value| blk: {
            if (value.* != .object) return error.InvalidSettingsFormat;
            break :blk value;
        } else blk: {
            try root.object.put(arena, "tool_placement", .{ .object = .empty });
            break :blk root.object.getPtr("tool_placement").?;
        };
        application.changed = try putString(arena, &placements.object, entry.tool, entry.placement) or application.changed;
    }
    if (patch.shortcut) |shortcut| application.changed = try applyShortcutPatch(arena, &root.object, shortcut) or application.changed;
    if (patch.remove) |path| application.changed = removePath(&root.object, path) or application.changed;
    return application;
}

/// Rename profile settings as fx reads them. Current values win and the
/// older group fills the gaps. An older group replaces a non-object value
/// because fx ignored that value when loading the profile.
fn renameOlderSettings(arena: Allocator, object: *std.json.ObjectMap) !void {
    if (object.getPtr("status_line")) |group| {
        if (group.* == .object) {
            if (group.object.fetchOrderedRemove("workspace")) |older| {
                if (!group.object.contains("folder")) try group.object.put(arena, "folder", older.value);
            }
        }
    }
    for (settings_keys.keys) |key| {
        const current = key.renamedTo() orelse continue;
        const older = (object.fetchOrderedRemove(key.name) orelse continue).value;
        const kept = object.getPtr(current);
        if (older != .object) {
            if (kept == null) try object.put(arena, current, older);
            continue;
        }
        if (kept) |value| {
            if (value.* == .object) {
                try mergeOlderGroup(arena, key, older.object, &value.object);
                continue;
            }
        }
        var group: std.json.ObjectMap = .empty;
        try mergeOlderGroup(arena, key, older.object, &group);
        // A group left with nothing is not written.
        if (group.count() == 0) continue;
        if (kept) |value| {
            value.* = .{ .object = group };
        } else {
            try object.put(arena, current, .{ .object = group });
        }
    }
}

/// Copies each child of the older group that `group` lacks into `group`. A bad
/// switch (`settings_keys.badOlderSwitch`) is left out: fx ignored it under
/// the older name, and under the current name it would make fx refuse the
/// whole file. The backup the save writes keeps it.
fn mergeOlderGroup(arena: Allocator, key: settings_keys.Key, older: std.json.ObjectMap, group: *std.json.ObjectMap) !void {
    var children = older.iterator();
    while (children.next()) |child| {
        const name = key.visibleChild(older, child.key_ptr.*, group.*) orelse continue;
        if (settings_keys.badOlderSwitch(key, name, child.value_ptr.*)) {
            debug_trace.logf("config", "dropping {s}.{s} while renaming {s}: not true or false", .{ key.name, child.key_ptr.*, key.name });
            continue;
        }
        try group.put(arena, name, child.value_ptr.*);
    }
}

fn removeRetiredPresentationSettings(root: *std.json.ObjectMap) bool {
    var changed = false;
    inline for (&.{ "input_appearance", "maxxing_mode" }) |key| {
        if (root.contains(key)) {
            _ = root.orderedRemove(key);
            changed = true;
        }
    }
    return changed;
}

fn removeWorkspaceIfEmpty(root: *std.json.Value, workspace_root: []const u8) void {
    const workspaces = root.object.getPtr("workspaces") orelse return;
    if (workspaces.* != .object) return;
    const workspace = workspaces.object.get(workspace_root) orelse return;
    if (workspace != .object or workspace.object.count() != 0) return;
    _ = workspaces.object.orderedRemove(workspace_root);
    if (workspaces.object.count() == 0) _ = root.object.orderedRemove("workspaces");
}

fn applyProjectMcpMutationToRoot(
    arena: Allocator,
    root: *std.json.Value,
    mutation: ProjectMcpMutation,
) !PatchApplication {
    const existing_workspace = if (root.object.get("workspaces")) |workspaces|
        if (workspaces == .object) workspaces.object.get(mutation.workspace_root) else null
    else
        null;
    var diagnostics: std.ArrayList(project_config.WorkspaceDiagnostic) = .empty;
    defer {
        for (diagnostics.items) |*diagnostic| diagnostic.deinit(arena);
        diagnostics.deinit(arena);
    }
    var current = try project_config.parseChoices(arena, existing_workspace, &diagnostics);
    defer current.deinit(arena);
    var transition = try project_config.applyAction(arena, current, mutation.action);
    defer transition.choices.deinit(arena);

    const workspace = try workspaceObject(arena, root, mutation.workspace_root);
    var changed = false;
    if (transition.choices.approved.len == 0) {
        changed = workspace.orderedRemove(project_config.enabled_servers_key) or changed;
    } else {
        changed = try putStringArray(
            arena,
            workspace,
            project_config.enabled_servers_key,
            transition.choices.approved,
        ) or changed;
    }
    if (transition.choices.rejected.len == 0) {
        changed = workspace.orderedRemove(project_config.disabled_servers_key) or changed;
    } else {
        changed = try putStringArray(
            arena,
            workspace,
            project_config.disabled_servers_key,
            transition.choices.rejected,
        ) or changed;
    }
    removeWorkspaceIfEmpty(root, mutation.workspace_root);
    return .{
        .changed = changed,
        .authority_reduced = transition.authority_reduced,
    };
}

fn workspaceObject(
    arena: Allocator,
    root: *std.json.Value,
    workspace_root: []const u8,
) !*std.json.ObjectMap {
    var workspaces = if (root.object.getPtr("workspaces")) |value| blk: {
        if (value.* != .object) return error.InvalidSettingsFormat;
        break :blk value;
    } else blk: {
        try root.object.put(arena, "workspaces", .{ .object = .empty });
        break :blk root.object.getPtr("workspaces").?;
    };
    const workspace = if (workspaces.object.getPtr(workspace_root)) |value| blk: {
        if (value.* != .object) return error.InvalidSettingsFormat;
        break :blk value;
    } else blk: {
        const owned_root = try arena.dupe(u8, workspace_root);
        try workspaces.object.put(arena, owned_root, .{ .object = .empty });
        break :blk workspaces.object.getPtr(owned_root).?;
    };
    return &workspace.object;
}

fn putString(arena: Allocator, object: *std.json.ObjectMap, key: []const u8, value: []const u8) !bool {
    if (object.get(key)) |existing| {
        if (existing == .string and std.mem.eql(u8, existing.string, value)) return false;
    }
    try object.put(arena, key, .{ .string = try arena.dupe(u8, value) });
    return true;
}

fn putStringArray(
    arena: Allocator,
    object: *std.json.ObjectMap,
    key: []const u8,
    values: []const []const u8,
) !bool {
    if (object.get(key)) |existing| {
        if (existing == .array and existing.array.items.len == values.len) {
            var equal = true;
            for (existing.array.items, values) |field, value| {
                if (field != .string or !std.mem.eql(u8, field.string, value)) {
                    equal = false;
                    break;
                }
            }
            if (equal) return false;
        }
    }
    var array = std.json.Array.init(arena);
    try array.ensureTotalCapacity(values.len);
    for (values) |value| array.appendAssumeCapacity(.{ .string = try arena.dupe(u8, value) });
    try object.put(arena, key, .{ .array = array });
    return true;
}

/// The object at `name`, created when missing. A value that isn't an object
/// was ignored by startup, so saving replaces it and logs what it dropped.
fn ensureGroup(arena: Allocator, root: *std.json.ObjectMap, name: []const u8, changed: *bool) !*std.json.ObjectMap {
    const existing = root.get(name);
    if (existing == null or existing.? != .object) {
        if (existing != null) {
            debug_trace.logf("config", "replacing {s}={s} that fx ignored, to save the {s} settings", .{ name, @tagName(existing.?), name });
            changed.* = true;
        }
        try root.put(arena, name, .{ .object = .empty });
    }
    return &root.getPtr(name).?.object;
}

fn putModelPreference(
    arena: Allocator,
    root: *std.json.ObjectMap,
    preference: ModelPreferencePatch,
) !bool {
    try validateModel(preference.model);
    var changed = false;
    const models = if (root.getPtr("models")) |value| blk: {
        if (value.* != .object) return error.InvalidSettingsFormat;
        break :blk &value.object;
    } else blk: {
        try root.put(arena, "models", .{ .object = .empty });
        changed = true;
        break :blk &root.getPtr("models").?.object;
    };
    const provider_key = if (preference.provider == .configured) try arena.dupe(u8, preference.provider.label()) else preference.provider.label();
    changed = try putString(arena, models, provider_key, preference.model) or changed;
    const legacy_key = switch (preference.provider) {
        .gateway => "model",
        .codex => "codex_model",
        .grok => "grok_model",
        .google, .configured => return changed,
    };
    if (root.contains(legacy_key)) {
        _ = root.orderedRemove(legacy_key);
        changed = true;
    }
    return changed;
}

test "configured model preference keys survive their producer frame" {
    const Producer = struct {
        noinline fn insert(arena: Allocator, root: *std.json.ObjectMap) !void {
            _ = try putModelPreference(arena, root, .{ .provider = model_provider.parse("workspace-only-connection").?, .model = "opaque-model" });
        }
        noinline fn overwrite_stack() void {
            var buffer: [8192]u8 = @splat(0xa5);
            std.mem.doNotOptimizeAway(&buffer);
        }
    };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var root: std.json.ObjectMap = .empty;
    try Producer.insert(arena.allocator(), &root);
    Producer.overwrite_stack();
    var output: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer output.deinit();
    try text_utils.writeJsonCompact(std.json.Value{ .object = root }, &output.writer);
    try std.testing.expectEqualStrings("{\"models\":{\"workspace-only-connection\":\"opaque-model\"}}", output.written());
}

fn putInteger(arena: Allocator, object: *std.json.ObjectMap, key: []const u8, value: u32) !bool {
    if (object.get(key)) |existing| {
        if (existing == .integer and existing.integer == value) return false;
    }
    try object.put(arena, key, .{ .integer = value });
    return true;
}

fn putBool(arena: Allocator, object: *std.json.ObjectMap, key: []const u8, value: bool) !bool {
    if (object.get(key)) |existing| {
        if (existing == .bool and existing.bool == value) return false;
    }
    try object.put(arena, key, .{ .bool = value });
    return true;
}

fn serializeJson(alloc: Allocator, root: std.json.Value) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    try writeJsonValue(&out.writer, root);
    try out.writer.writeByte('\n');
    return out.toOwnedSlice();
}

fn writeJsonValue(writer: anytype, value: std.json.Value) !void {
    switch (value) {
        .null => try writer.writeAll("null"),
        .bool => |boolean| try writer.writeAll(if (boolean) "true" else "false"),
        .integer => |integer| try writer.print("{d}", .{integer}),
        .float => |float| try writer.print("{d}", .{float}),
        .string => |string| try text_utils.writeJsonCompact(string, writer),
        .array => |array| {
            try writer.writeByte('[');
            for (array.items, 0..) |item, index| {
                if (index > 0) try writer.writeByte(',');
                try writeJsonValue(writer, item);
            }
            try writer.writeByte(']');
        },
        .object => |object| {
            try writer.writeByte('{');
            var first = true;
            var it = object.iterator();
            while (it.next()) |entry| {
                if (!first) try writer.writeByte(',');
                first = false;
                try text_utils.writeJsonCompact(entry.key_ptr.*, writer);
                try writer.writeByte(':');
                try writeJsonValue(writer, entry.value_ptr.*);
            }
            try writer.writeByte('}');
        },
        .number_string => |number| try writer.writeAll(number),
    }
}

test "the settings writer keeps an explicit zero step limit, a result cap, and a tool choice" {
    const alloc = std.testing.allocator;
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, "{\"max_agent_steps\":0,\"max_tool_result_bytes\":131072,\"first_call_tool_choice\":\"none\"}", .{});
    defer parsed.deinit();

    const json = try serializeJson(alloc, parsed.value);
    defer alloc.free(json);
    try std.testing.expectEqualStrings("{\"max_agent_steps\":0,\"max_tool_result_bytes\":131072,\"first_call_tool_choice\":\"none\"}\n", json);
}

fn validateCandidate(
    alloc: Allocator,
    bytes: []const u8,
    mutation: SettingsMutation,
) !void {
    var parsed = std.json.parseFromSlice(std.json.Value, alloc, bytes, .{}) catch {
        return error.InvalidSettingsFormat;
    };
    defer parsed.deinit();
    if (parsed.value != .object) return error.InvalidSettingsFormat;
    try validateKnownSettingsObject(parsed.value.object, false);
    const project_mcp = switch (mutation) {
        .user => return,
        .project_mcp => |project_mcp| project_mcp,
    };
    // Resetting the last choice removes the empty workspace entry.
    const workspace_may_be_absent = project_mcp.action == .reset;
    const workspaces = parsed.value.object.get("workspaces") orelse {
        if (workspace_may_be_absent) return;
        return error.InvalidSettingsFormat;
    };
    if (workspaces != .object) return error.InvalidSettingsFormat;
    const workspace = workspaces.object.get(project_mcp.workspace_root) orelse {
        if (workspace_may_be_absent) return;
        return error.InvalidSettingsFormat;
    };
    if (workspace != .object) return error.InvalidSettingsFormat;
    try validateKnownSettingsObject(workspace.object, true);
    var diagnostics: std.ArrayList(project_config.WorkspaceDiagnostic) = .empty;
    defer {
        for (diagnostics.items) |*diagnostic| diagnostic.deinit(alloc);
        diagnostics.deinit(alloc);
    }
    var choices = project_config.parseChoices(alloc, workspace, &diagnostics) catch
        return error.InvalidSettingsFormat;
    choices.deinit(alloc);
}

fn validateKnownSettingsObject(
    object: std.json.ObjectMap,
    tolerate_non_object_user_containers: bool,
) !void {
    if (object.get("model")) |value| {
        if (value != .string) return error.InvalidSettingsFormat;
        try validateModel(value.string);
    }
    if (object.get("provider")) |value| {
        if (value != .string or model_provider.parse(value.string) == null) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("codex_model")) |value| {
        if (value != .string) return error.InvalidSettingsFormat;
        try validateModel(value.string);
    }
    if (object.get("grok_model")) |value| {
        if (value != .string) return error.InvalidSettingsFormat;
        try validateModel(value.string);
    }
    if (object.get("models")) |value| {
        if (value != .object) return error.InvalidSettingsFormat;
        var iterator = value.object.iterator();
        while (iterator.next()) |entry| {
            const provider = model_provider.parse(entry.key_ptr.*) orelse
                return error.InvalidSettingsFormat;
            if (!std.mem.eql(u8, entry.key_ptr.*, provider.label()) or
                entry.value_ptr.* != .string)
            {
                return error.InvalidSettingsFormat;
            }
            try validateModel(entry.value_ptr.string);
        }
    }
    if (object.get("theme")) |value| {
        if (value != .string) return error.InvalidSettingsFormat;
    }
    if (object.get("credential_source")) |value| {
        if (value != .string or types.parseCredentialSource(value.string) == null) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("max_agent_steps")) |value| {
        if (value != .integer or value.integer < 0) return error.InvalidSettingsFormat;
    }
    if (object.get("max_tool_result_bytes")) |value| {
        if (value != .integer or value.integer < tool_result_limits.min_configured_tool_result_bytes) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("auto_compact_percent")) |value| {
        if (value != .integer or value.integer < 0 or !compactor.isValidPercent(@intCast(value.integer))) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("skill_match_fuzzy")) |value| {
        if (value != .bool) return error.InvalidSettingsFormat;
    }
    if (object.get("context_limits")) |value| {
        _ = context_limits.parseJsonObject(value) catch return error.InvalidSettingsFormat;
    }
    if (object.get("provider_order")) |value| {
        if (!provider_order.checkJson(value)) return error.InvalidSettingsFormat;
    }
    inline for (&.{ "context", "fast_mode", "ultrafast_mode", "auto_upgrade", "rex_resume_rule", "slash_menu_categories", "provider_strict" }) |key| {
        if (object.get(key)) |value| {
            if (value != .bool) return error.InvalidSettingsFormat;
        }
    }
    if (object.get("update_channel")) |value| {
        if (value != .string or update_target.Channel.parse(value.string) == null) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("effort")) |value| {
        switch (value) {
            .null => {},
            .string => |raw| if (types.ReasoningEffort.parse(raw) == null) return error.InvalidSettingsFormat,
            else => return error.InvalidSettingsFormat,
        }
    }
    if (object.get("prompt_history")) |value| {
        if (value == .object) {
            if (value.object.get("enabled")) |enabled| {
                if (enabled != .bool) return error.InvalidSettingsFormat;
            }
        } else if (!tolerate_non_object_user_containers) {
            return error.InvalidSettingsFormat;
        }
    }
    if (object.get("status_line")) |value| {
        if (value == .object) {
            inline for (&.{"context"}) |key| {
                if (value.object.get(key)) |enabled| {
                    if (enabled != .bool) return error.InvalidSettingsFormat;
                }
            }
            if (!tolerate_non_object_user_containers) {
                if (settings_keys.statuslineFolder(value.object)) |enabled| {
                    if (enabled != .bool) return error.InvalidSettingsFormat;
                }
            }
        }
    }
}

fn fingerprintOptional(bytes: ?[]const u8) [std.crypto.hash.sha2.Sha256.digest_length]u8 {
    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    if (bytes) |value| {
        std.crypto.hash.sha2.Sha256.hash(value, &digest, .{});
    } else {
        std.crypto.hash.sha2.Sha256.hash("absent settings primary", &digest, .{});
    }
    return digest;
}

fn parseSequence(name: []const u8) ?u64 {
    if (!std.mem.startsWith(u8, name, "settings.json.backup.") and
        !std.mem.startsWith(u8, name, "settings.json.corrupt."))
    {
        return null;
    }
    const first_dash = std.mem.findScalar(u8, name, '-') orelse return null;
    const sequence_start = first_dash + 1;
    if (sequence_start + 16 >= name.len or name[sequence_start + 16] != '-') return null;
    return std.fmt.parseInt(u64, name[sequence_start .. sequence_start + 16], 16) catch null;
}

fn parseBackupTimestamp(name: []const u8) ?i64 {
    const prefixes = [_][]const u8{
        "settings.json.backup.",
        "settings.json.corrupt.",
    };
    var suffix: ?[]const u8 = null;
    for (prefixes) |prefix| {
        if (std.mem.startsWith(u8, name, prefix)) {
            suffix = name[prefix.len..];
            break;
        }
    }
    const text = suffix orelse return null;
    const end = std.mem.findScalar(u8, text, '-') orelse text.len;
    if (end == 0) return null;
    return std.fmt.parseInt(i64, text[0..end], 10) catch null;
}

fn backupNameNewerThan(lhs: []const u8, rhs: []const u8) bool {
    const lhs_sequence = parseSequence(lhs);
    const rhs_sequence = parseSequence(rhs);
    if (lhs_sequence != null and rhs_sequence != null and lhs_sequence.? != rhs_sequence.?) {
        return lhs_sequence.? > rhs_sequence.?;
    }
    if (lhs_sequence != null and rhs_sequence == null) return true;
    if (lhs_sequence == null and rhs_sequence != null) return false;
    const lhs_timestamp = parseBackupTimestamp(lhs);
    const rhs_timestamp = parseBackupTimestamp(rhs);
    if (lhs_timestamp != null and rhs_timestamp != null and lhs_timestamp.? != rhs_timestamp.?) {
        return lhs_timestamp.? > rhs_timestamp.?;
    }
    return std.mem.order(u8, lhs, rhs) == .gt;
}

fn nextBackupSequence(dir: std.Io.Dir) !u64 {
    var iterator = dir.iterate();
    var maximum: u64 = 0;
    while (try iterator.next(io_mod.getIo())) |entry| {
        const sequence = parseSequence(entry.name) orelse continue;
        maximum = @max(maximum, sequence);
    }
    return std.math.add(u64, maximum, 1) catch error.BackupSequenceExhausted;
}

fn containsCopyWithFingerprint(
    alloc: Allocator,
    dir: std.Io.Dir,
    kind: []const u8,
    bytes: []const u8,
) !bool {
    const expected = fingerprintOptional(bytes);
    const prefix = try alloc.print("settings.json.{s}.", .{kind});
    defer alloc.free(prefix);
    var iterator = dir.iterate();
    while (try iterator.next(io_mod.getIo())) |entry| {
        if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
        const stat = dir.statFile(io_mod.getIo(), entry.name, .{ .follow_symlinks = false }) catch continue;
        if (stat.kind != .file or stat.nlink != 1 or stat.size > max_settings_bytes) continue;
        var file = dir.openFile(io_mod.getIo(), entry.name, .{
            .allow_directory = false,
            .follow_symlinks = false,
            .resolve_beneath = true,
        }) catch continue;
        defer file.close(io_mod.getIo());
        const copy = io_mod.readFileToEnd(alloc, &file, max_settings_bytes + 1) catch continue;
        defer alloc.free(copy);
        const copy_fingerprint = fingerprintOptional(copy);
        if (std.mem.eql(u8, &expected, &copy_fingerprint)) return true;
    }
    return false;
}

fn pruneSequencedCopies(
    alloc: Allocator,
    dir: std.Io.Dir,
    kind: []const u8,
    keep_count: usize,
) !void {
    const prefix = try alloc.print("settings.json.{s}.", .{kind});
    defer alloc.free(prefix);
    var names: std.ArrayList([]u8) = .empty;
    defer {
        for (names.items) |name| alloc.free(name);
        names.deinit(alloc);
    }
    var iterator = dir.iterate();
    while (try iterator.next(io_mod.getIo())) |entry| {
        if (!std.mem.startsWith(u8, entry.name, prefix) or parseBackupTimestamp(entry.name) == null) continue;
        try names.append(alloc, try alloc.dupe(u8, entry.name));
    }
    sort_utils.sort([]u8, names.items, {}, struct {
        fn lessThan(_: void, lhs: []u8, rhs: []u8) bool {
            return backupNameNewerThan(lhs, rhs);
        }
    }.lessThan);
    if (names.items.len <= keep_count) return;
    var deleted = false;
    for (names.items[keep_count..]) |name| {
        const stat = dir.statFile(io_mod.getIo(), name, .{ .follow_symlinks = false }) catch continue;
        if (stat.kind != .file or stat.nlink != 1) continue;
        dir.deleteFile(io_mod.getIo(), name) catch |err| {
            debug_trace.logf("config", "settings backup prune skipped err={s}", .{@errorName(err)});
            continue;
        };
        deleted = true;
    }
    if (deleted) try io_mod.syncVerifiedDir(dir);
}

fn writeStoreFixture(dir: std.Io.Dir, sub_path: []const u8, text: []const u8) !void {
    var file = try dir.createFile(io_mod.getIo(), sub_path, .{ .truncate = true });
    defer file.close(io_mod.getIo());
    try file.writeStreamingAll(io_mod.getIo(), text);
}

test "user patch preserves the retired permission mode without validating it" {
    const alloc = std.testing.allocator;
    for ([_][]const u8{ "\"full-access\"", "\"Full Access\"", "\"yolo\"", "\"unknown\"", "[7]" }) |mode| {
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
        const original = try alloc.print("{{\"permission_mode\":{s}}}\n", .{mode});
        defer alloc.free(original);
        try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);
        const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
        defer alloc.free(home);
        var store = try Store.initFromHome(alloc, home, .writable);
        defer store.deinit(alloc);
        var unchanged = try store.applyUserPatch(alloc, .{ .permission_mode = .auto });
        defer unchanged.deinit(alloc);
        try std.testing.expect(unchanged == .unchanged);
        var outcome = try store.applyUserPatch(alloc, .{ .fast_mode = true });
        defer outcome.deinit(alloc);
        try std.testing.expect(outcome == .committed);
        const bytes = try store.readPrimaryForTest(alloc);
        defer alloc.free(bytes);
        const expected = try alloc.print("{{\"permission_mode\":{s},\"fast_mode\":true}}\n", .{mode});
        defer alloc.free(expected);
        try std.testing.expectEqualStrings(expected, bytes);
    }
}

test "user patch writes user preferences at top level" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"future\":{\"nested\":7}}\n");

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .model_preference = .{ .provider = .gateway, .model = "openai/gpt-5.4" },
        .permission_mode = .yolo,
        .effort = types.ReasoningEffort.literal("high"),
        .fast_mode = true,
        .slash_menu_categories = false,
        .update_channel = .dev,
        .auto_upgrade = false,
        .prompt_history_enabled = false,
        .statusline_item = .{ .item = .context, .enabled = true },
        .notification_turn_end = true,
        .notification_attention_required = false,
        .experimental_hooks = true,
    });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(SettingsScope.user, outcome.committed.scope);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"models\":{\"gateway\":\"openai/gpt-5.4\"}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"permission_mode\"") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"yolo_acknowledged\"") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"effort\":\"high\"") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"fast_mode\":true") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"slash_menu_categories\":false") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"update_channel\":\"dev\"") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"auto_upgrade\":false") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"prompt_history\":{\"enabled\":false}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"status_line\":{\"context\":true}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"sound\":{\"turn_end\":true,\"attention_required\":false}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"experimental\":{\"hooks\":true}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "statusLine") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "notifications") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"future\":{\"nested\":7}") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"workspaces\"") == null);
}

test "user patch retires presentation settings without rejecting their values" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"input_appearance\":false,\"maxxing_mode\":7,\"future\":{\"profile\":1},\"workspaces\":{\"/workspace\":{\"input_appearance\":[],\"maxxing_mode\":{},\"future\":{\"workspace\":2}}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .model_preference = .{ .provider = .gateway, .model = "openai/gpt-5.4" } });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try std.testing.expect(!root.contains("input_appearance") and !root.contains("maxxing_mode"));
    try std.testing.expectEqual(@as(i64, 1), root.get("future").?.object.get("profile").?.integer);
    const legacy = root.get("workspaces").?.object.get("/workspace").?.object;
    try std.testing.expect(legacy.get("input_appearance").? == .array);
    try std.testing.expect(legacy.get("maxxing_mode").? == .object);
    try std.testing.expectEqual(@as(i64, 2), legacy.get("future").?.object.get("workspace").?.integer);
}

test "folder statusline patch writes globally and preserves the legacy nested key" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"status_line\":{\"workspace\":false,\"future\":7},\"workspaces\":{\"/workspace\":{\"status_line\":{\"workspace\":false,\"future\":8}}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .statusline_item = .{ .item = .folder, .enabled = true },
    });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.recovery_paths.len);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();

    // Saving writes the status line under its current name.
    try std.testing.expect(parsed.value.object.get("statusLine") == null);
    const root_statusline = parsed.value.object.get("status_line").?.object;
    try std.testing.expectEqual(true, root_statusline.get("folder").?.bool);
    try std.testing.expect(!root_statusline.contains("workspace"));
    try std.testing.expectEqual(@as(i64, 7), root_statusline.get("future").?.integer);

    // Saving a profile preference leaves the legacy override untouched.
    const nested_statusline = parsed.value.object.get("workspaces").?.object
        .get("/workspace").?.object.get("status_line").?.object;
    try std.testing.expectEqual(false, nested_statusline.get("workspace").?.bool);
    try std.testing.expect(!nested_statusline.contains("folder"));
    try std.testing.expectEqual(@as(i64, 8), nested_statusline.get("future").?.integer);
}

test "saving a renamed group replaces a stray value fx ignored under its current name" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"sound\":false,\"status_line\":7,\"notifications\":{\"max\":true}}\n");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .notification_turn_end = false,
        .statusline_item = .{ .item = .context, .enabled = true },
    });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const sound = parsed.value.object.get("sound").?.object;
    try std.testing.expect(sound.get("max").?.bool);
    try std.testing.expect(!sound.get("turn_end").?.bool);
    try std.testing.expect(parsed.value.object.get("status_line").?.object.get("context").?.bool);
    try std.testing.expect(parsed.value.object.get("notifications") == null);
}

test "a save drops an older group's bad switch, so the renamed file still loads" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"statusLine\":{\"context\":\"yes\",\"session\":true,\"future\":1},\"notifications\":{\"max\":1}," ++
            "\"workspaces\":{\"/w\":{\"status_line\":{\"session\":false},\"statusLine\":{\"session\":7,\"context\":[]}}}}",
        .{},
    );
    const application = try applyMutationToRoot(arena.allocator(), &root, .{ .user = .{ .fast_mode = true } });
    try std.testing.expect(application.changed);
    try std.testing.expect(!root.object.contains("statusLine") and !root.object.contains("notifications"));
    // The bad switch is dropped; a good one and a child fx doesn't know stay.
    const status = root.object.get("status_line").?.object;
    try std.testing.expect(!status.contains("context"));
    try std.testing.expect(status.get("session").?.bool);
    try std.testing.expectEqual(@as(i64, 1), status.get("future").?.integer);
    // A group left with nothing is not written.
    try std.testing.expect(!root.object.contains("sound"));
    const workspace = root.object.get("workspaces").?.object.get("/w").?.object;
    const older = workspace.get("statusLine").?.object;
    try std.testing.expectEqual(@as(i64, 7), older.get("session").?.integer);
    try std.testing.expect(older.get("context").? == .array);
    try std.testing.expectEqual(@as(usize, 1), workspace.get("status_line").?.object.count());
    try std.testing.expect(!workspace.get("status_line").?.object.get("session").?.bool);
}

test "a save renames only profile settings and the current value wins" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const original =
        "{\"statusLine\":{\"context\":false,\"session\":true,\"future\":1},\"status_line\":{\"context\":true}," ++
        "\"notifications\":{\"max\":true},\"workspaces\":{\"/w\":{\"notifications\":{\"turn_end\":true},\"sound\":{\"max\":false}}}}\n";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    // A save that changes nothing else writes nothing, so reading never
    // rewrites the file.
    var unchanged = try store.applyUserPatch(alloc, .{ .remove = "theme" });
    defer unchanged.deinit(alloc);
    try std.testing.expect(unchanged == .unchanged);
    const untouched = try store.readPrimaryForTest(alloc);
    defer alloc.free(untouched);
    try std.testing.expectEqualStrings(original, untouched);

    // A save that touches neither group still renames both.
    var outcome = try store.applyUserPatch(alloc, .{ .fast_mode = true });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try std.testing.expect(root.get("statusLine") == null and root.get("notifications") == null);
    const status = root.get("status_line").?.object;
    try std.testing.expect(status.get("context").?.bool);
    try std.testing.expect(status.get("session").?.bool);
    try std.testing.expectEqual(@as(i64, 1), status.get("future").?.integer);
    try std.testing.expect(root.get("sound").?.object.get("max").?.bool);
    const workspace = root.get("workspaces").?.object.get("/w").?.object;
    try std.testing.expect(workspace.get("notifications").?.object.get("turn_end").?.bool);
    try std.testing.expect(!workspace.get("sound").?.object.contains("turn_end"));
    try std.testing.expect(!workspace.get("sound").?.object.get("max").?.bool);

    // The backup holds the file as it was, old names and all.
    const backup_path = (try store.newestValidBackupPath(alloc)).?;
    defer alloc.free(backup_path);
    var backup_file = try std.Io.Dir.openFileAbsolute(io_mod.getIo(), backup_path, .{});
    defer backup_file.close(io_mod.getIo());
    const backup = try io_mod.readFileToEnd(alloc, &backup_file, 1 << 20);
    defer alloc.free(backup);
    try std.testing.expectEqualStrings(original, backup);
}

test "removing a renamed setting's value also clears it from the older group" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"statusLine\":{\"context\":true,\"session\":true},\"notifications\":7}",
        .{},
    );
    const application = try applyMutationToRoot(arena.allocator(), &root, .{ .user = .{ .remove = "status_line.context" } });
    try std.testing.expect(application.changed);
    try std.testing.expect(!root.object.contains("statusLine") and !root.object.contains("notifications"));
    const status = root.object.get("status_line").?.object;
    try std.testing.expect(!status.contains("context") and status.get("session").?.bool);
    // A stray older value that fx ignored keeps being ignored under the
    // current name.
    try std.testing.expectEqual(@as(i64, 7), root.object.get("sound").?.integer);
}

test "removing a setting saved only as a bad older switch clears it and is a change" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"statusLine\":{\"context\":\"yes\"},\"workspaces\":{\"/w\":{\"statusLine\":{\"context\":1},\"fast_mode\":true}}}",
        .{},
    );
    const child = try applyMutationToRoot(arena.allocator(), &root, .{ .user = .{ .remove = "status_line.context" } });
    try std.testing.expect(child.changed);
    try std.testing.expect(!root.object.contains("statusLine") and !root.object.contains("status_line"));
    const workspace = root.object.get("workspaces").?.object.get("/w").?.object;
    try std.testing.expectEqual(@as(i64, 1), workspace.get("statusLine").?.object.get("context").?.integer);
    try std.testing.expect(workspace.get("fast_mode").?.bool);

    var only_workspace = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"workspaces\":{\"/v\":{\"notifications\":{\"max\":\"on\"}}}}",
        .{},
    );
    const group = try applyMutationToRoot(arena.allocator(), &only_workspace, .{ .user = .{ .remove = "sound" } });
    try std.testing.expect(!group.changed);
    const legacy = only_workspace.object.get("workspaces").?.object.get("/v").?.object;
    try std.testing.expectEqualStrings("on", legacy.get("notifications").?.object.get("max").?.string);
}

test "a /sound save preserves legacy sound data under both spellings" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"workspaces\":{\"/w\":{\"sound\":{\"max\":true,\"turn_end\":true}},\"/v\":{\"notifications\":{\"max\":true}}}}",
        .{},
    );
    // The patch `/sound off` saves (`app_commands.applySoundLevelNow`).
    const application = try applyMutationToRoot(arena.allocator(), &root, .{ .user = .{
        .notification_turn_end = false,
        .notification_attention_required = false,
        .notification_max = false,
    } });
    try std.testing.expect(application.changed);
    const workspaces = root.object.get("workspaces").?.object;
    const kept = workspaces.get("/w").?.object.get("sound").?.object;
    try std.testing.expect(kept.get("max").?.bool and kept.get("turn_end").?.bool);
    try std.testing.expect(workspaces.get("/v").?.object.get("notifications").?.object.get("max").?.bool);
}

test "fx config writes a sound switch only at the top level" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"workspaces\":{\"/w\":{\"sound\":{\"max\":true,\"turn_end\":true}},\"/v\":{\"notifications\":{\"max\":true}}}}",
        .{},
    );
    const application = try applyMutationToRoot(arena.allocator(), &root, .{ .user = .{ .notification_max = false, .from_fx_config = true } });
    try std.testing.expect(application.changed);
    try std.testing.expect(!root.object.get("sound").?.object.get("max").?.bool);
    const workspaces = root.object.get("workspaces").?.object;
    const kept = workspaces.get("/w").?.object.get("sound").?.object;
    try std.testing.expect(kept.get("max").?.bool and kept.get("turn_end").?.bool);
    try std.testing.expect(workspaces.get("/v").?.object.get("notifications").?.object.get("max").?.bool);
}

test "the store removes a setting named by its older path" {
    const alloc = std.testing.allocator;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const patch: UserSettingsPatch = .{ .remove = "statusLine.context" };
    try validateUserPatch(patch);
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        "{\"statusLine\":{\"context\":true,\"session\":true},\"workspaces\":{\"/w\":{\"status_line\":{\"context\":false}}}}",
        .{},
    );
    const application = try applyMutationToRoot(arena.allocator(), &root, .{ .user = patch });
    try std.testing.expect(application.changed);
    const status = root.object.get("status_line").?.object;
    try std.testing.expect(!status.contains("context") and status.get("session").?.bool);
    const legacy = root.object.get("workspaces").?.object.get("/w").?.object;
    try std.testing.expect(!legacy.get("status_line").?.object.get("context").?.bool);
}

test "statusline folder saves and clears both older spellings" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    for ([_][]const u8{
        "{\"status_line\":{\"workspace\":true}}",
        "{\"statusLine\":{\"workspace\":true}}",
        "{\"statusLine\":{\"workspace\":false},\"status_line\":{\"workspace\":true}}",
        "{\"status_line\":{\"folder\":true,\"workspace\":false}}",
    }) |text| {
        var root = try std.json.parseFromSliceLeaky(std.json.Value, alloc, text, .{});
        _ = try applyMutationToRoot(alloc, &root, .{ .user = .{ .fast_mode = true } });
        try std.testing.expect(!root.object.contains("statusLine"));
        const status = root.object.get("status_line").?.object;
        try std.testing.expect(status.get("folder").?.bool);
        try std.testing.expect(!status.contains("workspace"));

        var original = try std.json.parseFromSliceLeaky(std.json.Value, alloc, text, .{});
        const unset = try applyMutationToRoot(alloc, &original, .{ .user = .{ .remove = "status_line.folder" } });
        try std.testing.expect(unset.changed);
        try std.testing.expect(!original.object.contains("statusLine") and !original.object.contains("status_line"));
    }
}

test "durable validation rejects malformed folder statusline" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"status_line\":{\"folder\":\"yes\"}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(
        error.InvalidSettingsFormat,
        store.applyUserPatch(alloc, .{ .fast_mode = false }),
    );
}

test "notification user patch preserves sibling fields and legacy sound data" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"sound\":{\"attention_required\":true,\"future\":7}," ++
            "\"workspaces\":{\"/workspace\":{\"sound\":{\"turn_end\":false," ++
            "\"attention_required\":false,\"future\":8}}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .notification_turn_end = true, .notification_max = true });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const sound = parsed.value.object.get("sound").?.object;
    try std.testing.expectEqual(true, sound.get("turn_end").?.bool);
    try std.testing.expectEqual(true, sound.get("attention_required").?.bool);
    try std.testing.expectEqual(true, sound.get("max").?.bool);
    try std.testing.expectEqual(@as(i64, 7), sound.get("future").?.integer);

    const workspace_sound = parsed.value.object
        .get("workspaces").?.object
        .get("/workspace").?.object
        .get("sound").?.object;
    try std.testing.expectEqual(false, workspace_sound.get("turn_end").?.bool);
    try std.testing.expectEqual(false, workspace_sound.get("attention_required").?.bool);
    try std.testing.expectEqual(@as(i64, 8), workspace_sound.get("future").?.integer);
}

test "experimental user patch writes the switch and removes it on unset" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"experimental\":{\"future\":1}}\n");

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .experimental_hooks = true });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const experimental = parsed.value.object.get("experimental").?.object;
    try std.testing.expectEqual(true, experimental.get("hooks").?.bool);
    try std.testing.expectEqual(@as(i64, 1), experimental.get("future").?.integer);

    var removed = try store.applyUserPatch(alloc, .{ .remove = "experimental.hooks" });
    defer removed.deinit(alloc);
    try std.testing.expect(removed == .committed);

    const after = try store.readPrimaryForTest(alloc);
    defer alloc.free(after);
    const after_parsed = try std.json.parseFromSlice(std.json.Value, alloc, after, .{});
    defer after_parsed.deinit();
    const after_experimental = after_parsed.value.object.get("experimental").?.object;
    try std.testing.expect(after_experimental.get("hooks") == null);
    try std.testing.expectEqual(@as(i64, 1), after_experimental.get("future").?.integer);
}

test "experimental.respond_style_short user patch writes the boolean and removes it on unset" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"experimental\":{\"future\":1}}\n");

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .experimental_respond_style_short = true });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const experimental = parsed.value.object.get("experimental").?.object;
    try std.testing.expectEqual(true, experimental.get("respond_style_short").?.bool);
    try std.testing.expectEqual(@as(i64, 1), experimental.get("future").?.integer);

    var removed = try store.applyUserPatch(alloc, .{ .remove = "experimental.respond_style_short" });
    defer removed.deinit(alloc);
    try std.testing.expect(removed == .committed);

    const after = try store.readPrimaryForTest(alloc);
    defer alloc.free(after);
    const after_parsed = try std.json.parseFromSlice(std.json.Value, alloc, after, .{});
    defer after_parsed.deinit();
    const after_experimental = after_parsed.value.object.get("experimental").?.object;
    try std.testing.expect(after_experimental.get("respond_style_short") == null);
    try std.testing.expectEqual(@as(i64, 1), after_experimental.get("future").?.integer);
}

test "experimental.intercom is saved as a JSON boolean and keeps every other setting" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"theme\":\"light\",\"experimental\":{\"monitor\":true}}\n");

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    for ([_]bool{ true, false }) |enabled| {
        var outcome = try store.applyUserPatch(alloc, .{ .experimental_intercom = enabled });
        defer outcome.deinit(alloc);
        try std.testing.expect(outcome == .committed);

        const bytes = try store.readPrimaryForTest(alloc);
        defer alloc.free(bytes);
        const parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
        defer parsed.deinit();
        try std.testing.expectEqualStrings("light", parsed.value.object.get("theme").?.string);
        const experimental = parsed.value.object.get("experimental").?.object;
        try std.testing.expectEqual(enabled, experimental.get("intercom").?.bool);
        try std.testing.expectEqual(true, experimental.get("monitor").?.bool);
    }
}

test "the secret experiment switches are written and unset in the experimental group" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"experimental\":{\"hooks\":true}}\n");

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .experimental_mods = true });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    const parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const experimental = parsed.value.object.get("experimental").?.object;
    try std.testing.expectEqual(true, experimental.get("mods").?.bool);
    try std.testing.expectEqual(true, experimental.get("hooks").?.bool);

    var removed = try store.applyUserPatch(alloc, .{ .remove = "experimental.mods" });
    defer removed.deinit(alloc);
    try std.testing.expect(removed == .committed);

    const after = try store.readPrimaryForTest(alloc);
    defer alloc.free(after);
    const after_parsed = try std.json.parseFromSlice(std.json.Value, alloc, after, .{});
    defer after_parsed.deinit();
    const after_experimental = after_parsed.value.object.get("experimental").?.object;
    try std.testing.expect(after_experimental.get("mods") == null);
}

test "global settings preserve opaque legacy directory and permission data" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const legacy = "\"workspaces\":[null,7],\"additional_directories\":false," ++
        "\"permission\":{\"bash\":{\"git *\":\"allow\"}},\"review_model\":[],\"yolo_acknowledged\":7";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{" ++ legacy ++ "}\n");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .fast_mode = true });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings("{" ++ legacy ++ ",\"fast_mode\":true}\n", bytes);
}

test "user patch preserves legacy workspace data without migration snapshots" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const legacy =
        "\"workspaces\":{" ++
        "\"/workspace/a\":{\"model\":\"workspace/a\",\"permission_mode\":\"ask\",\"input_appearance\":\"lines\",\"additional_directories\":[\"/extra\"]}," ++
        "\"/workspace/b\":{\"model\":\"workspace/b\",\"permission_mode\":\"auto\",\"input_appearance\":\"lines\",\"effort\":\"low\"}," ++
        "\"/workspace/c\":{\"permission\":{\"bash\":{\"local *\":\"allow\"}}}," ++
        "\"legacy-string\":\"preserve-me\"}";
    const original = "{\"model\":\"old/global\",\"future\":7," ++ legacy ++ "}\n";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .model_preference = .{ .provider = .gateway, .model = "openai/gpt-5.4" },
    });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.workspaces_changed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.recovery_paths.len);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, legacy) != null);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const root = parsed.value.object;
    try std.testing.expectEqualStrings("openai/gpt-5.4", root.get("models").?.object.get("gateway").?.string);
    try std.testing.expect(!root.contains("permission_mode") and !root.contains("permission"));
    try std.testing.expectEqual(@as(i64, 7), root.get("future").?.integer);

    var backups = try store.durable_home.?.dir.openDir(io_mod.getIo(), profile_paths.backups_dir_name, .{
        .iterate = true,
        .follow_symlinks = false,
    });
    defer backups.close(io_mod.getIo());
    var iterator = backups.iterate();
    while (try iterator.next(io_mod.getIo())) |entry| {
        try std.testing.expect(!std.mem.startsWith(u8, entry.name, "settings.json.preference-migration."));
    }
}

test "fx config set and unset preserve legacy copies and ignore a missing profile key" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"effort\":\"high\",\"workspaces\":{\"/workspace\":{\"max_agent_steps\":5,\"effort\":\"low\",\"status_line\":{\"session\":true}}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var set = try store.applyUserPatch(alloc, .{ .max_agent_steps = 12 });
    defer set.deinit(alloc);
    try std.testing.expect(set == .committed);
    var unset_effort = try store.applyUserPatch(alloc, .{ .remove = "effort" });
    defer unset_effort.deinit(alloc);
    try std.testing.expect(unset_effort == .committed);
    var unset_session = try store.applyUserPatch(alloc, .{ .remove = "status_line.session" });
    defer unset_session.deinit(alloc);
    try std.testing.expect(unset_session == .unchanged);
    try std.testing.expectEqual(@as(usize, 2), store.commitCountForTest());

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    try std.testing.expectEqual(@as(i64, 12), parsed.value.object.get("max_agent_steps").?.integer);
    try std.testing.expect(parsed.value.object.get("effort") == null);
    const legacy = parsed.value.object.get("workspaces").?.object.get("/workspace").?.object;
    try std.testing.expectEqual(@as(i64, 5), legacy.get("max_agent_steps").?.integer);
    try std.testing.expectEqualStrings("low", legacy.get("effort").?.string);
    try std.testing.expect(legacy.get("status_line").?.object.get("session").?.bool);
}

test "update channel patch preserves legacy workspace data" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"update_channel\":\"stable\",\"workspaces\":{\"/workspace\":{\"update_channel\":\"stable\",\"sandbox\":\"none\"}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .update_channel = .dev });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"update_channel\":\"dev\"") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"sandbox\":\"none\"") != null);

    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const workspace = parsed.value.object.get("workspaces").?.object.get("/workspace").?.object;
    try std.testing.expectEqualStrings("stable", workspace.get("update_channel").?.string);
}

test "slash menu category patch preserves legacy workspace data" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"workspaces\":{\"/workspace\":{\"slash_menu_categories\":false,\"sandbox\":\"none\"}}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .slash_menu_categories = true });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"slash_menu_categories\":true") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"slash_menu_categories\":false") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"sandbox\":\"none\"") != null);
}

test "user patch preserves unknown fields in unrelated workspaces" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const original =
        "{\"workspaces\":{" ++
        "\"/workspace/current\":{\"output_level\":\"quiet\"}," ++
        "\"/workspace/unrelated\":{\"model\":123,\"future\":true}}}\n";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(
        alloc,
        .{ .fast_mode = false },
    );
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(
        std.mem.find(u8, bytes, "\"model\":123") != null,
    );
    try std.testing.expect(
        std.mem.find(u8, bytes, "\"future\":true") != null,
    );
    try std.testing.expect(
        std.mem.find(u8, bytes, "\"output_level\":\"quiet\"") != null,
    );
}

test "nested profile patches preserve siblings and legacy containers of any type" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const original =
        "{\"prompt_history\":{\"future\":1},\"status_line\":{\"context\":true,\"future\":2}," ++
        "\"workspaces\":{" ++
        "\"/workspace/a\":{\"prompt_history\":{\"enabled\":true,\"future\":3}," ++
        "\"status_line\":{\"sandbox\":false,\"context\":false,\"future\":4}}," ++
        "\"/workspace/b\":{\"prompt_history\":\"preserve\",\"status_line\":7}," ++
        "\"/workspace/c\":{\"prompt_history\":{\"enabled\":false}}}}\n";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .prompt_history_enabled = false,
        .statusline_item = .{ .item = .context, .enabled = true },
    });
    defer outcome.deinit(alloc);

    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    var parsed = try std.json.parseFromSlice(std.json.Value, alloc, bytes, .{});
    defer parsed.deinit();
    const root_prompt_history = parsed.value.object.get("prompt_history") orelse
        return error.TestMissingRootPromptHistory;
    try std.testing.expectEqual(false, (root_prompt_history.object.get("enabled") orelse
        return error.TestMissingRootPromptHistoryEnabled).bool);
    try std.testing.expectEqual(@as(i64, 1), (root_prompt_history.object.get("future") orelse
        return error.TestMissingRootPromptHistoryFuture).integer);
    try std.testing.expect(parsed.value.object.get("statusLine") == null);
    const root_statusline = parsed.value.object.get("status_line") orelse
        return error.TestMissingRootStatusline;
    try std.testing.expectEqual(true, (root_statusline.object.get("context") orelse
        return error.TestMissingRootStatuslineContext).bool);
    try std.testing.expectEqual(@as(i64, 2), (root_statusline.object.get("future") orelse
        return error.TestMissingRootStatuslineFuture).integer);

    const workspaces = (parsed.value.object.get("workspaces") orelse
        return error.TestMissingWorkspaces).object;
    const workspace_a = (workspaces.get("/workspace/a") orelse
        return error.TestMissingWorkspaceA).object;
    const workspace_prompt_history = workspace_a.get("prompt_history") orelse
        return error.TestMissingWorkspacePromptHistory;
    try std.testing.expect(workspace_prompt_history.object.get("enabled").?.bool);
    try std.testing.expectEqual(@as(i64, 3), (workspace_prompt_history.object.get("future") orelse
        return error.TestMissingWorkspacePromptHistoryFuture).integer);
    const workspace_statusline = workspace_a.get("status_line") orelse
        return error.TestMissingWorkspaceStatusline;
    try std.testing.expectEqual(false, (workspace_statusline.object.get("sandbox") orelse
        return error.TestMissingLegacySandbox).bool);
    try std.testing.expect(!workspace_statusline.object.get("context").?.bool);
    try std.testing.expectEqual(@as(i64, 4), (workspace_statusline.object.get("future") orelse
        return error.TestMissingWorkspaceStatuslineFuture).integer);
    try std.testing.expectEqualStrings("preserve", workspaces.get("/workspace/b").?.object.get("prompt_history").?.string);
    try std.testing.expectEqual(@as(i64, 7), workspaces.get("/workspace/b").?.object.get("status_line").?.integer);
    try std.testing.expect(!workspaces.get("/workspace/c").?.object.get("prompt_history").?.object.get("enabled").?.bool);
}

test "oversized profile patch preserves legacy data and creates no backup" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");

    const original_len = max_settings_bytes - 100;
    const prefix = "{\"workspaces\":{\"/workspace/a\":{\"model\":\"x\",\"future\":true}},\"pad\":\"";
    const suffix = "\"}\n";
    const original = try alloc.alloc(u8, original_len);
    defer alloc.free(original);
    @memcpy(original[0..prefix.len], prefix);
    @memset(original[prefix.len .. original.len - suffix.len], 'p');
    @memcpy(original[original.len - suffix.len ..], suffix);
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);

    const model = try alloc.alloc(u8, max_model_bytes);
    defer alloc.free(model);
    @memset(model, 'm');

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(
        error.SettingsTooLarge,
        store.applyUserPatch(alloc, .{ .model_preference = .{ .provider = .gateway, .model = model } }),
    );
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(original, bytes);
    try std.testing.expectError(
        error.FileNotFound,
        tmp.dir.statFile(io_mod.getIo(), "home/.fx/backups", .{}),
    );
}

test "user patch traces metadata without settings content" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"sentinel_secret\":\"FX_SETTINGS_SECRET\",\"workspaces\":{}}\n",
    );

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    const trace_path = try std.Io.Dir.path.join(alloc, &.{ home, "settings-trace.log" });
    defer alloc.free(trace_path);

    debug_trace.resetForTest();
    defer debug_trace.resetForTest();
    try debug_trace.configureForTestWithScopes(alloc, trace_path, "config");

    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);
    var outcome = try store.applyUserPatch(alloc, .{
        .model_preference = .{ .provider = .gateway, .model = "FX_MODEL_SECRET" },
        .fast_mode = true,
    });
    defer outcome.deinit(alloc);
    debug_trace.shutdown();

    var trace_file = try std.Io.Dir.openFileAbsolute(io_mod.getIo(), trace_path, .{});
    defer trace_file.close(io_mod.getIo());
    const trace = try io_mod.readFileToEnd(alloc, &trace_file, 8192);
    defer alloc.free(trace);

    try std.testing.expect(std.mem.find(u8, trace, "operation=user_patch") != null);
    try std.testing.expect(std.mem.find(u8, trace, "path_category=user_settings") != null);
    try std.testing.expect(std.mem.find(u8, trace, "mutation_mode=runtime_first") != null);
    try std.testing.expect(std.mem.find(u8, trace, "outcome=committed") != null);
    try std.testing.expect(std.mem.find(u8, trace, "FX_SETTINGS_SECRET") == null);
    try std.testing.expect(std.mem.find(u8, trace, "FX_MODEL_SECRET") == null);
    try std.testing.expect(std.mem.find(u8, trace, workspace) == null);
}

test "settings primary accepts exactly 64 KiB and rejects one byte more" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);

    const exact = try alloc.alloc(u8, max_settings_bytes);
    defer alloc.free(exact);
    const prefix = "{\"pad\":\"";
    const suffix = "\"}\n";
    @memcpy(exact[0..prefix.len], prefix);
    @memset(exact[prefix.len .. exact.len - suffix.len], 'x');
    @memcpy(exact[exact.len - suffix.len ..], suffix);
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", exact);

    var store = try Store.initFromHome(alloc, home, .read_only);
    defer store.deinit(alloc);
    var loaded = try store.loadPrimary(alloc);
    defer loaded.deinit(alloc);
    try std.testing.expect(loaded == .valid);
    try std.testing.expectEqual(max_settings_bytes, loaded.valid.len);

    var oversized = try alloc.alloc(u8, max_settings_bytes + 1);
    defer alloc.free(oversized);
    @memcpy(oversized[0..exact.len], exact);
    oversized[oversized.len - 1] = ' ';
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", oversized);
    var too_large = try store.loadPrimary(alloc);
    defer too_large.deinit(alloc);
    try std.testing.expect(too_large == .oversized);
}

test "multi-value user patch commits model effort and fast mode once" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{
        .model_preference = .{ .provider = .gateway, .model = "openai/gpt-5.4" },
        .effort = types.ReasoningEffort.literal("high"),
        .fast_mode = false,
    });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 1), store.commitCountForTest());
}

test "missing user settings is created through private durable commit" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .fast_mode = false });
    defer outcome.deinit(alloc);
    const stat = try store.primaryStatForTest();
    try std.testing.expectEqual(@as(std.posix.mode_t, 0o600), stat.permissions.toMode() & 0o777);
}

test "invalid primary is not replaced by backup or mutation" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx/backups");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{broken");
    try writeStoreFixture(tmp.dir, "home/.fx/backups/settings.json.backup.1-0000000000000001-00000000000000000000000000000000", "{}\n");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(
        error.InvalidSettingsFormat,
        store.applyUserPatch(alloc, .{ .fast_mode = true }),
    );
    const primary = try store.readPrimaryForTest(alloc);
    defer alloc.free(primary);
    try std.testing.expectEqualStrings("{broken", primary);

    var backups = try tmp.dir.openDir(io_mod.getIo(), "home/.fx/backups", .{ .iterate = true });
    defer backups.close(io_mod.getIo());
    var iterator = backups.iterate();
    var corrupt_count: usize = 0;
    while (try iterator.next(io_mod.getIo())) |entry| {
        if (std.mem.startsWith(u8, entry.name, "settings.json.corrupt.")) {
            corrupt_count += 1;
            try std.testing.expect(parseSequence(entry.name) != null);
            const stat = try backups.statFile(io_mod.getIo(), entry.name, .{ .follow_symlinks = false });
            try std.testing.expectEqual(@as(std.posix.mode_t, 0o600), stat.permissions.toMode() & 0o777);
        }
    }
    try std.testing.expectEqual(@as(usize, 1), corrupt_count);
}

test "oversized candidate leaves prior primary unchanged" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{}\n");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    const oversized_model = try alloc.alloc(u8, max_model_bytes + 1);
    defer alloc.free(oversized_model);
    @memset(oversized_model, 'm');
    try std.testing.expectError(
        error.InvalidDurableField,
        store.applyUserPatch(alloc, .{ .model_preference = .{ .provider = .gateway, .model = oversized_model } }),
    );
    const primary = try store.readPrimaryForTest(alloc);
    defer alloc.free(primary);
    try std.testing.expectEqualStrings("{}\n", primary);
}

test "unrelated user patch preserves inert output level values" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    const fixture = try alloc.print(
        "{{\"output_level\":{{\"legacy\":true}},\"workspaces\":{{\"{s}\":{{\"output_level\":[\"quiet\",7],\"future\":true}}}}}}\n",
        .{workspace},
    );
    defer alloc.free(fixture);
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", fixture);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .fast_mode = false });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.fields_removed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.workspaces_changed);
    try std.testing.expectEqual(@as(usize, 0), outcome.committed.cleanup.recovery_paths.len);

    const primary = try store.readPrimaryForTest(alloc);
    defer alloc.free(primary);
    try std.testing.expect(std.mem.find(u8, primary, "\"output_level\":{\"legacy\":true}") != null);
    try std.testing.expect(std.mem.find(u8, primary, "\"output_level\":[\"quiet\",7]") != null);
    try std.testing.expect(std.mem.find(u8, primary, "\"future\":true") != null);
    try std.testing.expect(std.mem.find(u8, primary, "\"fast_mode\":false") != null);
}

test "second settings commit creates a sequenced private backup" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var first_outcome = try store.applyUserPatch(alloc, .{ .fast_mode = true });
    defer first_outcome.deinit(alloc);
    var second_outcome = try store.applyUserPatch(alloc, .{ .effort = types.ReasoningEffort.literal("high") });
    defer second_outcome.deinit(alloc);

    var backups = try store.durable_home.?.dir.openDir(io_mod.getIo(), "backups", .{ .iterate = true, .follow_symlinks = false });
    defer backups.close(io_mod.getIo());
    var iterator = backups.iterate();
    var backup_count: usize = 0;
    while (try iterator.next(io_mod.getIo())) |entry| {
        if (!std.mem.startsWith(u8, entry.name, "settings.json.backup.")) continue;
        backup_count += 1;
        try std.testing.expect(parseSequence(entry.name) != null);
        const stat = try backups.statFile(io_mod.getIo(), entry.name, .{ .follow_symlinks = false });
        try std.testing.expectEqual(@as(std.posix.mode_t, 0o600), stat.permissions.toMode() & 0o777);
    }
    try std.testing.expectEqual(@as(usize, 1), backup_count);
}

test "symlinked settings primary is rejected without touching its target" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    try writeStoreFixture(tmp.dir, "outside.json", "{\"outside\":true}\n");
    tmp.dir.symLink(io_mod.getIo(), "../../outside.json", "home/.fx/settings.json", .{ .is_directory = false }) catch |err| switch (err) {
        error.AccessDenied => return error.SkipZigTest,
        else => return err,
    };
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(
        error.DurablePathUnsafe,
        store.applyUserPatch(alloc, .{ .fast_mode = true }),
    );
    var outside = try tmp.dir.openFile(io_mod.getIo(), "outside.json", .{});
    defer outside.close(io_mod.getIo());
    const bytes = try io_mod.readFileToEnd(alloc, &outside, 128);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings("{\"outside\":true}\n", bytes);
}

test "symlinked durable home is rejected before reading settings" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "outside");
    try writeStoreFixture(tmp.dir, "outside/settings.json", "{\"model\":\"outside/model\"}\n");
    tmp.dir.symLink(io_mod.getIo(), "../outside", "home/.fx", .{ .is_directory = true }) catch |err| switch (err) {
        error.AccessDenied => return error.SkipZigTest,
        else => return err,
    };

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);

    try std.testing.expectError(
        error.DurablePathUnsafe,
        Store.initFromHome(alloc, home, .read_only),
    );
}

test "read only settings rejects group or world writable policy files" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(
        tmp.dir,
        "home/.fx/settings.json",
        "{\"permission_mode\":\"auto\",\"permission\":{\"bash\":\"allow\"}}\n",
    );

    var root_dir = try tmp.dir.openDir(io_mod.getIo(), "home/.fx", .{ .iterate = true });
    defer root_dir.close(io_mod.getIo());
    root_dir.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(0o777)) catch return error.SkipZigTest;

    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    try std.testing.expectError(
        error.PrivateStatePermissionsUnsupported,
        Store.initFromHome(alloc, home, .read_only),
    );

    root_dir.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(0o755)) catch return error.SkipZigTest;
    var file = try root_dir.openFile(io_mod.getIo(), "settings.json", .{ .mode = .read_write });
    file.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(0o666)) catch {
        file.close(io_mod.getIo());
        return error.SkipZigTest;
    };
    file.close(io_mod.getIo());

    var store = try Store.initFromHome(alloc, home, .read_only);
    defer store.deinit(alloc);
    try std.testing.expectError(
        error.PrivateStatePermissionsUnsupported,
        store.loadPrimary(alloc),
    );
}

test "tightening read-only open removes group and other write access and records it" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"permission_mode\":\"auto\"}\n");
    var root_dir = try tmp.dir.openDir(io_mod.getIo(), "home/.fx", .{ .iterate = true });
    defer root_dir.close(io_mod.getIo());
    root_dir.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(0o775)) catch return error.SkipZigTest;
    var file = try root_dir.openFile(io_mod.getIo(), "settings.json", .{ .mode = .read_write });
    file.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(0o664)) catch {
        file.close(io_mod.getIo());
        return error.SkipZigTest;
    };
    file.close(io_mod.getIo());
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);

    // The plain read-only open still refuses.
    try std.testing.expectError(error.PrivateStatePermissionsUnsupported, Store.initFromHome(alloc, home, .read_only));

    {
        var store = try Store.initFromHomeTighteningReadOnly(alloc, home);
        defer store.deinit(alloc);
        try std.testing.expect(store.tightened.home and !store.tightened.settings);
        var primary = try store.loadPrimary(alloc);
        defer primary.deinit(alloc);
        try std.testing.expect(primary == .valid);
        try std.testing.expect(store.tightened.home and store.tightened.settings);
    }
    const home_stat = try tmp.dir.statFile(io_mod.getIo(), "home/.fx", .{});
    try std.testing.expectEqual(@as(std.posix.mode_t, 0o755), home_stat.permissions.toMode() & 0o777);
    const file_stat = try root_dir.statFile(io_mod.getIo(), "settings.json", .{});
    try std.testing.expectEqual(@as(std.posix.mode_t, 0o644), file_stat.permissions.toMode() & 0o777);

    var again = try Store.initFromHomeTighteningReadOnly(alloc, home);
    defer again.deinit(alloc);
    var reloaded = try again.loadPrimary(alloc);
    defer reloaded.deinit(alloc);
    try std.testing.expect(!again.tightened.any());
}

test "read-only settings refuse a group or an other write bit alone, and tightening clears it" {
    const alloc = std.testing.allocator;
    // The home and file modes, and the modes tightening leaves.
    const cases = [_]struct { home: std.posix.mode_t, file: std.posix.mode_t, tight_home: std.posix.mode_t, tight_file: std.posix.mode_t }{
        .{ .home = 0o725, .file = 0o644, .tight_home = 0o705, .tight_file = 0o644 },
        .{ .home = 0o707, .file = 0o644, .tight_home = 0o705, .tight_file = 0o644 },
        .{ .home = 0o755, .file = 0o624, .tight_home = 0o755, .tight_file = 0o604 },
        .{ .home = 0o755, .file = 0o646, .tight_home = 0o755, .tight_file = 0o644 },
    };
    for (cases) |case| {
        var tmp = std.testing.tmpDir(.{});
        defer tmp.cleanup();
        try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
        try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{\"permission_mode\":\"auto\"}\n");
        var root_dir = try tmp.dir.openDir(io_mod.getIo(), "home/.fx", .{ .iterate = true });
        defer root_dir.close(io_mod.getIo());
        var file = try root_dir.openFile(io_mod.getIo(), "settings.json", .{ .mode = .read_write });
        file.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(case.file)) catch {
            file.close(io_mod.getIo());
            return error.SkipZigTest;
        };
        file.close(io_mod.getIo());
        root_dir.setPermissions(io_mod.getIo(), std.Io.File.Permissions.fromMode(case.home)) catch return error.SkipZigTest;
        const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
        defer alloc.free(home);

        if (case.home != case.tight_home) {
            try std.testing.expectError(error.PrivateStatePermissionsUnsupported, Store.initFromHome(alloc, home, .read_only));
        } else {
            var store = try Store.initFromHome(alloc, home, .read_only);
            defer store.deinit(alloc);
            try std.testing.expectError(error.PrivateStatePermissionsUnsupported, store.loadPrimary(alloc));
        }

        {
            var store = try Store.initFromHomeTighteningReadOnly(alloc, home);
            defer store.deinit(alloc);
            var primary = try store.loadPrimary(alloc);
            defer primary.deinit(alloc);
            try std.testing.expect(primary == .valid);
        }
        const home_stat = try tmp.dir.statFile(io_mod.getIo(), "home/.fx", .{});
        try std.testing.expectEqual(case.tight_home, home_stat.permissions.toMode() & 0o777);
        const file_stat = try root_dir.statFile(io_mod.getIo(), "settings.json", .{});
        try std.testing.expectEqual(case.tight_file, file_stat.permissions.toMode() & 0o777);
    }
}

test "three fingerprint conflicts return SettingsConcurrentModification" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", "{}\n");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);
    store.forceFingerprintConflictsForTest(3);

    try std.testing.expectError(
        error.SettingsConcurrentModification,
        store.applyUserPatch(alloc, .{ .effort = types.ReasoningEffort.literal("high") }),
    );
}

test "equal timestamp backups order by monotonic sequence" {
    const older = "settings.json.backup.100-0000000000000001-ffffffffffffffffffffffffffffffff";
    const newer = "settings.json.backup.100-0000000000000002-00000000000000000000000000000000";
    try std.testing.expect(backupNameNewerThan(newer, older));
    try std.testing.expect(!backupNameNewerThan(older, newer));
}

test "sequenced backups sort ahead of legacy names and legacy names use timestamp" {
    const sequenced = "settings.json.backup.1-0000000000000001-00000000000000000000000000000000";
    const legacy_newer = "settings.json.backup.200";
    const legacy_older = "settings.json.backup.100";
    try std.testing.expect(backupNameNewerThan(sequenced, legacy_newer));
    try std.testing.expect(backupNameNewerThan(legacy_newer, legacy_older));
}

test "post-rename failure returns SettingsCommitIndeterminate" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);
    store.failParentSyncAfterRenameForTest();

    try std.testing.expectError(
        error.SettingsCommitIndeterminate,
        store.applyUserPatch(alloc, .{ .fast_mode = false }),
    );
}

test "project MCP mutation writes exact workspace keys and classifies reduction" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var approved = try store.applyProjectMcpMutation(alloc, .{
        .workspace_root = workspace,
        .action = .{ .approve = "docs" },
    });
    defer approved.deinit(alloc);
    try std.testing.expect(approved == .committed);
    try std.testing.expect(!approved.committed.authority_reduced);

    var rejected = try store.applyProjectMcpMutation(alloc, .{
        .workspace_root = workspace,
        .action = .{ .reject = "docs" },
    });
    defer rejected.deinit(alloc);
    try std.testing.expect(rejected == .committed);
    try std.testing.expect(rejected.committed.authority_reduced);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, project_config.disabled_servers_key) != null);
    try std.testing.expect(std.mem.find(u8, bytes, project_config.enabled_servers_key) == null);
    try std.testing.expect(std.mem.find(u8, bytes, "projectMcp") == null);

    var reset = try store.applyProjectMcpMutation(alloc, .{
        .workspace_root = workspace,
        .action = .reset,
    });
    defer reset.deinit(alloc);
    try std.testing.expect(reset == .committed);
    try std.testing.expect(!reset.committed.authority_reduced);
    const reset_bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(reset_bytes);
    try std.testing.expect(std.mem.find(u8, reset_bytes, project_config.enabled_servers_key) == null);
    try std.testing.expect(std.mem.find(u8, reset_bytes, project_config.disabled_servers_key) == null);
    try std.testing.expect(std.mem.find(u8, reset_bytes, "enableAllProjectMcpServers") == null);
}

test "indeterminate project MCP rejection may expose reduced settings" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    try tmp.dir.createDirPath(io_mod.getIo(), "workspace");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    const workspace = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "workspace");
    defer alloc.free(workspace);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);
    var approved = try store.applyProjectMcpMutation(alloc, .{
        .workspace_root = workspace,
        .action = .{ .approve = "docs" },
    });
    approved.deinit(alloc);
    store.failParentSyncAfterRenameForTest();

    try std.testing.expectError(
        error.SettingsCommitIndeterminate,
        store.applyProjectMcpMutation(alloc, .{
            .workspace_root = workspace,
            .action = .{ .reject = "docs" },
        }),
    );
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, project_config.disabled_servers_key) != null);
    try std.testing.expect(std.mem.find(u8, bytes, project_config.enabled_servers_key) == null);
}

test "indeterminate profile save preserves legacy data and the ordinary backup" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    const original =
        "{\"workspaces\":{\"/workspace/a\":{\"model\":\"legacy/model\",\"future\":true}}}\n";
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", original);
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);
    store.failParentSyncAfterRenameForTest();

    try std.testing.expectError(
        error.SettingsCommitIndeterminate,
        store.applyUserPatch(alloc, .{ .model_preference = .{ .provider = .gateway, .model = "user/model" } }),
    );
    var cleanup = store.takeFailureCleanup();
    defer cleanup.deinit(alloc);
    try std.testing.expectEqual(@as(usize, 0), cleanup.fields_removed);
    try std.testing.expectEqual(@as(usize, 0), cleanup.workspaces_changed);
    try std.testing.expectEqual(@as(usize, 0), cleanup.recovery_paths.len);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "legacy/model") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "user/model") != null);

    const backup_path = (try store.newestValidBackupPath(alloc)).?;
    defer alloc.free(backup_path);
    var recovery = try std.Io.Dir.openFileAbsolute(io_mod.getIo(), backup_path, .{});
    defer recovery.close(io_mod.getIo());
    const recovered = try io_mod.readFileToEnd(alloc, &recovery, max_settings_bytes + 1);
    defer alloc.free(recovered);
    try std.testing.expectEqualStrings(original, recovered);
}

test "read-only settings load under empty home creates no filesystem state" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io_mod.getIo(), "home");
    const home = try io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .read_only);
    defer store.deinit(alloc);

    var loaded = try store.loadPrimary(alloc);
    defer loaded.deinit(alloc);
    try std.testing.expect(loaded == .absent);
    try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io_mod.getIo(), "home/.fx", .{}));
}

test "read-only settings load under missing home is absent without creating state" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try io_mod.dirRealpathAlloc(alloc, tmp.dir, ".");
    defer alloc.free(root);
    const home = try std.Io.Dir.path.join(alloc, &.{ root, "missing-home" });
    defer alloc.free(home);

    var store = try Store.initFromHome(alloc, home, .read_only);
    defer store.deinit(alloc);
    try std.testing.expect(store.availability == .read_only_absent);

    var loaded = try store.loadPrimary(alloc);
    defer loaded.deinit(alloc);
    try std.testing.expect(loaded == .absent);
    try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io_mod.getIo(), "missing-home", .{}));
}

fn acceptShortcuts(object: std.json.Value) bool {
    _ = object;
    return true;
}

fn refuseShortcuts(object: std.json.Value) bool {
    _ = object;
    return false;
}

fn shortcutFixtureHome(alloc: Allocator, tmp: *std.testing.TmpDir, text: []const u8) ![]u8 {
    try tmp.dir.createDirPath(io_mod.getIo(), "home/.fx");
    try writeStoreFixture(tmp.dir, "home/.fx/settings.json", text);
    return io_mod.dirRealpathAlloc(alloc, tmp.dir, "home");
}

test "a shortcut set adds one key and keeps every other profile key" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"theme\":\"dark\",\"models\":{\"gateway\":\"openai/gpt-5\"},\"shortcuts\":{\"alt+m\":\"/model\"}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .shortcut = .{
        .key = "ctrl+2",
        .action_json = "\"/model\"",
        .check = acceptShortcuts,
    } });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);

    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"theme\":\"dark\"") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "openai/gpt-5") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "alt+m") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"ctrl+2\":\"/model\"") != null);
}

test "a shortcut set never replaces an occupied key, and the file stays byte-identical" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const text = "{\"shortcuts\":{\"ctrl+2\":\"/model\"}}\n";
    const home = try shortcutFixtureHome(alloc, &tmp, text);
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(error.ShortcutOccupied, store.applyUserPatch(alloc, .{ .shortcut = .{
        .key = "ctrl+2",
        .action_json = "\"/model\"",
        .check = acceptShortcuts,
    } }));
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(text, bytes);
}

test "a set refuses a shortcuts value that is not an object, and writes nothing" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const text = "{\"shortcuts\":[1,2]}\n";
    const home = try shortcutFixtureHome(alloc, &tmp, text);
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(error.ShortcutsMalformed, store.applyUserPatch(alloc, .{ .shortcut = .{
        .key = "ctrl+2",
        .action_json = "\"/model\"",
        .check = acceptShortcuts,
    } }));
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(text, bytes);
}

test "a write whose whole shortcuts object fails the check is never saved" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const text = "{\"shortcuts\":{\"alt+m\":\"/model\"}}\n";
    const home = try shortcutFixtureHome(alloc, &tmp, text);
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(error.ShortcutInvalid, store.applyUserPatch(alloc, .{ .shortcut = .{
        .key = "ctrl+2",
        .action_json = "\"/model\"",
        .check = refuseShortcuts,
    } }));
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(text, bytes);
}

test "an unset removes only its key, and an absent key changes nothing" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"theme\":\"light\",\"shortcuts\":{\"alt+m\":\"/model\",\"ctrl+2\":\"/model\"}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var removed = try store.applyUserPatch(alloc, .{ .shortcut = .{ .key = "ctrl+2", .action_json = null, .check = acceptShortcuts } });
    defer removed.deinit(alloc);
    try std.testing.expect(removed == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "ctrl+2") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "alt+m") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"theme\":\"light\"") != null);

    var again = try store.applyUserPatch(alloc, .{ .shortcut = .{ .key = "ctrl+2", .action_json = null, .check = acceptShortcuts } });
    defer again.deinit(alloc);
    try std.testing.expect(again == .unchanged);
}

test "an unset removes a malformed entry when the rest of the object is valid" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"shortcuts\":{\"ctrl+0\":{\"action\":\"x\"}}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var outcome = try store.applyUserPatch(alloc, .{ .shortcut = .{ .key = "ctrl+0", .action_json = null, .check = acceptShortcuts } });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "ctrl+0") == null);
}

test "a shortcut key with a space, an empty name, or too many bytes is refused before anything is read" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    try std.testing.expectError(error.InvalidSettingsFormat, store.applyUserPatch(alloc, .{ .shortcut = .{ .key = "ctrl 2", .action_json = null, .check = acceptShortcuts } }));
    const too_long: [max_shortcut_key_bytes + 1]u8 = @splat('x');
    try std.testing.expectError(error.InvalidSettingsFormat, store.applyUserPatch(alloc, .{ .shortcut = .{ .key = too_long[0..], .action_json = null, .check = acceptShortcuts } }));
    try std.testing.expectError(error.InvalidSettingsFormat, store.applyUserPatch(alloc, .{ .shortcut = .{ .key = "", .action_json = null, .check = acceptShortcuts } }));
}

test "a set refuses a chord the file already binds under another spelling" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const text = "{\"shortcuts\":{\"Alt+Ctrl+K\":\"/fast\"}}\n";
    const home = try shortcutFixtureHome(alloc, &tmp, text);
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    const chord = shortcut_rules.Chord.parse("ctrl+alt+k").?;
    try std.testing.expectError(error.ShortcutOccupied, store.applyUserPatch(alloc, .{ .shortcut = .{
        .chord = chord,
        .action_json = "\"/model\"",
        .check = acceptShortcuts,
    } }));
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expectEqualStrings(text, bytes);
}

test "an unset removes the chord under whatever spelling the file holds it" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"theme\":\"dark\",\"shortcuts\":{\"Alt+Ctrl+K\":\"/fast\",\"alt+m\":\"/model\"}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    const chord = shortcut_rules.Chord.parse("ctrl+alt+k").?;
    var outcome = try store.applyUserPatch(alloc, .{ .shortcut = .{ .chord = chord, .action_json = null, .check = acceptShortcuts } });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "Alt+Ctrl+K") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "alt+m") != null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"theme\":\"dark\"") != null);
}

test "the last unset removes the shortcuts key, so no empty object is left" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"theme\":\"light\",\"shortcuts\":{\"ctrl+2\":\"/model\"}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var removed = try store.applyUserPatch(alloc, .{ .shortcut = .{ .chord = shortcut_rules.Chord.parse("ctrl+2").?, .action_json = null, .check = acceptShortcuts } });
    defer removed.deinit(alloc);
    try std.testing.expect(removed == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "shortcuts") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "\"theme\":\"light\"") != null);
}

test "a command line is saved as a JSON string, with its quotes and backslashes escaped" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var added = try store.applyUserPatch(alloc, .{ .shortcut = .{
        .chord = shortcut_rules.Chord.parse("ctrl+f").?,
        .action_json = null,
        .command = "/a-1 \"q\" \\ z",
        .check = acceptShortcuts,
    } });
    defer added.deinit(alloc);
    try std.testing.expect(added == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"ctrl+f\":\"/a-1 \\\"q\\\" \\\\ z\"") != null);
}

test "an unset removes a reserved entry under another spelling" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{\"theme\":\"light\",\"shortcuts\":{\"Ctrl+C\":\"/fast\",\"alt+m\":\"/model\"}}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    // The first reserved table entry is Ctrl+C; the file holds it in another case.
    var outcome = try store.applyUserPatch(alloc, .{ .shortcut = .{ .chord = shortcut_rules.reserved[0].chord, .action_json = null, .check = acceptShortcuts } });
    defer outcome.deinit(alloc);
    try std.testing.expect(outcome == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "Ctrl+C") == null);
    try std.testing.expect(std.mem.find(u8, bytes, "alt+m") != null);
}

test "a set and an unset name one chord whatever its spelling" {
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const home = try shortcutFixtureHome(alloc, &tmp, "{}\n");
    defer alloc.free(home);
    var store = try Store.initFromHome(alloc, home, .writable);
    defer store.deinit(alloc);

    var added = try store.applyUserPatch(alloc, .{ .shortcut = .{
        .chord = shortcut_rules.Chord.parse("Alt+Ctrl+K").?,
        .action_json = "\"/effort low\"",
        .check = acceptShortcuts,
    } });
    defer added.deinit(alloc);
    try std.testing.expect(added == .committed);
    const bytes = try store.readPrimaryForTest(alloc);
    defer alloc.free(bytes);
    try std.testing.expect(std.mem.find(u8, bytes, "\"ctrl+alt+k\":\"/effort low\"") != null);

    try std.testing.expectError(error.ShortcutOccupied, store.applyUserPatch(alloc, .{ .shortcut = .{
        .chord = shortcut_rules.Chord.parse("ctrl+alt+k").?,
        .action_json = "\"/model\"",
        .check = acceptShortcuts,
    } }));
}

test "stable patches refuse experimental writes and preserve existing dev profile fields on unrelated writes" {
    const alloc = std.testing.allocator;
    const rejected = [_]UserSettingsPatch{
        .{ .experimental_hooks = true },
        .{ .experimental_sandbox_execution = true },
        .{ .experimental_monitor = true },
        .{ .experimental_mods = true },
        .{ .experimental_inline_tool_images = true },
        .{ .experimental_child_cooperation = true },
        .{ .experimental_remove_env_secrets = true },
        .{ .experimental_provider_usage = true },
        .{ .experimental_live_steering = true },
        .{ .sandbox_team = "acme" },
        .{ .sandbox_project = "web" },
        .{ .remove = "experimental.hooks" },
        .{ .remove = "env_allow" },
        .{ .remove = "sandbox_team" },
        .{ .remove = "sandbox_project" },
    };
    for (rejected) |patch| {
        try std.testing.expectError(error.InvalidSettingsFormat, validateUserPatchFor(patch, false));
    }

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var root = try std.json.parseFromSliceLeaky(
        std.json.Value,
        arena.allocator(),
        \\{"experimental":{"mods":true,"hooks":true,"sandbox_execution":true},"env_allow":["GH_TOKEN"],"sandbox_team":"acme","sandbox_project":"web","fast_mode":false}
    ,
        .{},
    );
    const application = try applyUserPatchToRootFor(arena.allocator(), &root, .{ .fast_mode = true }, false);
    try std.testing.expect(application.changed);
    try std.testing.expect(root.object.get("fast_mode").?.bool);
    try std.testing.expect(root.object.get("experimental").?.object.get("mods").?.bool);
    try std.testing.expect(root.object.get("experimental").?.object.get("hooks").?.bool);
    try std.testing.expect(root.object.get("experimental").?.object.get("sandbox_execution").?.bool);
    try std.testing.expectEqualStrings("GH_TOKEN", root.object.get("env_allow").?.array.items[0].string);
    try std.testing.expectEqualStrings("acme", root.object.get("sandbox_team").?.string);
    try std.testing.expectEqualStrings("web", root.object.get("sandbox_project").?.string);
}
