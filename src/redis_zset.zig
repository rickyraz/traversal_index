//! Model edukatif Redis Sorted Set (ZSET) dengan "dual structure".
//!
//! Redis bukan database yang seluruhnya dibangun dari skip list. Skip list
//! berperan khusus pada ZSET besar/full encoding. Secara konseptual:
//!
//! - dict/hash table: member -> score, lookup member rata-rata O(1).
//! - skip list: data terurut berdasarkan score, range/rank rata-rata O(log N + K).
//!
//! Redis nyata memakai listpack untuk ZSET kecil agar hemat memori, lalu dapat
//! beralih ke skiplist + dict ketika batas konfigurasi terlewati. Contoh ini
//! langsung memakai full encoding dan menyederhanakan skip list menjadi array
//! terurut supaya fokus pada alasan adanya dua struktur.
//!
//! KELEBIHAN DUAL STRUCTURE:
//! - Lookup score berdasarkan member cepat.
//! - Leaderboard dan range berdasarkan score cepat.
//!
//! KEKURANGAN DUAL STRUCTURE:
//! - Setiap data disimpan pada dua struktur sehingga memakai memori tambahan.
//! - Setiap insert, update score, dan delete harus menjaga keduanya konsisten.
const std = @import("std");

/// Entry terurut memakai score dahulu, lalu member sebagai tie-breaker.
pub const RankedEntry = struct {
    member: []const u8,
    score: i64,
};

pub const RedisZSet = struct {
    /// Simulasi dict Redis: member menjadi key dan score menjadi value.
    by_member: std.StringHashMapUnmanaged(i64) = .empty,

    /// Simulasi traversal level nol skip list, selalu terurut menaik.
    by_score: std.ArrayList(RankedEntry) = .empty,

    pub fn deinit(self: *RedisZSet, allocator: std.mem.Allocator) void {
        // String key dimiliki oleh ZSET, sehingga harus dibebaskan satu per satu.
        var keys = self.by_member.keyIterator();
        while (keys.next()) |member| allocator.free(member.*);
        self.by_member.deinit(allocator);
        self.by_score.deinit(allocator);
    }

    /// Setara mental model `ZADD key score member`.
    pub fn add(self: *RedisZSet, allocator: std.mem.Allocator, member: []const u8, new_score: i64) !void {
        if (self.by_member.getEntry(member)) |existing| {
            // Update harus menghapus urutan lama sebelum memasukkan score baru.
            self.removeRanked(existing.key_ptr.*, existing.value_ptr.*);
            existing.value_ptr.* = new_score;
            try self.insertRanked(allocator, .{ .member = existing.key_ptr.*, .score = new_score });
            return;
        }

        // Duplikasi membuat lifetime member tidak bergantung pada input caller.
        const owned_member = try allocator.dupe(u8, member);
        errdefer allocator.free(owned_member);

        // Masukkan dict dahulu; errdefer menjaga atomicity jika insert kedua gagal.
        try self.by_member.putNoClobber(allocator, owned_member, new_score);
        errdefer _ = self.by_member.remove(owned_member);
        try self.insertRanked(allocator, .{ .member = owned_member, .score = new_score });
    }

    /// Lookup member memakai hash table, rata-rata O(1).
    pub fn score(self: *const RedisZSet, member: []const u8) ?i64 {
        return self.by_member.get(member);
    }

    /// Mengambil posisi member dalam urutan score.
    ///
    /// Redis skip list nyata menyimpan span pada setiap level agar rank dapat
    /// ditemukan rata-rata O(log N). Array sederhana ini melakukan scan O(N).
    pub fn rank(self: *const RedisZSet, member: []const u8) ?usize {
        for (self.by_score.items, 0..) |entry, position| {
            if (std.mem.eql(u8, entry.member, member)) return position;
        }
        return null;
    }

    /// Mengembalikan slice borrowed; valid selama ZSET tidak dimutasi.
    pub fn rangeByRank(self: *const RedisZSet, start: usize, count: usize) []const RankedEntry {
        if (start >= self.by_score.items.len) return &.{};
        const end = @min(start + count, self.by_score.items.len);
        return self.by_score.items[start..end];
    }

    fn insertRanked(self: *RedisZSet, allocator: std.mem.Allocator, entry: RankedEntry) !void {
        var at: usize = 0;
        while (at < self.by_score.items.len and lessThan(self.by_score.items[at], entry)) : (at += 1) {}
        try self.by_score.insert(allocator, at, entry);
    }

    fn removeRanked(self: *RedisZSet, member: []const u8, score_value: i64) void {
        for (self.by_score.items, 0..) |entry, at| {
            if (entry.score == score_value and std.mem.eql(u8, entry.member, member)) {
                _ = self.by_score.orderedRemove(at);
                return;
            }
        }
    }

    fn lessThan(left: RankedEntry, right: RankedEntry) bool {
        if (left.score != right.score) return left.score < right.score;
        return std.mem.order(u8, left.member, right.member) == .lt;
    }
};

test "redis zset menggabungkan lookup member dan traversal ranking" {
    const allocator = std.testing.allocator;
    var leaderboard: RedisZSet = .{};
    defer leaderboard.deinit(allocator);

    try leaderboard.add(allocator, "andi", 100);
    try leaderboard.add(allocator, "budi", 200);
    try leaderboard.add(allocator, "citra", 150);

    try std.testing.expectEqual(@as(?i64, 100), leaderboard.score("andi"));
    try std.testing.expectEqual(@as(?usize, 2), leaderboard.rank("budi"));

    // Update score harus terlihat konsisten pada hash table dan urutan ranking.
    try leaderboard.add(allocator, "andi", 300);
    try std.testing.expectEqual(@as(?i64, 300), leaderboard.score("andi"));
    try std.testing.expectEqualStrings("andi", leaderboard.rangeByRank(2, 1)[0].member);
}
