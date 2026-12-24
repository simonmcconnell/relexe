const build_options = @import("build_options");
const builtin = @import("builtin");
const std = @import("std");
const fs = std.fs;
const mem = std.mem;
const DotEnv = @import("dotenv.zig").DotEnv;
const utils = @import("utils.zig");

pub const Release = struct {
    allocator: mem.Allocator,
    env: std.BufMap,
    erts_vsn: []const u8,
    vsn_dir: []const u8,
    root: []const u8,

    pub fn get(self: Release, key: []const u8) []const u8 {
        return self.env.get(key).?;
    }

    pub fn path(self: Release, parts: []const []const u8) ![]const u8 {
        return fs.path.join(self.allocator, parts);
    }

    pub fn executable(self: Release, name: []const u8) ![]const u8 {
        const erts_dir = try std.fmt.allocPrint(self.allocator, "erts-{s}", .{self.erts_vsn});
        const bundled = try self.path(&.{ self.root, erts_dir, "bin", name });
        fs.accessAbsolute(bundled, .{}) catch |err| switch (err) {
            error.FileNotFound => return name,
            else => return err,
        };
        return bundled;
    }

    pub fn runtimeConfig(self: *Release) !void {
        const config = self.get("RELEASE_SYS_CONFIG");
        const source = try std.fmt.allocPrint(self.allocator, "{s}.config", .{config});
        const contents = try fs.cwd().readFileAlloc(self.allocator, source, std.math.maxInt(usize));
        if (mem.indexOf(u8, contents, "RUNTIME_CONFIG=true") == null) return;

        const tmp = self.get("RELEASE_TMP");
        try fs.cwd().makePath(tmp);
        const stem = try std.fmt.allocPrint(self.allocator, "{s}-{x}.runtime", .{
            build_options.RELEASE_NAME, std.crypto.random.int(u64),
        });
        const copy = try self.path(&.{ tmp, stem });
        const destination = try std.fmt.allocPrint(self.allocator, "{s}.config", .{copy});
        const file = try fs.cwd().createFile(destination, .{ .exclusive = true });
        defer file.close();
        try file.writeAll(contents);
        try self.env.put("RELEASE_SYS_CONFIG", copy);
    }
};

pub fn init(allocator: mem.Allocator, prog: []const u8, command: []const u8) !Release {
    const root = try fs.path.resolve(allocator, &.{ try fs.selfExeDirPathAlloc(allocator), ".." });
    const versions = try utils.read(allocator, &.{ root, "releases", "start_erl.data" }, 1024);
    var tokens = mem.tokenize(u8, versions, " \t\r\n");
    const erts_vsn = tokens.next() orelse return error.InvalidStartErlData;
    const default_version = tokens.next() orelse return error.InvalidStartErlData;
    var env = try std.process.getEnvMap(allocator);
    if (builtin.os.tag == .windows) {
        // Windows lookups are case-insensitive. Normalize before applying overrides.
        var normalized = std.BufMap.init(allocator);
        var entries = env.iterator();
        while (entries.next()) |entry| {
            const key = try std.ascii.allocUpperString(allocator, entry.key_ptr.*);
            try normalized.put(key, entry.value_ptr.*);
        }
        env.deinit();
        env = normalized;
    }

    const version = nonempty(env, "RELEASE_VSN") orelse default_version;
    const vsn_dir = try fs.path.join(allocator, &.{ root, "releases", version });
    try fs.accessAbsolute(vsn_dir, .{});

    const override_file = try std.fmt.allocPrint(allocator, ".env.{s}", .{command});
    const override_path = try fs.path.join(allocator, &.{ vsn_dir, override_file });
    const default_path = try fs.path.join(allocator, &.{ vsn_dir, ".env" });
    if ((try readEnv(allocator, override_path)) orelse (try readEnv(allocator, default_path))) |contents| {
        var dotenv = DotEnv.init(allocator);
        defer dotenv.deinit();
        try dotenv.parse(contents);
        var entries = dotenv.map.iterator();
        while (entries.next()) |entry| {
            const key = if (builtin.os.tag == .windows)
                try std.ascii.allocUpperString(allocator, entry.key_ptr.*)
            else
                entry.key_ptr.*;
            try env.put(key, entry.value_ptr.*);
        }
    }

    try env.put("RELEASE_ROOT", root);
    try env.put("RELEASE_COMMAND", command);
    try env.put("RELEASE_VSN", version);
    try env.put("RELEASE_VSN_DIR", vsn_dir);
    try env.put("ERTS_VSN", erts_vsn);
    try setDefault(&env, "RELEASE_PROG", fs.path.basename(prog));
    try setDefault(&env, "RELEASE_NAME", build_options.RELEASE_NAME);
    try setDefault(&env, "RELEASE_NODE", env.get("RELEASE_NAME").?);
    if (nonempty(env, "RELEASE_COOKIE") == null) {
        const cookie = try utils.read(allocator, &.{ root, "releases", "COOKIE" }, 1024);
        try env.put("RELEASE_COOKIE", mem.trimRight(u8, cookie, "\r\n"));
    }
    try setDefault(&env, "RELEASE_MODE", "embedded");
    try setDefault(&env, "RELEASE_DISTRIBUTION", "sname");
    try setDefault(&env, "RELEASE_TMP", try fs.path.join(allocator, &.{ root, "tmp" }));
    try setDefault(&env, "RELEASE_VM_ARGS", try fs.path.join(allocator, &.{ vsn_dir, "vm.args" }));
    try setDefault(&env, "RELEASE_REMOTE_VM_ARGS", try fs.path.join(allocator, &.{ vsn_dir, "remote.vm.args" }));
    try setDefault(&env, "RELEASE_SYS_CONFIG", try fs.path.join(allocator, &.{ vsn_dir, "sys" }));
    try setDefault(&env, "RELEASE_BOOT_SCRIPT", "start");
    try setDefault(&env, "RELEASE_BOOT_SCRIPT_CLEAN", "start_clean");

    const distribution = env.get("RELEASE_DISTRIBUTION").?;
    if (!mem.eql(u8, distribution, "none") and !mem.eql(u8, distribution, "name") and !mem.eql(u8, distribution, "sname")) {
        utils.fatal("Expected RELEASE_DISTRIBUTION to be sname, name, or none, got: {s}", .{distribution});
    }
    const mode = env.get("RELEASE_MODE").?;
    if (!mem.eql(u8, mode, "embedded") and !mem.eql(u8, mode, "interactive")) {
        utils.fatal("Expected RELEASE_MODE to be embedded or interactive, got: {s}", .{mode});
    }

    return Release{ .allocator = allocator, .env = env, .erts_vsn = erts_vsn, .vsn_dir = vsn_dir, .root = root };
}

fn nonempty(env: std.BufMap, key: []const u8) ?[]const u8 {
    const value = env.get(key) orelse return null;
    return if (value.len == 0) null else value;
}

fn setDefault(env: *std.BufMap, key: []const u8, value: []const u8) !void {
    if (nonempty(env.*, key) == null) try env.put(key, value);
}

fn readEnv(allocator: mem.Allocator, path: []const u8) !?[]const u8 {
    return fs.cwd().readFileAlloc(allocator, path, 1_000_000) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
}
