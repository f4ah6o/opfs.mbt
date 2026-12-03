///|
priv suberror Assertion {
  Assertion(String)
}

///|
impl Show for Assertion with fn output(self, logger) {
  let Assertion(message) = self
  logger.write_string(message)
}

///|
fn require(condition : Bool, message : String) -> Unit raise {
  if !condition {
    raise Assertion(message)
  }
}

///|
async fn expect_kind(
  expected : @opfs.ErrorKind,
  action : async () -> Unit raise @opfs.OpfsError,
) -> Unit {
  let actual = try {
    action()
    None
  } catch {
    @opfs.OpfsError(kind~, ..) => Some(kind)
  }
  require(
    actual == Some(expected),
    "Expected \{Repr(expected)}, got \{Repr(actual)}",
  )
}

///|
fn expect_sync_kind(
  expected : @opfs.ErrorKind,
  action : () -> Unit raise @opfs.OpfsError,
) -> Unit raise {
  let actual = try {
    action()
    None
  } catch {
    @opfs.OpfsError(kind~, ..) => Some(kind)
  }
  require(
    actual == Some(expected),
    "Expected \{Repr(expected)}, got \{Repr(actual)}",
  )
}

///|
async fn with_test_root(
  action : async (@opfs.FileSystemDirectoryHandle) -> String,
) -> String {
  let root = @opfs.get_directory()
  let name = "opfs-integration-" + unique_id()
  let directory = root.get_directory_handle(name, create=true)
  defer (@async.protect_from_cancel(() => {
    root.remove_entry(name, recursive=true)
  }) catch {
    // Keep the original assertion/error as the primary diagnostic.
    _ => ()
  })
  action(directory)
}

///|
extern "js" fn unique_id() -> String =
  #| () => crypto.randomUUID()

///|
async fn directory_cases(dir : @opfs.FileSystemDirectoryHandle) -> String {
  require(@opfs.has_opfs_api(), "OPFS API exposure")
  require(!@opfs.has_sync_access_api(), "Window should not expose sync access")
  let estimate = @opfs.estimate_storage()
  require(estimate.quota.unwrap_or(1L) > 0L, "Positive quota when reported")
  let _ = @opfs.persisted()
  let outer = dir.get_directory_handle("outer", create=true)
  let nested = outer.get_directory_handle("😀", create=true)
  let file = nested.get_file_handle("payload", create=true)
  let parent = nested.as_handle()
  let handle = file.as_handle()
  require(
    parent.name() == "😀" && handle.name() == "payload",
    "Unicode names",
  )
  require(parent.kind() is Directory && handle.kind() is File, "Handle kinds")
  require(
    handle.as_directory() is None && parent.as_file() is None,
    "Checked casts",
  )
  require(dir.resolve(dir.as_handle()) == Some([]), "Resolve self")
  require(
    dir.resolve(handle) == Some(["outer", "😀", "payload"]),
    "Resolve descendant",
  )
  require(nested.resolve(dir.as_handle()) is None, "Resolve outside subtree")
  require(
    handle.is_same_entry(nested.get_file_handle("payload").as_handle()),
    "File identity",
  )
  require(!parent.is_same_entry(handle), "Different entries")
  let _ = nested.get_file_handle("second", create=true)
  let entries = nested.entries()
  let seen : Array[String] = []
  while entries.next() is Some((name, entry)) {
    require(entry.kind() is File && name == entry.name(), "Native entry pair")
    seen.push(name)
  }
  require(
    seen.length() == 2 && seen.contains("payload") && seen.contains("second"),
    "Listed entries: \{seen.join(",")} (\{seen.length()})",
  )
  require(entries.next() is None, "Exhausted entries remain exhausted")
  let keys = nested.keys()
  let values = nested.values()
  for _ in 0..<2 {
    require(keys.next() is Some(_), "Key iterator")
    require(
      values.next() is Some(entry) && entry.kind() is File,
      "Value iterator",
    )
  }
  require(keys.next() is None && values.next() is None, "Iterator exhaustion")
  expect_kind(InvalidArgument, () => {
    let _ = dir.get_file_handle("outer/payload", create=true)
  })
  expect_kind(TypeMismatch, () => {
    let _ = dir.get_file_handle("outer")
  })
  expect_kind(InvalidState, () => dir.remove_entry("outer"))
  expect_kind(NotSupported, () => {
    let _ = file.create_sync_access_handle()
  })
  dir.remove_entry("outer", recursive=true)
  require(dir.keys().next() is None, "Recursive removal")
  "ok"
}

