# OPFS design

## Browser boundary

The JS target is required. The library imports MoonBit core only. The opaque handle types retain native handles in their owning realm. `Entry` carries the typed file or directory handle. Use `resolve` to get descendant segments, an empty array for self, or `None` for an entry outside the directory. Directory enumeration has browser-defined order and is not a snapshot when other contexts modify the directory. [File System Standard](https://fs.spec.whatwg.org/)

The JS FFI calls native methods, captures resolved values and caught errors, and creates typed-array views. MoonBit checks path syntax before forwarding names, classifies errors by DOMException name and operation, and owns writable and sync handle state. The fallback error classification is `Unknown`. Read-only errors are raised by the mode check. `NoModificationAllowedError` becomes `LockConflict` only for handle acquisition that can fail to acquire a lock. [Create writable and sync handle algorithms](https://fs.spec.whatwg.org/#api-filesystemfilehandle)

WebKit returns its default `InvalidStateError` when its storage backend cannot acquire a file lock. The library maps this error to `LockConflict` only during writable or sync acquisition and preserves the original exception name and message. [WebKit lock acquisition](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/NetworkProcess/storage/FileSystemStorageHandle.cpp) · [WebKit exception conversion](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/NetworkProcess/storage/FileSystemStorageError.h)

Sizes, offsets, and extent ends are bounded by `2^53−1`. Extent checks use subtraction before addition. Modification times use signed Unix milliseconds. Returned numbers must be finite, integral, and in range. Returned transfer counts must fit the supplied buffer. Whole-file reads cap the result at the signed `Int` length limit. Read ranges get one File snapshot and slice it before allocating a byte array. The browser can still exhaust memory below the representation limit. The sync transfer boundary uses `Uint8Array.subarray` and passes the view to the browser, which can perform its own copies. [MoonBit FFI](https://docs.moonbitlang.com/en/latest/language/ffi.html)

## Resource lifetime

Every started native Promise is awaited through settlement. If a task is canceled during acquisition, the wrapper aborts the late writable stream or closes the late sync handle before delivering cancellation. A writable stream has one pending operation at a time. `with_writable` aborts after callback failure or cancellation before commit begins. Once close starts, the operation can commit even when cancellation is reported after settlement. A failed close reports the native error unless cancellation is already pending. Use the scoped callback for a single lifetime and join any tasks using the stream before the callback returns.

`with_sync_access` closes on scope exit. Explicit close is idempotent and subsequent I/O reports `Closed`. Synchronous modifications can complete before a task observes cancellation. The default sync open passes no options. The other two modes require a native mode property and exact agreement with the acquired mode. Unsafe mode leaves coordination to the application. A shared file exposed to several workers requires an explicit locking strategy. [Chromium sync handle IDL](https://github.com/chromium/chromium/blob/main/third_party/blink/renderer/modules/file_system_access/file_system_sync_access_handle.idl)

## Paths

The receiver is the root for both absolute-looking and relative paths. Valid UTF-16 is checked before lexical normalization. Empty paths, backslash, NUL, and attempts to move above the receiver are rejected. The last raw segment determines whether a normalized path demands a directory. A canceled or failed multi-step operation may leave earlier side effects, including directories created by `mkdir_all`. Typed deletion checks and removal are separate native operations, so a concurrent replacement can invalidate the check.

## Origin storage

Usage and quota are browser estimates for the whole origin. A write can run out of storage despite a recent estimate. Best-effort data can be evicted, and origin data can be cleared even with a persistence grant. Asking for persistence can return false, and browsers can expose different storage methods or reject them depending on context. A sync `flush` requests the browser’s persistence step for one handle. It does not provide cross-file transactions or a crash-recovery protocol. [Storage Standard](https://storage.spec.whatwg.org/) · [Sync flush algorithm](https://fs.spec.whatwg.org/#dom-filesystemsyncaccesshandle-flush)

## Page storage and DuckDB follow-up

The Dedicated Worker sample verifies a seeded permutation of fixed pages by filling them with deterministic bytes, flushing, closing, reopening, and comparing every byte. The benchmark uses 4, 16, or 64 KiB pages, with 8 MiB and 64 KiB as defaults. It measures sequential and seeded random access for reused and freshly allocated sync buffers and for asynchronous I/O. Initialization and verification reads are outside timed read/write loops. Page generation is included in write time. Open time is excluded, and median flush and close times are reported separately.

DuckDB integration still needs a Worker-owned storage adapter, lock coordination across connections, and verification of WASM buffer offsets, lengths, and lifetimes. The page-storage workload establishes byte-level behavior for this package in the measured browsers.
