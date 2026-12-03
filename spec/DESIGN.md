# OPFS design

## Browser boundary

The JS target is required. The library imports MoonBit core only. File system handles, `File`, `Blob`, buffers, streams, and directory iterators use the corresponding native objects in JS FFI. Converting between a typed handle and `FileSystemHandle` preserves the object. Use `resolve` to get descendant segments, an empty array for self, or `None` for an entry outside the directory. Each iterator `next()` pulls one result, in browser-defined order. Concurrent directory changes can affect enumeration. [File System Standard](https://fs.spec.whatwg.org/)

Names pass directly to the browser for Web IDL conversion and validation. `remove_entry` removes a named child, while `clear` enumerates names before removing them recursively. A child that disappears before removal is ignored. Other errors end the operation, and completed removals take effect. A child created after enumeration can remain. `FileSystemHandle::remove` checks for the optional native extension. [Directory iteration and removal](https://fs.spec.whatwg.org/#api-filesystemdirectoryhandle)

The FFI captures native exceptions and Promise rejections. MoonBit classifies them and preserves the original error name and message. `NoModificationAllowedError` during acquisition maps to `LockConflict`. WebKit also returns its default `InvalidStateError` on lock conflict, which is mapped in the acquisition context. [File handle algorithms](https://fs.spec.whatwg.org/#api-filesystemfilehandle) · [WebKit lock acquisition](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/NetworkProcess/storage/FileSystemStorageHandle.cpp) · [WebKit exception conversion](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/NetworkProcess/storage/FileSystemStorageError.h)

Size and offset inputs are checked against the safe JavaScript integer range. Explicit sync offsets are checked with the buffer length before conversion. File timestamps and Blob slice indices may be negative. Sync transfers use the original native buffer or view, including its byte offset. `BufferSource::from_uint8_array` shares a mutable view and `from_bytes` copies an immutable MoonBit value into a native view. For ranged async reads, slice a File snapshot before calling `array_buffer`. Browser memory and storage limits still apply. [File API](https://w3c.github.io/FileAPI/) · [MoonBit FFI](https://docs.moonbitlang.com/en/latest/language/ffi.html)

## Resource lifetime

A started native Promise is awaited through settlement. If a task is cancelled during acquisition, the library aborts the late writable stream or closes the late sync handle before delivering cancellation. The browser manages writable-stream queues, locking, cursor, and terminal state. Closing a stream commits the staged changes, and aborting discards them. If close starts before cancellation, it can still commit before cancellation is reported. [Writable stream algorithms](https://fs.spec.whatwg.org/#api-filesystemwritablefilestream)

Open sync handles in a Dedicated Worker. The default open passes no options. The two extension modes require exact agreement with the acquired native mode. In `ReadOnly` mode the library rejects write, truncate, and flush with `PermissionDenied`. In `ReadWriteUnsafe` mode the application coordinates simultaneous access. Sync reads and writes use the native cursor when `at` is omitted, including after short reads and `truncate`. Synchronous modifications can complete before a task observes cancellation. [Sync access handle algorithms](https://fs.spec.whatwg.org/#api-filesystemsyncaccesshandle) · [Chromium sync handle IDL](https://github.com/chromium/chromium/blob/main/third_party/blink/renderer/modules/file_system_access/file_system_sync_access_handle.idl)

## Origin storage

Usage and quota are browser estimates for the whole origin. A write can run out of storage despite a recent estimate. Best-effort data can be evicted, and origin data can be cleared even with a persistence grant. Asking for persistence can return false, and browsers can expose different storage methods or reject them depending on context. A sync `flush` requests the browser’s persistence step for one handle. Applications that need cross-file transactions or crash recovery need their own protocol. [Storage Standard](https://storage.spec.whatwg.org/) · [Sync flush algorithm](https://fs.spec.whatwg.org/#dom-filesystemsyncaccesshandle-flush)

## Demo paths and page storage

The internal demo accepts paths relative to its dedicated directory. It validates UTF-16, normalizes path segments, and resolves names one directory at a time. It rejects deletion of the normalized root. The demo owns its stream and sync-handle cleanup.

The Dedicated Worker sample verifies a seeded permutation of fixed pages by filling them with deterministic bytes, flushing, closing, reopening, and comparing every byte. The benchmark uses 4, 16, or 64 KiB pages, with 8 MiB and 64 KiB as defaults. It measures sequential and seeded random access for reused and freshly allocated sync buffers and for asynchronous I/O. Initialization and verification reads are outside timed read/write loops. Page generation is included in write time. Open time is excluded, and median flush and close times are reported separately.

DuckDB integration still needs a Worker-owned storage adapter, lock coordination across connections, and verification of WASM buffer offsets, lengths, and lifetimes. The page-storage workload establishes byte-level behavior for this package in the measured browsers.