///|
extern "js" fn native_file(file : @opfs.File, blob : @opfs.Blob) -> Bool =
  #| (file, blob) => file instanceof File && file === blob

///|
extern "js" fn stream_text(
  stream : @opfs.ReadableStream,
) -> @js_async.Promise[String] =
  #| stream => new Response(stream).text()

///|
async fn writable_cases(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("payload.txt", create=true)
  let original = file.get_file()
  require(
    native_file(original, original.as_blob()),
    "Native File and Blob identity",
  )
  require(
    original.name() == "payload.txt" && original.size() == 0L,
    "File metadata",
  )
  let _ = original.last_modified()
  require(
    original.mime_type() == original.as_blob().mime_type(),
    "Blob content type",
  )
  let stream = file.create_writable() catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    err => raise err
  }
  stream.write(Data(Text("abcd")))
  stream.seek(1L)
  stream.write(Data(Buffer(@opfs.BufferSource::from_bytes(b"X"))))
  stream.truncate(3L)
  require(file.get_file().size() == 0L, "Staged data is invisible before close")
  stream.close()
  let snapshot = file.get_file()
  require(
    snapshot.text() == "aXc" && snapshot.size() == 3L,
    "Commit and File metadata",
  )
  let blob = snapshot.slice(start=-2L, content_type="TEXT/PLAIN")
  require(
    blob.text() == "Xc" && blob.mime_type() == "text/plain",
    "Blob slice and text",
  )
  require(
    stream_text(snapshot.stream()).wait() == "aXc",
    "Native readable stream",
  )
  require(read_range(file, 1L, 99L) == b"Xc", "Short range at EOF")
  require(read_range(file, 2147483648L, 1L) == b"", "EOF past 2^31")

  let abandoned = file.create_writable(keep_existing_data=true)
  abandoned.write(Write(Text("!"), position=Some(0L)))
  abandoned.abort()
  require(file.get_file().text() == "aXc", "Abort retained committed data")

  let next = file.create_writable(keep_existing_data=true)
  require(!next.locked(), "Stream starts unlocked")
  let writer = next.get_writer()
  require(next.locked(), "Writer holds stream lock")
  expect_kind(InvalidArgument, () => next.close())
  expect_kind(InvalidArgument, () => next.abort())
  writer.write(Seek(1L))
  writer.write(Write(Text("Y"), position=None))
  writer.write(Truncate(2L))
  writer.release_lock()
  require(!next.locked(), "Released writer unlocks stream")
  next.write(Data(Blob(blob)))
  next.close()
  require(file.get_file().text() == "aYXc", "Native writer and Blob append")
  "ok"
}

///|
fn buffer(bytes : Bytes) -> @opfs.BufferSource {
  @opfs.BufferSource::from_bytes(bytes)
}

///|
fn view(bytes : FixedArray[Byte]) -> @opfs.BufferSource {
  @opfs.BufferSource::from_uint8_array(bytes)
}

///|
async fn read_range(
  file : @opfs.FileSystemFileHandle,
  start : Int64,
  length : Int64,
) -> Bytes raise @opfs.OpfsError {
  file
  .get_file()
  .slice(start~, end=start + length)
  .array_buffer()
  .as_uint8_array()
  .unsafe_reinterpret_as_bytes()
}

///|
async fn write_bytes(
  file : @opfs.FileSystemFileHandle,
  data : Bytes,
) -> Unit raise @opfs.OpfsError {
  let stream = file.create_writable()
  errdefer (@async.protect_from_cancel(() => stream.abort()) catch { _ => () })
  stream.write(Data(Buffer(buffer(data))))
  stream.close()
}

///|
async fn read_bytes(
  file : @opfs.FileSystemFileHandle,
) -> Bytes raise @opfs.OpfsError {
  file.get_file().array_buffer().as_uint8_array().unsafe_reinterpret_as_bytes()
}

