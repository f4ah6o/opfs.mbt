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
  action : async (@opfs.DirectoryHandle) -> String,
) -> String {
  let root = @opfs.get_root()
  let name = "opfs-integration-" + unique_id()
  let directory = root.get_directory(name, create=true)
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
async fn directory_cases(dir : @opfs.DirectoryHandle) -> String {
  require(@opfs.has_opfs_api(), "OPFS API exposure")
  require(!@opfs.has_sync_access_api(), "Window should not expose sync access")
  let estimate = @opfs.estimate_storage()
  require(estimate.quota.unwrap_or(1L) > 0L, "Positive quota when reported")
  let _ = @opfs.persisted()
  require(dir.exists("/") && dir.exists("."), "Root designators")
  expect_kind(NotFound, () => {
    let _ = dir.mkdir("missing/child")
  })
  let nested = dir.mkdir_all("/outer//skip/../😀/")
  let other = dir.mkdir("other")
  let file = dir.open_file("outer/😀/payload", create=true)
  require(
    nested.name() == "😀" && file.name() == "payload",
    "Names and Unicode",
  )
  require(dir.resolve(@opfs.Entry::Directory(dir)) == Some([]), "Resolve self")
  require(
    dir.resolve(@opfs.Entry::File(file)) == Some(["outer", "😀", "payload"]),
    "Resolve descendant",
  )
  require(
    other.resolve(@opfs.Entry::File(file)) is None,
    "Resolve outside subtree",
  )
  require(dir.is_same_entry(@opfs.Entry::Directory(dir)), "Directory identity")
  require(
    file.is_same_entry(@opfs.Entry::File(nested.get_file("payload"))),
    "File identity",
  )
  require(
    !dir.is_same_entry(@opfs.Entry::File(file)),
    "Different kinds have different identity",
  )
  require(dir.read_dir("/outer/./😀/") is [File(_)], "Typed listing")
  require(dir.stat("/outer/😀/") is @opfs.Stat::Directory, "Directory stat")
  require(
    dir.stat("outer/😀/payload") is @opfs.Stat::File({ size: 0L, .. }),
    "File stat",
  )
  require(!dir.exists("absent/child"), "Missing path")
  expect_kind(TypeMismatch, () => {
    let _ = dir.exists("outer/😀/payload/")
  })
  expect_kind(TypeMismatch, () => {
    let _ = dir.open_file("outer/😀/payload/")
  })
  expect_kind(TypeMismatch, () => dir.remove_file("outer/😀"))
  expect_kind(TypeMismatch, () => dir.remove_dir("outer/😀/payload"))
  expect_kind(TypeMismatch, () => dir.remove_all("outer/😀/payload/"))
  expect_kind(InvalidPath, () => dir.remove_all("outer/../"))
  expect_kind(InvalidState, () => dir.remove_dir("outer"))
  expect_kind(NotSupported, () => {
    let _ = file.open_sync_access()
  })
  dir.remove_file("outer/😀/payload")
  dir.remove_dir("outer/😀")
  dir.remove_all("outer")
  dir.remove_all("missing/nested")
  require(dir.list_entries() is [Directory(_)], "Removal and listing")
  "ok"
}

///|
async fn writable_cases(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("payload", create=true)
  let stream = file.create_writable() catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    err => raise err
  }
  stream.write(b"\x00\xFF\xAB\x02")
  stream.seek(1L)
  stream.write(b"\x11")
  stream.truncate(3L)
  stream.close()
  require(file.info().size == 3L, "Size after close")
  require(file.read() == b"\x00\x11\xAB", "Binary contents after close")
  expect_kind(Closed, () => stream.write(b""))
  expect_kind(Closed, () => stream.close())
  require(file.read_range(1L, 99L) == b"\x11\xAB", "Short range at EOF")
  require(file.read_range(2147483648L, 1L) == b"", "EOF past 2^31")
  require(
    file.read_range(9007199254740991L, 0L) == b"",
    "EOF at safe integer limit",
  )
  expect_kind(InvalidArgument, () => {
    let _ = file.read_range(9007199254740991L, 1L)
  })
  let abandoned = file.create_writable(keep_existing_data=true)
  abandoned.write_at(0L, b"x")
  abandoned.abort()
  expect_kind(Closed, () => abandoned.seek(0L))
  require(
    dir.read_file("payload") == b"\x00\x11\xAB",
    "Abort retained original",
  )
  expect_kind(InvalidArgument, () => {
    file.with_writable(writer => {
      writer.write(b"discard this")
      writer.seek(-1L)
    })
  })
  require(file.read() == b"\x00\x11\xAB", "Callback error triggered abort")
  file.write_at(1L, b"!", keep_existing_data=true)
  require(file.read() == b"\x00!\xAB", "Positioned write preserved suffix")
  file.write_at(1L, b"?", keep_existing_data=false)
  require(file.read() == b"\x00?", "Positioned write can replace")
  file.truncate(3L)
  require(file.read() == b"\x00?\x00", "Extend fills with zeros")
  dir.write_file("payload", b"done")
  require(file.read() == b"done", "Full replacement")
  "ok"
}

