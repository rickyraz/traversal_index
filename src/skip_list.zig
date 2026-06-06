//! Skip list deterministik untuk belajar traversal horizontal lalu turun level.
//!
//! Level bawah memuat semua node. Level lebih tinggi bertindak seperti jalur
//! cepat. Skip list production biasanya menentukan tinggi secara acak.
//!
//! CONTOH DATABASE / ENGINE:
//! Redis memakai skip list bersama hash table untuk sorted set. Memtable pada
//! beberapa LSM engine juga dapat memakai skip list karena insert terurutnya
//! lebih murah dibanding menggeser isi array.
//!
//! KELEBIHAN:
//! - Lookup, insert, dan delete rata-rata O(log N).
//! - Implementasi ordered structure relatif sederhana dibanding balanced tree.
//! - Mudah mendukung range scan dengan berjalan pada level nol.
//!
//! KEKURANGAN:
//! - Kompleksitas worst-case O(N) karena keseimbangan bersifat probabilistik.
//! - Banyak pointer meningkatkan penggunaan memori dan kurang ramah CPU cache.
//! - Kurang cocok untuk page disk karena pointer/node kecil tersebar di memori.
const std = @import("std");

const max_level = 6;
const Node = struct {
    key: i32,
    value: i32,
    /// `next[i]` menunjuk node berikutnya pada level i; null berarti ujung.
    next: [max_level]?*Node = [_]?*Node{null} ** max_level,
};

pub const SkipList = struct {
    /// Sentinel head menyederhanakan kasus insert sebelum key terkecil.
    head: Node = .{ .key = std.math.minInt(i32), .value = 0 },

    pub fn deinit(self: *SkipList, allocator: std.mem.Allocator) void {
        // Semua node hadir di level nol, jadi cukup bebaskan lewat level itu.
        var cursor = self.head.next[0];
        while (cursor) |node| {
            cursor = node.next[0];
            allocator.destroy(node);
        }
    }

    pub fn insert(self: *SkipList, allocator: std.mem.Allocator, key: i32, value: i32) !void {
        // `update[i]` mengingat predecessor tempat node baru disambungkan.
        var update: [max_level]*Node = undefined;
        var cursor = &self.head;
        var level: usize = max_level;
        // Mulai dari jalur tercepat, bergerak kanan, lalu turun satu level.
        while (level > 0) {
            level -= 1;
            while (cursor.next[level]) |next| {
                if (next.key >= key) break;
                cursor = next;
            }
            update[level] = cursor;
        }
        if (cursor.next[0]) |next| {
            if (next.key == key) {
                next.value = value;
                return;
            }
        }
        // Allocate node hanya setelah dipastikan key belum ada.
        const node = try allocator.create(Node);
        node.* = .{ .key = key, .value = value };
        const height = levelFor(key);
        for (0..height) |i| {
            // Sisipkan node di antara predecessor dan successor pada tiap level.
            node.next[i] = update[i].next[i];
            update[i].next[i] = node;
        }
    }

    /// Lookup rata-rata O(log N) bila distribusi tinggi seimbang.
    pub fn get(self: *const SkipList, key: i32) ?i32 {
        var cursor: *const Node = &self.head;
        var level: usize = max_level;
        while (level > 0) {
            level -= 1;
            while (cursor.next[level]) |next| {
                if (next.key >= key) break;
                cursor = next;
            }
        }
        // Setelah traversal, kandidat hanya mungkin node berikutnya di level nol.
        const candidate = cursor.next[0] orelse return null;
        return if (candidate.key == key) candidate.value else null;
    }

    /// Tinggi deterministik membuat tes repeatable. Ini alat belajar, bukan
    /// distribusi probabilistik ideal untuk workload production.
    fn levelFor(key: i32) usize {
        const bits: u32 = @bitCast(key);
        return @min(@as(usize, @ctz(bits | 1)) + 1, max_level);
    }
};

test "skip list mencari melalui beberapa level" {
    const a = std.testing.allocator;
    var index: SkipList = .{};
    defer index.deinit(a);
    for (1..50) |key| try index.insert(a, @intCast(key), @intCast(key * 10));
    try std.testing.expectEqual(@as(?i32, 320), index.get(32));
    try std.testing.expectEqual(@as(?i32, null), index.get(99));
}
