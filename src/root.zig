//! Implementasi index kecil untuk mempelajari pola traversal database.
//!
//! Root module adalah pintu publik library. Re-export ini memungkinkan
//! executable mengakses modul melalui `@import("traversal_index")`.

pub const sorted_index = @import("sorted_index.zig");
pub const lsm_index = @import("lsm_index.zig");
pub const skip_list = @import("skip_list.zig");
pub const trie = @import("trie.zig");
pub const redis_zset = @import("redis_zset.zig");

test {
    // Referensi modul memaksa Zig menemukan dan menjalankan test di tiap file.
    _ = sorted_index;
    _ = lsm_index;
    _ = skip_list;
    _ = trie;
    _ = redis_zset;
}