///|
async fn model_cases(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("model", create=true)
  write_bytes(file, b"") catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    err => raise err
  }
  let model : Array[Byte] = []
  // Xorshift32 seed 0x0F5A2026. Report the operation index on any mismatch.
  for index = 0, seed = 0x0F5A2026U; index < 120; {
    let state = next_random(seed)
    let at = (state % 129U).reinterpret_as_int()
    let count = ((state >> 16) % 17U + 1U).reinterpret_as_int()
    match (state >> 26) % 3U {
      0 => {
        let bytes = Bytes::makei(count, i => {
          (state.reinterpret_as_int() + i * 57).to_byte()
        })
        let stream = file.create_writable(keep_existing_data=true)
        stream.write(Write(Buffer(buffer(bytes)), position=Some(at.to_int64())))
        stream.close()
        while model.length() < at + count {
          model.push(0)
        }
        for i in 0..<count {
          model[at + i] = bytes[i]
        }
      }
      1 => {
        let stream = file.create_writable(keep_existing_data=true)
        stream.truncate(at.to_int64())
        stream.close()
        while model.length() > at {
          ignore(model.pop())
        }
        while model.length() < at {
          model.push(0)
        }
      }
      _ => {
        let start = at.min(model.length())
        let end = (at + count).min(model.length())
        let result = read_range(file, at.to_int64(), count.to_int64())
        require(
          result == Bytes::from_array(model[start:end]),
          "Range mismatch at step \{index}",
        )
      }
    }
    require(
      read_bytes(file) == Bytes::from_array(model[:]),
      "Reference mismatch at step \{index}",
    )
    continue index + 1, state
  }
  "ok"
}

///|
fn next_random(value : UInt32) -> UInt32 {
  let value = value ^ (value << 13)
  let value = value ^ (value >> 17)
  value ^ (value << 5)
}

///|
async fn sync_cases(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("worker", create=true)
  let handle = file.create_sync_access_handle()
  require(@opfs.has_sync_access_api(), "Sync API reported in Dedicated Worker")
  errdefer (handle.close() catch { _ => () })
  expect_kind(LockConflict, () => file.create_sync_access_handle().close())
  require(handle.write(buffer(b"ab")) == 2L, "Omitted offset starts at zero")
  require(handle.write(buffer(b"cd")) == 2L, "Sequential write uses cursor")
  require(handle.write(buffer(b"X"), at=1L) == 1L, "Explicit write position")
  require(
    handle.write(buffer(b"Y")) == 1L,
    "Implicit write follows explicit write",
  )
  require(handle.get_size() == 4L, "Positioned write retained suffix")
  let output = FixedArray::make(2, b'!')
  require(
    handle.read(view(output), at=0L) == 2L,
    "Explicit read resets position",
  )
  require(Bytes::from_array(output[:]) == b"aX", "Read starts at zero")

  let tail = FixedArray::make(6, b'!')
  let subview = data_view(tail, 2, 3)
  require(handle.read(subview) == 2L, "Implicit read reports short count")
  require(
    Bytes::from_array(tail[:]) == b"!!Yd!!",
    "DataView respects byte offset and short read",
  )
  require(
    handle.read(view(output)) == 0L,
    "Read after short transfer reaches EOF",
  )

  handle.truncate(2L)
  let source = file_buffer()
  require(
    handle.write(source.as_buffer_source()) == 1L,
    "ArrayBuffer written after truncate",
  )
  require(handle.get_size() == 3L, "Truncate clamps cursor")
  require(
    handle.read(view(output), at=2L) == 1L && output[0] == b'Z',
    "Write follows truncated cursor",
  )
  handle.truncate(5L)
  require(handle.write(buffer(b"P")) == 1L, "Write after growing truncate")
  require(handle.read(view(output), at=3L) == 2L, "Read after extension")
  require(
    Bytes::from_array(output[:]) == b"P\x00",
    "Growing truncate retains cursor",
  )
  require(handle.read(view(output), at=2147483648L) == 0L, "Sync EOF past 2^31")
  expect_sync_kind(InvalidArgument, () => {
    let _ = handle.read(view(output), at=-1L)
  })
  expect_sync_kind(InvalidArgument, () => {
    let _ = handle.write(buffer(b"x"), at=9007199254740991L)
  })
  handle.flush()
  handle.close()
  handle.close()
  expect_sync_kind(InvalidState, () => {
    let _ = handle.get_size()
  })
  file.create_sync_access_handle().close()
  require(file.get_file().size() == 5L, "Close persists size and releases lock")
  "ok"
}

///|
extern "js" fn file_buffer() -> @opfs.ArrayBuffer =
  #| () => Uint8Array.of(90).buffer

///|
extern "js" fn data_view(
  bytes : FixedArray[Byte],
  offset : Int32,
  length : Int32,
) -> @opfs.BufferSource =
  #| (bytes, offset, length) => new DataView(bytes.buffer, bytes.byteOffset + offset, length)

