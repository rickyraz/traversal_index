//! Model sederhana leaf B+Tree: data terurut, seek biner, lalu scan berurutan.
//!
//! Database nyata menyimpan node B+Tree dalam page disk. Contoh ini hanya
//! menyimpan satu "leaf besar" di RAM agar pola traversal mudah terlihat.
//! Invariant terpenting: `entries` harus selalu terurut berdasarkan `key`.
//!
//! CATATAN TENTANG COUNTING / POSITION:
//! B-Tree sangat bagus untuk pencarian cepat O(log N) dan range scan berurutan.
//! Namun, B-Tree standar tidak menyimpan jumlah record di setiap subtree pada
//! internal node. Karena itu, index dapat mencari `id = 50000`, tetapi tidak
//! langsung mengetahui record mana yang berada pada posisi/rank ke-50000.
//!
//! Query seperti `OFFSET 50000` biasanya tetap harus berjalan melewati 50.000
//! entry sebelum mengambil hasil berikutnya. Kemampuan mencari berdasarkan rank
//! membutuhkan struktur tambahan, misalnya subtree count pada setiap internal
//! node. Struktur yang ditambah metadata tersebut biasa disebut order-statistic
//! tree. Metadata count juga harus diperbarui setiap insert, delete, dan split.
//!
//! CONTOH DATABASE / ENGINE:
//! PostgreSQL, MySQL InnoDB, SQLite, dan MongoDB WiredTiger memakai keluarga
//! B-Tree/B+Tree untuk index umum. Leaf page yang saling terhubung membuat range
//! scan efisien, sedangkan fan-out besar menjaga tinggi tree tetap rendah.
//!
//! KELEBIHAN:
//! - Point lookup, insert, dan delete pada tree seimbang: O(log N).
//! - Range scan dan ORDER BY pada kolom index sangat efisien.
//! - Cocok untuk page disk dan workload OLTP umum.
//!
//! KEKURANGAN:
//! - Random write dapat memicu page split dan random I/O.
//! - Menjaga tree seimbang menambah biaya write.
//! - OFFSET besar tetap melakukan discard work tanpa metadata rank tambahan.
const std = @import("std");

/// Satu pasangan key-value, analog dengan satu record pada leaf index.
pub const Entry = struct { key: i32, value: i32 };

pub const SortedIndex = struct {
    /// ArrayList adalah array dinamis. Elemen berdekatan di memori sehingga
    /// scan berurutan ramah CPU cache, tetapi insert di tengah perlu menggeser data.
    entries: std.ArrayList(Entry) = .empty,

    /// Melepas kapasitas heap milik ArrayList. Pemanggil menyediakan allocator
    /// yang sama dengan allocator saat insert.
    pub fn deinit(self: *SortedIndex, allocator: std.mem.Allocator) void {
        self.entries.deinit(allocator);
    }

    /// Insert menjaga invariant urutan. Kompleksitas seek O(log N), tetapi
    /// pergeseran elemen ArrayList membuat keseluruhan insert menjadi O(N).
    pub fn insert(self: *SortedIndex, allocator: std.mem.Allocator, entry: Entry) !void {
        // Cari posisi pertama yang key-nya >= key baru.
        const at = self.seek(entry.key);
        // Key unik: jika sudah ada, lakukan update in-place.
        if (at < self.entries.items.len and self.entries.items[at].key == entry.key) {
            self.entries.items[at].value = entry.value;
            return;
        }
        // `try` meneruskan error.OutOfMemory kepada pemanggil.
        try self.entries.insert(allocator, at, entry);
    }

    /// Binary search menyempitkan ruang pencarian menjadi separuh setiap putaran.
    /// Hasilnya adalah posisi key, atau posisi tempat key seharusnya disisipkan.
    /// Kompleksitas waktu O(log N), tanpa alokasi memori.
    pub fn seek(self: *const SortedIndex, key: i32) usize {
        // Interval pencarian berbentuk half-open: [low, high).
        var low: usize = 0;
        var high = self.entries.items.len;
        while (low < high) {
            // Bentuk ini aman dari overflow dibanding `(low + high) / 2`.
            const mid = low + (high - low) / 2;
            // Buang separuh kiri atau kanan berdasarkan perbandingan key.
            if (self.entries.items[mid].key < key) low = mid + 1 else high = mid;
        }
        return low;
    }

    /// Range query terdiri dari seek O(log N), lalu scan O(K), dengan K jumlah
    /// record yang dilewati. Ini alasan ordered index cocok untuk range query.
    pub fn range(self: *const SortedIndex, allocator: std.mem.Allocator, from: i32, to: i32) ![]Entry {
        // Result memiliki buffer sendiri; pemanggil wajib membebaskannya.
        var result: std.ArrayList(Entry) = .empty;
        // Jika append gagal di tengah jalan, buffer sementara tetap dibersihkan.
        errdefer result.deinit(allocator);
        // Tidak perlu scan dari index nol: lompat langsung memakai seek.
        var cursor = self.seek(from);
        while (cursor < self.entries.items.len and self.entries.items[cursor].key <= to) : (cursor += 1) {
            try result.append(allocator, self.entries.items[cursor]);
        }
        // Ownership buffer dipindahkan dari ArrayList menjadi slice milik caller.
        return result.toOwnedSlice(allocator);
    }
};

test "sorted index seek lalu range scan" {
    // testing.allocator mendeteksi memory leak saat tes selesai.
    const a = std.testing.allocator;
    var index: SortedIndex = .{};
    defer index.deinit(a);
    // Input acak membuktikan insert mempertahankan urutan internal.
    for ([_]i32{ 30, 10, 40, 20 }) |key| try index.insert(a, .{ .key = key, .value = key * 10 });

    const rows = try index.range(a, 15, 35);
    // `range` memindahkan ownership hasil kepada tes.
    defer a.free(rows);
    try std.testing.expectEqualSlices(i32, &.{ 20, 30 }, &.{ rows[0].key, rows[1].key });
}
