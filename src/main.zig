const std = @import("std");
const indexes = @import("traversal_index");

/// Entry point demo. `std.process.Init` dari Zig 0.16 menyediakan allocator,
/// argumen proses, dan objek I/O secara eksplisit.
pub fn main(init: std.process.Init) !void {
    // Arena cocok untuk data yang masa hidupnya sama dengan proses demo.
    const allocator = init.arena.allocator();
    // Buffered writer mengurangi syscall kecil; flush mengirim sisa buffer.
    var out_buffer: [4096]u8 = undefined;
    var out = std.Io.File.Writer.init(.stdout(), init.io, &out_buffer);
    defer out.interface.flush() catch {};

    // Demo 1: data disimpan terurut walaupun urutan insert acak.
    var sorted: indexes.sorted_index.SortedIndex = .{};
    defer sorted.deinit(allocator);
    for ([_]i32{ 50, 10, 40, 20, 30 }) |key| try sorted.insert(allocator, .{ .key = key, .value = key * 10 });
    const rows = try sorted.range(allocator, 20, 40);
    try out.interface.print("Sorted/B+Tree-like: seek(20), lalu scan = {any}\n", .{rows});

    // Demo 2: nilai 999 di memtable menutupi nilai 100 pada SSTable lama.
    var lsm: indexes.lsm_index.LsmIndex = .{};
    defer lsm.deinit(allocator);
    try lsm.put(allocator, 10, 100);
    try lsm.flush(allocator);
    try lsm.put(allocator, 10, 999);
    try out.interface.print("LSM: cari memtable lalu SSTable, key 10 = {?}\n", .{lsm.get(10)});

    // Demo 3: pencarian memakai jalur cepat pada level tinggi.
    var skip: indexes.skip_list.SkipList = .{};
    defer skip.deinit(allocator);
    for (1..40) |key| try skip.insert(allocator, @intCast(key), @intCast(key * 10));
    try out.interface.print("Skip list: traversal level tinggi ke bawah, key 32 = {?}\n", .{skip.get(32)});

    // Demo 4: "data" dan "database" berbagi jalur prefix yang sama.
    var trie: indexes.trie.Trie = .{};
    defer trie.deinit(allocator);
    try trie.insert(allocator, "data", 1);
    try trie.insert(allocator, "database", 2);
    try trie.insert(allocator, "date", 3);
    try out.interface.print("Trie: traversal byte prefix \"data\", jumlah hasil = {}\n", .{trie.countPrefix("data")});

    // Demo 5: Redis ZSET memakai dua struktur untuk dua pola query berbeda.
    var leaderboard: indexes.redis_zset.RedisZSet = .{};
    defer leaderboard.deinit(allocator);
    try leaderboard.add(allocator, "andi", 100);
    try leaderboard.add(allocator, "budi", 200);
    try leaderboard.add(allocator, "citra", 150);
    try out.interface.print("Redis ZSET: score andi = {?}, ranking terurut = {any}\n", .{
        leaderboard.score("andi"),
        leaderboard.rangeByRank(0, 3),
    });
}