///|
async fn model_cases(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("model", create=true)
  file.write(b"") catch {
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
        file.write_at(at.to_int64(), bytes, keep_existing_data=true)
        while model.length() < at + count {
          model.push(0)
        }
        for i in 0..<count {
          model[at + i] = bytes[i]
        }
      }
      1 => {
        file.truncate(at.to_int64())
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
        let result = file.read_range(at.to_int64(), count.to_int64())
        require(
          result == Bytes::from_array(model[start:end]),
          "Range mismatch at step \{index}",
        )
      }
    }
    require(
      file.read() == Bytes::from_array(model[:]),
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
async fn sync_cases(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("worker", create=true)
  let handle = file.open_sync_access() catch {
    @opfs.OpfsError(kind=NotSupported, ..) => return "unsupported: sync access"
    err => raise err
  }
  require(@opfs.has_sync_access_api(), "Sync API reported in Dedicated Worker")
  errdefer (handle.close() catch { _ => () })
  expect_kind(LockConflict, () => {
    let competitor = file.open_sync_access()
    competitor.close()
  })
  let bytes = FixedArray::makei(6, i => (i + 10).to_byte())
  require(
    handle.write_from(bytes, at=1L, buffer_offset=2, length=3) == 3,
    "Partial mutable write",
  )
  require(
    handle.write(b"abc", at=4L, buffer_offset=1) == 2,
    "Partial immutable write",
  )
  require(handle.get_size() == 6L, "Sync file size")
  handle.truncate(5L)
  handle.flush()
  handle.close()
  handle.close()
  expect_sync_kind(Closed, () => {
    let _ = handle.get_size()
  })
  let reader = file.open_sync_access()
  errdefer (reader.close() catch { _ => () })
  let buffer = FixedArray::make(8, b'!')
  require(
    reader.read(buffer, at=1L, buffer_offset=2, length=6) == 4,
    "Short sync read",
  )
  require(
    Bytes::from_array(buffer[:]) == b"!!\x0c\x0d\x0eb!!",
    "Partial read mutated only the requested region",
  )
  require(reader.read(buffer, at=2147483648L) == 0, "Sync EOF past 2^31")
  expect_sync_kind(InvalidArgument, () => {
    let _ = reader.read(buffer, buffer_offset=9)
  })
  reader.close()
  file.with_sync_access(h => {
    h.truncate(4L)
    h.flush()
  })
  require(file.info().size == 4L, "Scope closes and file is readable")
  "ok"
}

///|
async fn read_only_case(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("read-only", create=true)
  let handle = file.open_sync_access(mode=ReadOnly) catch {
    @opfs.OpfsError(kind=NotSupported, ..) => return "unsupported: read-only"
    err => raise err
  }
  errdefer (handle.close() catch { _ => () })
  require(handle.read(FixedArray::make(1, 0)) == 0, "Read-only read")
  expect_sync_kind(PermissionDenied, () => {
    let _ = handle.write(b"x")
  })
  expect_sync_kind(PermissionDenied, () => handle.truncate(1L))
  expect_sync_kind(PermissionDenied, () => handle.flush())
  let second = file.open_sync_access(mode=ReadOnly)
  second.close()
  handle.close()
  "ok"
}

///|
async fn unsafe_case(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("unsafe", create=true)
  let handle = file.open_sync_access(mode=ReadWriteUnsafe) catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: readwrite-unsafe"
    err => raise err
  }
  errdefer (handle.close() catch { _ => () })
  let second = file.open_sync_access(mode=ReadWriteUnsafe)
  errdefer (second.close() catch { _ => () })
  require(handle.write(b"x") == 1, "Unsafe writer")
  handle.flush()
  require(second.get_size() == 1L, "Concurrent unsafe handle sees the size")
  second.close()
  handle.close()
  "ok"
}

///|
async fn large_offset_case(dir : @opfs.DirectoryHandle) -> String {
  let required = 2415919104L
  let estimate = @opfs.estimate_storage()
  guard estimate.quota is Some(quota) && estimate.usage is Some(usage) else {
    return "capacity: browser did not expose remaining quota"
  }
  guard quota - usage >= required else {
    return "capacity: browser quota headroom below 2.25 GiB"
  }
  let file = dir.get_file("large", create=true)
  let offset = 2147483653L
  file.write_at(offset, b"\xB7", keep_existing_data=false) catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    @opfs.OpfsError(kind=QuotaExceeded, ..) =>
      return "capacity: browser rejected large write (quota)"
    err => raise err
  }
  require(
    file.info().size == offset + 1L,
    "File size after large positioned write",
  )
  require(
    file.read_range(offset - 1L, 3L) == b"\x00\xB7",
    "Large positioned read",
  )
  expect_kind(TooLarge, () => {
    let _ = file.read()
  })
  dir.remove_file("large")
  require(!dir.exists("large"), "Large file removed")
  "ok"
}

///|
#export_name("runCase")
pub fn run_case(name : String) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    with_test_root(dir => {
      match name {
        "directory" => directory_cases(dir)
        "writable" => writable_cases(dir)
        "model" => model_cases(dir)
        "sync" => sync_cases(dir)
        "read-only" => read_only_case(dir)
        "unsafe" => unsafe_case(dir)
        "large" => large_offset_case(dir)
        "cancel-writable" => cancel_acquisition(dir, false)
        "cancel-sync" => cancel_acquisition(dir, true)
        "cancel-scope" => cancel_scope(dir)
        _ => raise Assertion("Unknown test case")
      }
    })
  })
}