///|
extern "js" fn detached_data_view() -> @opfs.BufferSource =
  #| () => {
  #|   const buffer = new ArrayBuffer(8);
  #|   const view = new DataView(buffer);
  #|   structuredClone(buffer, { transfer: [buffer] });
  #|   return view;
  #| }

///|
async fn detached_buffer_case(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("detached", create=true)
  let handle = file.create_sync_access_handle()
  defer (handle.close() catch { _ => () })
  let detached = detached_data_view()
  expect_sync_kind(InvalidArgument, () => {
    let _ = handle.read(detached)
  })
  expect_sync_kind(InvalidArgument, () => {
    let _ = handle.write(detached, at=0L)
  })
  require(handle.get_size() == 0L, "Rejected buffer did not change the file")
  "ok"
}

///|
async fn read_only_case(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("read-only", create=true)
  let handle = file.create_sync_access_handle_with_mode(ReadOnly) catch {
    @opfs.OpfsError(kind=NotSupported, ..) => return "unsupported: read-only"
    err => raise err
  }
  errdefer (handle.close() catch { _ => () })
  require(handle.read(view(FixedArray::make(1, 0))) == 0L, "Read-only read")
  expect_sync_kind(PermissionDenied, () => {
    let _ = handle.write(buffer(b"x"))
  })
  expect_sync_kind(PermissionDenied, () => handle.truncate(1L))
  expect_sync_kind(PermissionDenied, () => handle.flush())
  let second = file.create_sync_access_handle_with_mode(ReadOnly)
  second.close()
  handle.close()
  "ok"
}

///|
async fn unsafe_case(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("unsafe", create=true)
  let handle = file.create_sync_access_handle_with_mode(ReadWriteUnsafe) catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: readwrite-unsafe"
    err => raise err
  }
  errdefer (handle.close() catch { _ => () })
  let second = file.create_sync_access_handle_with_mode(ReadWriteUnsafe)
  errdefer (second.close() catch { _ => () })
  require(handle.write(buffer(b"x")) == 1L, "Unsafe writer")
  handle.flush()
  require(second.get_size() == 1L, "Concurrent unsafe handle sees the size")
  second.close()
  handle.close()
  "ok"
}

///|
async fn large_offset_case(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let required = 2415919104L
  let estimate = @opfs.estimate_storage()
  guard estimate.quota is Some(quota) && estimate.usage is Some(usage) else {
    return "capacity: browser did not expose remaining quota"
  }
  guard quota - usage >= required else {
    return "capacity: browser quota headroom below 2.25 GiB"
  }
  let file = dir.get_file_handle("large", create=true)
  let offset = 2147483653L
  let stream = file.create_writable() catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    @opfs.OpfsError(kind=QuotaExceeded, ..) =>
      return "capacity: browser rejected large write (quota)"
    err => raise err
  }
  stream.write(Write(Buffer(buffer(b"\xB7")), position=Some(offset))) catch {
    @opfs.OpfsError(kind=QuotaExceeded, ..) =>
      return "capacity: browser rejected large write (quota)"
    err => raise err
  }
  stream.close()
  require(
    file.get_file().size() == offset + 1L,
    "File size after large positioned write",
  )
  require(
    read_range(file, offset - 1L, 3L) == b"\x00\xB7",
    "Large positioned read",
  )
  dir.remove_entry("large")
  expect_kind(NotFound, () => {
    let _ = dir.get_file_handle("large")
  })
  "ok"
}

///|
#export_name("runCase")
pub fn run_case(name : String) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    if name == "clear-root" {
      return clear_root_case()
    }
    with_test_root(dir => {
      match name {
        "directory" => directory_cases(dir)
        "interop" => interop_cases(dir)
        "remove-extension" => remove_extension_cases(dir)
        "writable" => writable_cases(dir)
        "model" => model_cases(dir)
        "sync" => sync_cases(dir)
        "detached-buffer" => detached_buffer_case(dir)
        "read-only" => read_only_case(dir)
        "unsafe" => unsafe_case(dir)
        "large" => large_offset_case(dir)
        "cancel-writable" => cancel_acquisition(dir, false)
        "cancel-sync" => cancel_acquisition(dir, true)
        "cancel-scope" => cancel_scope(dir)
        "queue" => queue_case(dir)
        _ => raise Assertion("Unknown test case")
      }
    })
  })
}
