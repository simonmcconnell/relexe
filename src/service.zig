const build_options = @import("build_options");
const std = @import("std");
const fmt = std.fmt;
const mem = std.mem;
const Release = @import("release.zig").Release;
const utils = @import("utils.zig");

pub fn run(rel: *Release, command: []const u8) !void {
    const allocator = rel.allocator;
    const name = rel.get("RELEASE_NAME");
    const service_name = try fmt.allocPrint(allocator, "{s}_{s}", .{ name, name });
    var argv = std.ArrayList([]const u8).init(allocator);
    defer argv.deinit();
    try argv.appendSlice(&.{ try rel.executable("erlsrv.exe"), command });

    if (mem.eql(u8, command, "add")) {
        const distribution = rel.get("RELEASE_DISTRIBUTION");
        if (mem.eql(u8, distribution, "none")) {
            utils.fatal("RELEASE_DISTRIBUTION is required to add a service", .{});
        }
        try rel.runtimeConfig();

        try argv.appendSlice(&.{
            service_name,
            "-internalservicename",
            service_name,
            try fmt.allocPrint(allocator, "-{s}", .{distribution}),
            rel.get("RELEASE_NODE"),
        });
        for ([_][]const u8{
            "RELEASE_ROOT", "RELEASE_NAME",    "RELEASE_VSN", "RELEASE_MODE",       "RELEASE_COOKIE",
            "RELEASE_NODE", "RELEASE_VM_ARGS", "RELEASE_TMP", "RELEASE_SYS_CONFIG",
        }) |key| {
            try argv.appendSlice(&.{ "-env", try fmt.allocPrint(allocator, "{s}={s}", .{ key, rel.get(key) }) });
        }
        const mode = if (build_options.REBOOT_AFTER_CONFIG) "-elixir config_provider_reboot_mode" else "-mode";
        const args = try fmt.allocPrint(
            allocator,
            "-setcookie \"{s}\" -config \"{s}\" {s} {s} -boot \"{s}\" -boot_var RELEASE_LIB \"{s}\" -args_file \"{s}\"",
            .{
                rel.get("RELEASE_COOKIE"),
                rel.get("RELEASE_SYS_CONFIG"),
                mode,
                rel.get("RELEASE_MODE"),
                try rel.path(&.{ rel.vsn_dir, rel.get("RELEASE_BOOT_SCRIPT") }),
                try rel.path(&.{ rel.root, "lib" }),
                rel.get("RELEASE_VM_ARGS"),
            },
        );
        try argv.appendSlice(&.{ "-args", args, "-workdir", rel.root });
    } else if (!mem.eql(u8, command, "list") and !mem.eql(u8, command, "help")) {
        try argv.append(service_name);
    }

    try utils.runChild(allocator, argv.items, &rel.env);
}
