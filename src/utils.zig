const builtin = @import("builtin");
const std = @import("std");

pub fn runChild(allocator: std.mem.Allocator, argv: []const []const u8, env: *const std.BufMap) !void {
    const child = try std.ChildProcess.init(argv, allocator);
    defer child.deinit();
    child.env_map = env;
    if (builtin.os.tag == .windows) {
        const windows = std.os.windows;
        try child.spawn();
        defer windows.CloseHandle(child.handle);
        defer windows.CloseHandle(child.thread_handle);
        try windows.WaitForSingleObjectEx(child.handle, windows.INFINITE, false);
        var result: windows.DWORD = undefined;
        if (windows.kernel32.GetExitCodeProcess(child.handle, &result) == 0) {
            return error.GetExitCodeFailed;
        }
        if (result != 0) windows.kernel32.ExitProcess(result);
        return;
    }

    switch (try child.spawnAndWait()) {
        .Exited => |status| if (status != 0) std.process.exit(status),
        .Signal => |signal| std.process.exit(@intCast(u8, 128 + std.math.min(signal, 127))),
        else => std.process.exit(1),
    }
}

// read contents of a file
pub fn read(allocator: std.mem.Allocator, paths: []const []const u8, max_bytes: usize) ![]u8 {
    const path = try std.fs.path.resolve(allocator, paths);
    var f = try std.fs.openFileAbsolute(path, .{});
    defer f.close();
    return f.readToEndAlloc(allocator, max_bytes);
}

pub fn fatal(comptime format: []const u8, args: anytype) noreturn {
    std.log.err(format, args);
    std.process.exit(1);
}
