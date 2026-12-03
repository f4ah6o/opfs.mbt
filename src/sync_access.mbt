///|
pub(all) enum SyncAccessMode {
  ReadWrite
  ReadOnly
  ReadWriteUnsafe
}

///|
struct SyncAccessHandle {
  raw : JsValue
  mode : SyncAccessMode
  mut closed : Bool
}

///|
fn SyncAccessMode::option_name(self : SyncAccessMode) -> String {
  match self {
    ReadWrite => ""
    ReadOnly => "read-only"
    ReadWriteUnsafe => "readwrite-unsafe"
  }
}

///|
pub async fn FileHandle::open_sync_access(
  self : FileHandle,
  mode~ : SyncAccessMode = ReadWrite,
) -> SyncAccessHandle raise OpfsError {
  guard has_sync_access_api() else {
    raise local_error(
      NotSupported,
      "Sync access requires a supported Dedicated Worker",
    )
  }
  let option_name = mode.option_name()
  guard option_name.is_empty() || js_has_mode() else {
    raise local_error(
      NotSupported,
      "Browser does not expose verifiable sync access modes",
    )
  }
  cancellation_point()
  let result = settle(() => js_open_sync(self.raw, option_name))
  if @async.is_being_cancelled() && js_ok(result) {
    let _ = invoke_sync(() => js_method(js_value(result), "close"))
  }
  cancellation_point()
  let raw : JsValue = unwrap(result, lock=true)
  guard option_name.is_empty() || js_mode_is(raw, option_name) else {
    let _ = invoke_sync(() => js_method(raw, "close"))
    raise local_error(
      NotSupported,
      "Browser did not open the requested sync access mode",
    )
  }
  { raw, mode, closed: false, }
}

///|
fn SyncAccessHandle::require_open(
  self : SyncAccessHandle,
) -> Unit raise OpfsError {
  guard !self.closed else {
    raise local_error(Closed, "Sync access handle is closed")
  }
}

///|
fn SyncAccessHandle::require_write(
  self : SyncAccessHandle,
) -> Unit raise OpfsError {
  self.require_open()
  guard !(self.mode is ReadOnly) else {
    raise local_error(PermissionDenied, "Sync access handle is read-only")
  }
}

///|
fn transfer_count(
  operation : () -> JsValue,
  count : Int32,
) -> Int32 raise OpfsError {
  let n : Double = unwrap(invoke_sync(operation))
  checked_number(n, "transfer count", max=count.to_int64()).to_int()
}

///|
pub fn SyncAccessHandle::read(
  self : SyncAccessHandle,
  buffer : FixedArray[Byte],
  at~ : Int64 = 0L,
  buffer_offset~ : Int32 = 0,
  length? : Int32,
) -> Int32 raise OpfsError {
  self.require_open()
  let count = buffer_count(buffer.length(), buffer_offset, length)
  let _ = range_end(at, count.to_int64())
  transfer_count(
    () => {
      js_sync_read(
        self.raw,
        buffer,
        buffer_offset,
        buffer_offset + count,
        at.to_double(),
      )
    },
    count,
  )
}

///|
pub fn SyncAccessHandle::write(
  self : SyncAccessHandle,
  buffer : Bytes,
  at~ : Int64 = 0L,
  buffer_offset~ : Int32 = 0,
  length? : Int32,
) -> Int32 raise OpfsError {
  self.require_write()
  let count = buffer_count(buffer.length(), buffer_offset, length)
  let _ = range_end(at, count.to_int64())
  transfer_count(
    () => {
      js_sync_write(
        self.raw,
        buffer,
        buffer_offset,
        buffer_offset + count,
        at.to_double(),
      )
    },
    count,
  )
}

///|
pub fn SyncAccessHandle::write_from(
  self : SyncAccessHandle,
  buffer : FixedArray[Byte],
  at~ : Int64 = 0L,
  buffer_offset~ : Int32 = 0,
  length? : Int32,
) -> Int32 raise OpfsError {
  self.require_write()
  let count = buffer_count(buffer.length(), buffer_offset, length)
  let _ = range_end(at, count.to_int64())
  transfer_count(
    () => {
      js_sync_write_from(
        self.raw,
        buffer,
        buffer_offset,
        buffer_offset + count,
        at.to_double(),
      )
    },
    count,
  )
}

///|
pub fn SyncAccessHandle::get_size(
  self : SyncAccessHandle,
) -> Int64 raise OpfsError {
  self.require_open()
  let size : Double = unwrap(invoke_sync(() => js_method(self.raw, "getSize")))
  checked_number(size, "file size")
}

///|
pub fn SyncAccessHandle::truncate(
  self : SyncAccessHandle,
  size : Int64,
) -> Unit raise OpfsError {
  self.require_write()
  let size = offset_number(size)
  unwrap(invoke_sync(() => js_number_method(self.raw, "truncate", size)))
}

///|
pub fn SyncAccessHandle::flush(self : SyncAccessHandle) -> Unit raise OpfsError {
  self.require_write()
  unwrap(invoke_sync(() => js_method(self.raw, "flush")))
}

///|
pub fn SyncAccessHandle::close(self : SyncAccessHandle) -> Unit raise OpfsError {
  if !self.closed {
    unwrap(invoke_sync(() => js_method(self.raw, "close")))
    self.closed = true
  }
}

///|
/// Closes on scope exit. Use flush explicitly when required.
pub async fn[T] FileHandle::with_sync_access(
  self : FileHandle,
  action : async (SyncAccessHandle) -> T raise OpfsError,
  mode~ : SyncAccessMode = ReadWrite,
) -> T raise OpfsError {
  let handle = self.open_sync_access(mode~)
  errdefer (handle.close() catch { _ => () })
  let value = action(handle)
  handle.close()
  value
}
