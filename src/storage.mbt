///|
pub(all) struct StorageEstimate {
  usage : Int64?
  quota : Int64?
}

///|
/// Reports whether the current realm exposes the OPFS entry point.
pub fn has_opfs_api() -> Bool {
  js_storage_has("getDirectory")
}

///|
/// Reports exposure in a Dedicated Worker. Opening a handle checks usability.
pub fn has_sync_access_api() -> Bool {
  js_sync_available()
}

///|
fn require_storage(operation_name : String) -> Unit raise OpfsError {
  guard js_storage_has(operation_name) else {
    raise local_error(
      NotSupported,
      "StorageManager.\{operation_name} is unavailable",
    )
  }
}

///|
pub async fn get_directory() -> FileSystemDirectoryHandle raise OpfsError {
  require_storage("getDirectory")
  browser_call(() => js_storage("getDirectory"))
}

///|
fn estimate_field(value : JsValue, field : String) -> Int64? raise OpfsError {
  if js_has_field(value, field) {
    Some(checked_number(js_number(value, field), field))
  } else {
    None
  }
}

///|
pub async fn estimate_storage() -> StorageEstimate raise OpfsError {
  require_storage("estimate")
  let value = browser_call(() => js_storage("estimate"))
  {
    usage: estimate_field(value, "usage"),
    quota: estimate_field(value, "quota"),
  }
}

///|
pub async fn persisted() -> Bool raise OpfsError {
  require_storage("persisted")
  browser_call(() => js_storage("persisted"))
}

///|
pub async fn request_persistence() -> Bool raise OpfsError {
  require_storage("persist")
  browser_call(() => js_storage("persist"))
}
