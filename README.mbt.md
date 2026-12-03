# f4ah6o/opfs

MoonBit bindings for the browser’s Origin Private File System (OPFS). Build with the JS target using MoonBit `0.1.20261126` or a compatible toolchain. OPFS requires a secure context, such as HTTPS or localhost. Each origin has its own storage. [File System Standard](https://fs.spec.whatwg.org/)

## Asynchronous I/O

Import `"f4ah6o/opfs"` in `moon.pkg`. The default package alias is `@opfs`. Use `has_opfs_api()` to detect API exposure and `get_root()` to check whether the browser permits access.

```mbt check
///|
async test "OPFS async example" {
  if !@opfs.has_opfs_api() {
    return
  }
  let root = @opfs.get_root()
  let directory = root.mkdir_all("examples/opfs")
  directory.write_file("example.bin", b"\x00\xffMoonBit")
  let file = directory.open_file("/example.bin")
  let header = file.read_range(0L, 2L)
  assert_eq(header, b"\x00\xff")
  file.write_at(2L, b"OPFS", keep_existing_data=true)
  directory.remove_file("example.bin")
}
```

Use `with_writable` to stage several writes and commit them together. The callback owns the I/O and the wrapper owns stream termination. `write` replaces the whole file, while `write_at` requires an explicit choice about preserving existing bytes. Use `read_range` for large files. It reads only the selected portion of a file snapshot and can return fewer bytes at EOF. The browser may copy data internally, including when it stages a writable file. [Writable stream algorithms](https://fs.spec.whatwg.org/#api-filesystemwritablefilestream)

## Dedicated Worker I/O

Compile the worker as a separate JS entry point. Call `has_sync_access_api()` in the worker and check that `open_sync_access()` or `with_sync_access()` succeeds. Sync operations return the bytes transferred and can use a reusable `FixedArray[Byte]`. Call `flush()` explicitly when you need the browser to persist outstanding handle changes.

```mbt check
///|
async test "OPFS worker example" {
  if !@opfs.has_sync_access_api() {
    return
  }
  let root = @opfs.get_root()
  let file = root.open_file("worker-example.bin", create=true)
  let (written, received, output) = file.with_sync_access(handle => {
    let buffer = FixedArray::make(4096, b'\x31')
    let written = handle.write_from(buffer, at=0L)
    handle.flush()
    let output = FixedArray::make(4096, b'\x00')
    let received = handle.read(output, at=0L)
    (written, received, output)
  })
  assert_eq(written, 4096)
  assert_eq(received, 4096)
  assert_eq(output, FixedArray::make(4096, b'\x31'))
  root.remove_file("worker-example.bin")
}
```

Use the default exclusive `ReadWrite` mode for portable code. `ReadOnly` and `ReadWriteUnsafe` require verified browser extensions. Sync writes take effect as they run, so cancellation can leave completed changes. `flush()` concerns the browser’s backing storage for that handle. Applications that need transactions or recovery after process or power loss must implement their own protocol. [Sync access handle algorithms](https://fs.spec.whatwg.org/#api-filesystemsyncaccesshandle)

## Paths, errors, and storage

Both `a/b` and `/a/b` are relative to the receiving directory. `/` and `.` designate that directory. A trailing slash, `.`, or `..` designates a directory. Deletion of the normalized root is rejected. Typed deletion checks the target and then removes its name in a separate browser call. Coordinate concurrent renames, removals, and replacements at the application layer when identity matters.

`OpfsError` exposes a classification and the original JavaScript error name and message when present. Sizes and offsets use `Int64` and are checked against JavaScript’s exact integer range. Byte buffers use signed `Int` lengths, and the engine can impose a lower memory ceiling.

`estimate_storage()` returns optional usage and quota values for the origin. `persisted()` checks the persistence grant and `request_persistence()` can return `false` when the browser declines. Usage estimates can change and writes can exceed quota. Clearing site data removes OPFS files, and browsers can evict best-effort storage. [Storage Standard](https://storage.spec.whatwg.org/)

## Demo and verification

The demo and browser checks use Node.js 24+, Python 3, and Playwright browser binaries.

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
