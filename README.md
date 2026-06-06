# Traversal Index dengan Zig 0.16.0

Proyek kecil ini membandingkan pola traversal beberapa struktur index. Semua
implementasi bersifat in-memory dan edukatif, bukan storage engine production.

| File | Struktur | Pola traversal yang dipelajari |
|---|---|---|
| `src/sorted_index.zig` | leaf B+Tree sederhana | binary seek, lalu range scan linear |
| `src/lsm_index.zig` | LSM sederhana | memtable, lalu SSTable terbaru ke terlama |
| `src/skip_list.zig` | skip list | bergerak horizontal, lalu turun level |
| `src/trie.zig` | trie | mengikuti satu edge per byte key |
| `src/redis_zset.zig` | Redis ZSET sederhana | hash lookup + traversal berdasarkan score |

## Perbandingan Workload

| Struktur | Contoh penggunaan | Cocok untuk | Trade-off utama |
|---|---|---|---|
| B+Tree | PostgreSQL, InnoDB, SQLite | OLTP, point lookup, range scan | random write dan page split |
| LSM | RocksDB, Cassandra, ScyllaDB | write-heavy, log, time-series | compaction dan read amplification |
| Skip list | Redis sorted set, LSM memtable | ordered in-memory data | pointer overhead dan probabilistic balance |
| Trie / ART | autocomplete, routing, HyPer, Umbra | prefix lookup, string key | penggunaan memori tinggi |
| Redis ZSET | Redis leaderboard dan rate limiter | lookup member sekaligus ranking | data dan update dikelola pada dua struktur |

## Catatan B-Tree dan Counting

B-Tree sangat bagus untuk:

- Pencarian nilai tertentu dengan kompleksitas `O(log N)`.
- Range scan, karena record dapat dibaca secara berurutan dari leaf.

Namun, B-Tree standar tidak menyimpan jumlah record pada setiap subtree di
internal node. B-Tree dapat mencari `id = 50000`, tetapi tidak langsung tahu
record mana yang menempati posisi atau rank ke-50000.

Akibatnya, query dengan `OFFSET 50000` umumnya tetap harus melewati dan membuang
50.000 entry. Pencarian berdasarkan posisi membutuhkan metadata tambahan berupa
subtree count, seperti pada order-statistic tree. Metadata tersebut menambah
biaya karena harus diperbarui ketika terjadi insert, delete, dan node split.

Jalankan demo dan tes:

```sh
zig build run
zig build test
```

Latihan lanjutan yang berguna: tambahkan penghitung node yang dikunjungi,
simulasikan `OFFSET`, implementasikan compaction LSM, dan pecah sorted index
menjadi leaf pages yang saling terhubung.
