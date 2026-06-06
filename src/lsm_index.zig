//! Model LSM: write masuk memtable, flush menjadi SSTable immutable, read menggabungkan keduanya.
//!
//! LSM menukar biaya: write menjadi murah/berurutan, tetapi read mungkin harus
//! memeriksa beberapa tabel. Production LSM menambah WAL, Bloom filter, dan compaction.
//!
//! CONTOH DATABASE / ENGINE:
//! RocksDB, LevelDB, Cassandra, ScyllaDB, HBase, dan TiKV memakai keluarga LSM.
//! Struktur ini umum pada sistem write-heavy, log, time-series, dan distributed
//! key-value store karena write dapat dikumpulkan lalu ditulis berurutan.
//!
//! KELEBIHAN:
//! - Write throughput tinggi dan cocok untuk append-heavy workload.
//! - SSTable immutable memudahkan snapshot, replikasi, dan recovery.
//! - Data lama dapat dikompresi saat compaction.
//!
//! KEKURANGAN:
//! - Read mungkin memeriksa beberapa SSTable sebelum menemukan key.
//! - Compaction memakai CPU dan I/O tambahan serta dapat menimbulkan latency spike.
//! - Write amplification: satu record dapat ditulis ulang beberapa kali.
//! - Range scan harus menggabungkan beberapa sumber data yang terurut.
const std = @import("std");
const sorted = @import("sorted_index.zig");

pub const LsmIndex = struct {
    /// Memtable adalah data terbaru yang masih mutable dan berada di RAM.
    memtable: sorted.SortedIndex = .{},
    /// Setiap slice adalah SSTable immutable. Urutan array: lama ke baru.
    sstables: std.ArrayList([]sorted.Entry) = .empty,

    pub fn deinit(self: *LsmIndex, allocator: std.mem.Allocator) void {
        self.memtable.deinit(allocator);
        // Bebaskan isi setiap SSTable sebelum membebaskan daftar SSTable.
        for (self.sstables.items) |table| allocator.free(table);
        self.sstables.deinit(allocator);
    }

    /// Write hanya menyentuh memtable. Database nyata juga menulis WAL agar
    /// perubahan dapat dipulihkan setelah crash.
    pub fn put(self: *LsmIndex, allocator: std.mem.Allocator, key: i32, value: i32) !void {
        try self.memtable.insert(allocator, .{ .key = key, .value = value });
    }

    /// Flush mengubah memtable mutable menjadi SSTable immutable.
    pub fn flush(self: *LsmIndex, allocator: std.mem.Allocator) !void {
        // Pindahkan ownership buffer memtable, tanpa menyalin seluruh entry.
        const table = try self.memtable.entries.toOwnedSlice(allocator);
        // Jika append daftar gagal, slice yang sudah dipindahkan harus dibebaskan.
        errdefer allocator.free(table);
        try self.sstables.append(allocator, table);
        // Memtable baru mulai kosong; SSTable lama tidak pernah dimutasi.
        self.memtable = .{};
    }

    /// Traversal dimulai dari data terbaru agar update terbaru menang.
    /// Worst case read di contoh ini: O(T log N), T = jumlah SSTable.
    pub fn get(self: *const LsmIndex, key: i32) ?i32 {
        // Memtable selalu paling baru, sehingga diperiksa pertama.
        if (find(&self.memtable, key)) |entry| return entry.value;
        var i = self.sstables.items.len;
        while (i > 0) {
            // Berjalan mundur: SSTable paling baru menuju paling lama.
            i -= 1;
            const table = self.sstables.items[i];
            const at = seekSlice(table, key);
            if (at < table.len and table[at].key == key) return table[at].value;
        }
        return null;
    }

    fn find(index: *const sorted.SortedIndex, key: i32) ?sorted.Entry {
        const at = index.seek(key);
        return if (at < index.entries.items.len and index.entries.items[at].key == key) index.entries.items[at] else null;
    }

    /// Binary search khusus slice immutable SSTable.
    fn seekSlice(entries: []const sorted.Entry, key: i32) usize {
        var low: usize = 0;
        var high = entries.len;
        while (low < high) {
            const mid = low + (high - low) / 2;
            if (entries[mid].key < key) low = mid + 1 else high = mid;
        }
        return low;
    }
};

test "lsm membaca nilai paling baru" {
    const a = std.testing.allocator;
    var index: LsmIndex = .{};
    defer index.deinit(a);
    try index.put(a, 7, 70);
    try index.flush(a);
    try index.put(a, 7, 700);
    try std.testing.expectEqual(@as(?i32, 700), index.get(7));
}
