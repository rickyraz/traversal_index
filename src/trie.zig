//! Trie byte-oriented: traversal satu edge untuk setiap byte key.
//!
//! Trie mengorbankan memori demi lookup berdasarkan panjang key O(L), bukan
//! jumlah record. Sangat cocok untuk prefix search seperti autocomplete.
//!
//! CONTOH DATABASE / SISTEM:
//! Trie dan variasinya dipakai pada autocomplete/search suggestion, routing IP,
//! DNS, dan index prefix. ART (Adaptive Radix Tree), versi radix tree yang lebih
//! hemat ruang, digunakan oleh database in-memory seperti HyPer dan Umbra.
//!
//! KELEBIHAN:
//! - Exact lookup dan prefix lookup bergantung pada panjang key, O(L).
//! - Key dengan prefix sama berbagi jalur.
//! - Sangat alami untuk autocomplete dan longest-prefix matching.
//!
//! KEKURANGAN:
//! - Node dan pointer dapat memakai memori besar, terutama jika cabang jarang.
//! - Implementasi byte-oriented memperlakukan UTF-8 sebagai beberapa langkah.
//! - Tidak selalu efisien untuk range numeric atau penyimpanan berbasis page.
const std = @import("std");

const Node = struct {
    /// null berarti prefix ini belum merupakan key lengkap.
    value: ?i32 = null,
    /// Map menghubungkan satu byte ke node anak berikutnya.
    children: std.AutoHashMapUnmanaged(u8, *Node) = .empty,
};

pub const Trie = struct {
    root: Node = .{},

    pub fn deinit(self: *Trie, allocator: std.mem.Allocator) void {
        deinitNode(&self.root, allocator, false);
    }

    /// Insert berjalan satu byte per langkah dan membuat edge yang belum ada.
    pub fn insert(self: *Trie, allocator: std.mem.Allocator, key: []const u8, value: i32) !void {
        var node = &self.root;
        for (key) |byte| {
            // getOrPut menghindari dua lookup terpisah: cek lalu insert.
            const result = try node.children.getOrPut(allocator, byte);
            if (!result.found_existing) {
                // Node anak hidup di heap agar alamat pointer stabil.
                const child = try allocator.create(Node);
                child.* = .{};
                result.value_ptr.* = child;
            }
            node = result.value_ptr.*;
        }
        // Value diletakkan hanya di node akhir; prefix tetap dapat berbagi jalur.
        node.value = value;
    }

    /// Exact lookup gagal segera saat satu edge tidak ditemukan.
    pub fn get(self: *const Trie, key: []const u8) ?i32 {
        var node = &self.root;
        for (key) |byte| node = node.children.get(byte) orelse return null;
        return node.value;
    }

    /// Cari node prefix dahulu, lalu traversal seluruh subtree di bawahnya.
    pub fn countPrefix(self: *const Trie, prefix: []const u8) usize {
        var node = &self.root;
        for (prefix) |byte| node = node.children.get(byte) orelse return 0;
        return countValues(node);
    }

    /// Depth-first traversal rekursif untuk menghitung key lengkap.
    fn countValues(node: *const Node) usize {
        var total: usize = if (node.value != null) 1 else 0;
        var it = node.children.valueIterator();
        while (it.next()) |child| total += countValues(child.*);
        return total;
    }

    /// Cleanup juga depth-first: anak dibebaskan sebelum induk.
    fn deinitNode(node: *Node, allocator: std.mem.Allocator, destroy: bool) void {
        var it = node.children.valueIterator();
        while (it.next()) |child| deinitNode(child.*, allocator, true);
        node.children.deinit(allocator);
        if (destroy) allocator.destroy(node);
    }
};

test "trie traversal prefix" {
    const a = std.testing.allocator;
    var index: Trie = .{};
    defer index.deinit(a);
    try index.insert(a, "data", 1);
    try index.insert(a, "database", 2);
    try index.insert(a, "date", 3);
    try std.testing.expectEqual(@as(usize, 2), index.countPrefix("data"));
}
