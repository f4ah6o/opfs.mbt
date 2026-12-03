# f4ah6o/opfs

MoonBit bindings for the browser’s Origin Private File System (OPFS). Build with the JS target using MoonBit `0.1.20261126` or a compatible toolchain. OPFS requires a secure context such as HTTPS or localhost. Each origin has its own storage. [WHATWG File System Standard](https://fs.spec.whatwg.org/)

## Asynchronous I/O

Import `"f4ah6o/opfs"` in `moon.pkg`. The examples also import `"moonbitlang/core/async"` to run cleanup during cancellation. Use `has_opfs_api()` to detect API exposure and `get_directory()` to open the root. Open a nested directory one name at a time. The browser validates each name.

```mbt check
///|
extern "js" fn async_example_directory_name() -> String =
  #| () => "opfs-example-" + crypto.randomUUID()

///|
async test "OPFS async example" {
  if !@opfs.has_opfs_api() {
    return
  }
  let root = @opfs.get_directory()
  let name = async_example_directory_name()
  defer (@async.protect_from_cancel(() => {
    root.remove_entry(name, recursive=true)
  }) catch {
    _ => ()
  })
  let directory = root.get_directory_handle(name, create=true)
  let handle = directory.get_file_handle("example.bin", create=true)
  let stream = handle.create_writable()
  errdefer (@async.protect_from_cancel(() => stream.abort()) catch { _ => () })
  stream.write(Data(Buffer(@opfs.BufferSource::from_bytes(b"\x00\xffMoonBit"))))
  stream.close()

  let file = handle.get_file()
  let header = file.slice(end=2L).array_buffer().as_uint8_array()
  assert_eq(header, [b'\x00', b'\xff'])
  let update = handle.create_writable(keep_existing_data=true)
  errdefer (@async.protect_from_cancel(() => update.abort()) catch { _ => () })
  update.write(Write(Text("OPFS"), position=Some(2L)))
  update.close()
}
```

`get_file()` returns a native `File` with `name()`, `size()`, `last_modified()` in milliseconds, and `mime_type()`. Read the snapshot with `text()`, `array_buffer()`, or `stream()`. Use `slice(start=…, end=…)` to read a portion. Its end is exclusive and it clamps to the file size. The returned `ReadableStream` can be passed directly to JS FFI, for example to `new Response(stream)`.

Call `create_writable(keep_existing_data=true)` when you want to preserve bytes outside a write. Call `close()` to commit or `abort()` to discard staged changes. If an operation raises before closing, your code can abort during cleanup. The browser owns the write queue and stream lock. If you take a lock with `get_writer()`, operate through that writer or call `release_lock()` to use the stream directly again. [Writable stream algorithms](https://fs.spec.whatwg.org/#api-filesystemwritablefilestream)

## Dedicated Worker I/O

Compile a separate JS entry point for the worker. Call `has_sync_access_api()` there, then acquire an exclusive handle with `create_sync_access_handle()`. A `BufferSource` is a native `ArrayBuffer` or a view such as a `Uint8Array` or `DataView`. The methods return the bytes actually transferred. `BufferSource::from_uint8_array` shares the view, and `BufferSource::from_bytes` copies immutable bytes into a native view.

```mbt check
///|
extern "js" fn worker_example_directory_name() -> String =
  #| () => "opfs-worker-example-" + crypto.randomUUID()

///|
async test "OPFS worker example" {
  if !@opfs.has_sync_access_api() {
    return
  }
  let root = @opfs.get_directory()
  let name = worker_example_directory_name()
  defer (@async.protect_from_cancel(() => {
    root.remove_entry(name, recursive=true)
  }) catch {
    _ => ()
  })
  let directory = root.get_directory_handle(name, create=true)
  let file = directory.get_file_handle("worker-example.bin", create=true)
  let handle = file.create_sync_access_handle()
  errdefer (handle.close() catch { _ => () })
  let buffer = FixedArray::make(4096, b'\x31')
  let written = handle.write(
    @opfs.BufferSource::from_uint8_array(buffer),
    at=0L,
  )
  handle.flush()
  let output = FixedArray::make(4096, b'\x00')
  let received = handle.read(
    @opfs.BufferSource::from_uint8_array(output),
    at=0L,
  )
  handle.close()
  assert_eq(written, 4096L)
  assert_eq(received, 4096L)
  assert_eq(output, buffer)
}
```

Omit `at` to use the browser’s current cursor. **Use `at=0L` to retain the old default of starting at the beginning**. Use `create_sync_access_handle_with_mode(ReadOnly)` or `create_sync_access_handle_with_mode(ReadWriteUnsafe)` to opt in to browser-specific modes. Sync writes take effect as they run. Call `flush()` to request that outstanding changes reach the browser’s backing storage. [Sync access handle algorithms](https://fs.spec.whatwg.org/#api-filesystemsyncaccesshandle)

## Listing, identity, and removal

`entries()`, `keys()`, and `values()` return native asynchronous iterators. Each `next()` pulls one result and returns `None` at the end. For example, `while entries.next() is Some((name, handle)) { … }` consumes the entries of a directory.

Use `as_handle()` for the common `kind()`, `name()`, `is_same_entry()`, and `remove()` methods, or to pass a handle to `resolve()`. Use `as_file()` and `as_directory()` to recover a typed handle. These conversions preserve JavaScript object identity. You can use `@opfs.FileSystemHandle` directly in JS FFI, for example as both the parameter and result of `extern "js" fn clone_handle(handle : @opfs.FileSystemHandle) -> @opfs.FileSystemHandle = "handle => structuredClone(handle)"`. The same representation works with worker messaging and IndexedDB where the browser supports handle serialization.

Use `remove_entry(name, recursive=true)` to delete a child and its subtree. `clear()` enumerates child names and recursively removes them while retaining the directory, including when called on the OPFS root. It ignores a child that disappears after enumeration. If another error occurs, removals already performed take effect. The optional `FileSystemHandle::remove()` extension returns `NotSupported` when absent. [Directory handles](https://fs.spec.whatwg.org/#api-filesystemdirectoryhandle)

## Migrating from the previous API

| Previous call | Replacement |
| --- | --- |
| `get_root()` | `get_directory()` |
| `root.mkdir_all("a/b")` | Chain `root.get_directory_handle("a", create=true).get_directory_handle("b", create=true)` |
| `root.open_file("a/b.txt")` | `root.get_directory_handle("a").get_file_handle("b.txt")` |
| `directory.list_entries()` / `read_dir(path)` | Open the directory, then pull from `entries()` with `next()` |
| `file.read()` / `file.read_range(start, count)` | `get_file().array_buffer()` / `get_file().slice(start=start, end=start + count).array_buffer()` |
| `file.write(data)` / `file.with_writable(callback)` | Open a writable stream, write the data, and close it explicitly |
| `file.open_sync_access()` / `with_sync_access(callback)` | Open with `create_sync_access_handle()` and close it explicitly |
| `sync.write_from(buffer)` / `sync.read(buffer)` | Wrap the existing view using `BufferSource::from_uint8_array(buffer)` and call `write` / `read` with `at=0L` |

`OpfsError` carries a classification and the browser’s original error name and message when available. Natively rejected operations on closed handles or locked streams carry the browser’s error. Numeric offsets use `Int64` and are checked before conversion to JavaScript numbers. `estimate_storage()` returns optional usage and quota, `persisted()` checks the persistence grant, and `request_persistence()` requests it. [Storage Standard](https://storage.spec.whatwg.org/)

## Demo and verification

The demo and browser checks use Node.js 24+, Python 3, and Playwright browser binaries.
GitHub Actions runs the MoonBit tests and the Chromium, Firefox, and WebKit suites on pushes to `main` and on pull requests.

```sh
npm ci
npx playwright install chromium firefox webkit
moon test --target js --deny-warn
npm run test:browser
npm run build:demo
python3 -m http.server 4173 --bind 127.0.0.1 --directory dist
```

Open `http://127.0.0.1:4173/`. The static `dist/` directory also works under a URL subpath. The explorer keeps files under `moonbit-opfs-demo/`, uploads in 1 MiB chunks, and previews up to 64 KiB. The reload check compares a saved SHA-256 digest for the chosen range.

`npm run bench` runs the default 8 MiB / 64 KiB benchmark in Playwright and verifies smaller 4 KiB and 16 KiB page workloads. See [design and limitations](spec/DESIGN.md) and [browser results](spec/VERIFICATION.md).
