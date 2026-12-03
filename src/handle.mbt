///|
#external
pub type FileSystemHandle

///|
#derive(Eq, Debug)
pub(all) enum FileSystemHandleKind {
  File
  Directory
}

///|
pub fn FileSystemHandle::kind(self : FileSystemHandle) -> FileSystemHandleKind {
  if js_is_directory(js_raw(self)) {
    Directory
  } else {
    File
  }
}

///|
pub fn FileSystemHandle::name(self : FileSystemHandle) -> String {
  js_name(js_raw(self))
}

///|
pub fn FileSystemHandle::as_file(
  self : FileSystemHandle,
) -> FileSystemFileHandle? {
  if self.kind() is File {
    Some(js_cast(js_raw(self)))
  } else {
    None
  }
}

///|
pub fn FileSystemHandle::as_directory(
  self : FileSystemHandle,
) -> FileSystemDirectoryHandle? {
  if self.kind() is Directory {
    Some(js_cast(js_raw(self)))
  } else {
    None
  }
}

///|
pub async fn FileSystemHandle::is_same_entry(
  self : FileSystemHandle,
  target : FileSystemHandle,
) -> Bool raise OpfsError {
  browser_call(() => js_same_entry(js_raw(self), js_raw(target)))
}

///|
/// Calls the browser's optional handle removal extension.
pub async fn FileSystemHandle::remove(
  self : FileSystemHandle,
  recursive~ : Bool = false,
) -> Unit raise OpfsError {
  guard js_can_call(js_raw(self), "remove") else {
    raise local_error(
      NotSupported,
      "Browser does not expose FileSystemHandle.remove",
    )
  }
  browser_call(() => js_remove_handle(js_raw(self), recursive))
}

///|
extern "js" fn js_remove_handle(handle : JsValue, recursive : Bool) -> JsValue =
  #| (handle, recursive) => handle.remove({ recursive })
