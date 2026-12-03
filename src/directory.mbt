///|
#external
pub type FileSystemDirectoryHandle

///|
pub fn FileSystemDirectoryHandle::as_handle(
  self : FileSystemDirectoryHandle,
) -> FileSystemHandle = "%identity"

///|
pub async fn FileSystemDirectoryHandle::get_file_handle(
  self : FileSystemDirectoryHandle,
  name : String,
  create~ : Bool = false,
) -> FileSystemFileHandle raise OpfsError {
  browser_call(() => js_file(js_raw(self), name, create))
}

///|
pub async fn FileSystemDirectoryHandle::get_directory_handle(
  self : FileSystemDirectoryHandle,
  name : String,
  create~ : Bool = false,
) -> FileSystemDirectoryHandle raise OpfsError {
  browser_call(() => js_directory(js_raw(self), name, create))
}

///|
pub async fn FileSystemDirectoryHandle::remove_entry(
  self : FileSystemDirectoryHandle,
  name : String,
  recursive~ : Bool = false,
) -> Unit raise OpfsError {
  browser_call(() => js_remove_entry(js_raw(self), name, recursive))
}

///|
/// Returns an empty array for the directory itself, or None outside its subtree.
pub async fn FileSystemDirectoryHandle::resolve(
  self : FileSystemDirectoryHandle,
  target : FileSystemHandle,
) -> Array[String]? raise OpfsError {
  let raw = browser_call(() => js_resolve(js_raw(self), js_raw(target)))
  if js_is_null(raw) {
    None
  } else {
    Some(Array::from_fixed_array(js_cast(raw)))
  }
}

///|
/// Removes the children observed during enumeration, retaining this directory.
pub async fn FileSystemDirectoryHandle::clear(
  self : FileSystemDirectoryHandle,
) -> Unit raise OpfsError {
  let keys = self.keys()
  let names : Array[String] = []
  while keys.next() is Some(name) {
    names.push(name)
  }
  for name in names {
    self.remove_entry(name, recursive=true) catch {
      OpfsError(kind=NotFound, ..) => ()
      err => raise err
    }
  }
}
