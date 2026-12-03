///|
pub(all) enum SyncAccessMode {
  ReadWrite
  ReadOnly
  ReadWriteUnsafe
}

///|
#external
pub type FileSystemSyncAccessHandle

///|
fn SyncAccessMode::option_name(self : SyncAccessMode) -> String {
  match self {
    ReadWrite => ""
    ReadOnly => "read-only"
    ReadWriteUnsafe => "readwrite-unsafe"
  }
}

///|
pub async fn FileSystemFileHandle::create_sync_access_handle(
  self : FileSystemFileHandle,
) -> FileSystemSyncAccessHandle raise OpfsError {
  self.create_sync_access_handle_with_mode(ReadWrite)
}

///|
pub async fn FileSystemFileHandle::create_sync_access_handle_with_mode(
  self : FileSystemFileHandle,
  mode : SyncAccessMode,
) -> FileSystemSyncAccessHandle raise OpfsError {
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
  let result = settle(() => js_open_sync(js_raw(self), option_name))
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
  js_cast(raw)
}

///|
fn FileSystemSyncAccessHandle::require_write(
  self : FileSystemSyncAccessHandle,
) -> Unit raise OpfsError {
  guard !js_mode_is(js_raw(self), "read-only") else {
    raise local_error(PermissionDenied, "Sync access handle is read-only")
  }
}

///|
extern "js" fn js_transfer(
  handle : FileSystemSyncAccessHandle,
  operation : String,
  buffer : BufferSource,
  at : Double,
) -> JsValue =
  #| (handle, operation, buffer, at) => Number.isNaN(at)
  #|   ? handle[operation](buffer)
  #|   : handle[operation](buffer, { at })

///|
fn FileSystemSyncAccessHandle::transfer(
  self : FileSystemSyncAccessHandle,
  operation : String,
  buffer : BufferSource,
  at : Int64?,
) -> Int64 raise OpfsError {
  let byte_length : Double = unwrap(
    invoke_sync(() => js_raw(js_number(js_raw(buffer), "byteLength"))),
  )
  let length = checked_number(byte_length, "buffer length")
  let position = match at {
    None => 0.0 / 0.0
    Some(at) => {
      let _ = range_end(at, length)
      at.to_double()
    }
  }
  let n : Double = unwrap(
    invoke_sync(() => js_transfer(self, operation, buffer, position)),
  )
  checked_number(n, "transfer count", max=length)
}

///|
/// Reads into a native buffer or view. With no offset, the browser uses its cursor.
pub fn FileSystemSyncAccessHandle::read(
  self : FileSystemSyncAccessHandle,
  buffer : BufferSource,
  at? : Int64,
) -> Int64 raise OpfsError {
  self.transfer("read", buffer, at)
}

///|
/// Returns the number of bytes written. With no offset, the browser uses its cursor.
pub fn FileSystemSyncAccessHandle::write(
  self : FileSystemSyncAccessHandle,
  buffer : BufferSource,
  at? : Int64,
) -> Int64 raise OpfsError {
  self.require_write()
  self.transfer("write", buffer, at)
}

///|
pub fn FileSystemSyncAccessHandle::get_size(
  self : FileSystemSyncAccessHandle,
) -> Int64 raise OpfsError {
  let size : Double = unwrap(
    invoke_sync(() => js_method(js_raw(self), "getSize")),
  )
  checked_number(size, "file size")
}

///|
pub fn FileSystemSyncAccessHandle::truncate(
  self : FileSystemSyncAccessHandle,
  size : Int64,
) -> Unit raise OpfsError {
  self.require_write()
  let size = offset_number(size)
  unwrap(invoke_sync(() => js_number_method(js_raw(self), "truncate", size)))
}

///|
pub fn FileSystemSyncAccessHandle::flush(
  self : FileSystemSyncAccessHandle,
) -> Unit raise OpfsError {
  self.require_write()
  unwrap(invoke_sync(() => js_method(js_raw(self), "flush")))
}

///|
pub fn FileSystemSyncAccessHandle::close(
  self : FileSystemSyncAccessHandle,
) -> Unit raise OpfsError {
  unwrap(invoke_sync(() => js_method(js_raw(self), "close")))
}
