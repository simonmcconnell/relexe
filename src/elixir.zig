const build_options = @import("build_options");
const builtin = @import("builtin");
const std = @import("std");
const mem = std.mem;
const fmt = std.fmt;
const Release = @import("release.zig").Release;
const utils = @import("utils.zig");

pub const Command = enum { start, start_iex, eval, rpc, remote };

/// The arguments below mirror the Windows Mix release launcher and elixir.bat.
pub fn run(rel: *Release, command: Command, expression: []const u8, extra: []const []const u8) !void {
    const allocator = rel.allocator;
    const starts_release = command == .start or command == .start_iex;
    const uses_iex = command == .start_iex or command == .remote;
    const remote = command == .remote or command == .rpc;
    if (starts_release or command == .eval) try rel.runtimeConfig();

    var argv = std.ArrayList([]const u8).init(allocator);
    defer argv.deinit();
    try argv.append(try rel.executable(if (builtin.os.tag == .windows) "erl.exe" else "erl"));
    try argv.appendSlice(&.{ "-setcookie", rel.get("RELEASE_COOKIE") });

    if (remote) try argv.append("-hidden");
    const distribution = rel.get("RELEASE_DISTRIBUTION");
    if ((starts_release or remote) and !mem.eql(u8, distribution, "none")) {
        const node = rel.get("RELEASE_NODE");
        const name = if (remote) try fmt.allocPrint(allocator, "{s}-{d}-{s}", .{
            if (command == .rpc) "rpc" else "rem", std.crypto.random.int(u16), node,
        }) else node;
        try argv.appendSlice(&.{ try fmt.allocPrint(allocator, "-{s}", .{distribution}), name });
    }

    const boot_script = rel.get(if (starts_release) "RELEASE_BOOT_SCRIPT" else "RELEASE_BOOT_SCRIPT_CLEAN");
    try argv.appendSlice(&.{
        "-boot",                                                              try rel.path(&.{ rel.vsn_dir, boot_script }),
        "-boot_var",                                                          "RELEASE_LIB",
        try rel.path(&.{ rel.root, "lib" }),                                  "-args_file",
        rel.get(if (remote) "RELEASE_REMOTE_VM_ARGS" else "RELEASE_VM_ARGS"),
    });
    if (starts_release or command == .eval) {
        try argv.appendSlice(&.{ "-config", rel.get("RELEASE_SYS_CONFIG") });
    }
    if (starts_release) {
        if (build_options.REBOOT_AFTER_CONFIG) {
            try argv.appendSlice(&.{ "-elixir", "config_provider_reboot_mode", rel.get("RELEASE_MODE") });
        } else {
            try argv.appendSlice(&.{ "-mode", rel.get("RELEASE_MODE") });
        }
    }

    try argv.append("-noshell");
    if (uses_iex) {
        try argv.appendSlice(&.{ "-user", "elixir", "-extra", "+iex" });
    } else {
        try argv.appendSlice(&.{ "-s", "elixir", "start_cli", "-extra" });
    }

    switch (command) {
        .start, .start_iex => try argv.append("--no-halt"),
        .eval => try argv.appendSlice(&.{ "--eval", expression, "--" }),
        .remote => try argv.appendSlice(&.{ "--no-halt", "--remsh", rel.get("RELEASE_NODE") }),
        .rpc => try argv.appendSlice(&.{ "--rpc-eval", rel.get("RELEASE_NODE"), expression }),
    }
    try argv.appendSlice(extra);

    // ERTS tokenizes ERL_AFLAGS as VM switches, including quoted values.
    if (rel.env.get("ELIXIR_ERL_OPTIONS")) |options| {
        const existing = rel.env.get("ERL_AFLAGS") orelse "";
        try rel.env.put("ERL_AFLAGS", try fmt.allocPrint(allocator, "{s} {s}", .{ existing, options }));
    }

    try utils.runChild(allocator, argv.items, &rel.env);
}
