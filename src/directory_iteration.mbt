///|
#external
pub type DirectoryEntries

///|
#external
pub type DirectoryKeys

///|
#external
pub type DirectoryValues

///|
fn[T] directory_iterator(
  directory : FileSystemDirectoryHandle,
  operation : String,
) -> T raise OpfsError {
  unwrap(invoke_sync(() => js_method(js_raw(directory), operation)))
}

///|
pub fn FileSystemDirectoryHandle::entries(
  self : FileSystemDirectoryHandle,
) -> DirectoryEntries raise OpfsError {
  directory_iterator(self, "entries")
}

///|
pub fn FileSystemDirectoryHandle::keys(
  self : FileSystemDirectoryHandle,
) -> DirectoryKeys raise OpfsError {
  directory_iterator(self, "keys")
}

///|
pub fn FileSystemDirectoryHandle::values(
  self : FileSystemDirectoryHandle,
) -> DirectoryValues raise OpfsError {
  directory_iterator(self, "values")
}

///|
extern "js" fn iterator_done(result : JsValue) -> Bool =
  #| result => result.done

///|
extern "js" fn iterator_value(result : JsValue) -> JsValue =
  #| result => result.value

///|
extern "js" fn entry_name(pair : JsValue) -> String =
  #| pair => pair[0]

///|
extern "js" fn entry_handle(pair : JsValue) -> FileSystemHandle =
  #| pair => pair[1]

///|
async fn iterator_next(iterator : JsValue) -> JsValue? raise OpfsError {
  let result = browser_call(() => js_method(iterator, "next"))
  if iterator_done(result) {
    None
  } else {
    Some(iterator_value(result))
  }
}

///|
pub async fn DirectoryEntries::next(
  self : DirectoryEntries,
) -> (String, FileSystemHandle)? raise OpfsError {
  iterator_next(js_raw(self)).map(pair => (entry_name(pair), entry_handle(pair)))
}

///|
pub async fn DirectoryKeys::next(
  self : DirectoryKeys,
) -> String? raise OpfsError {
  iterator_next(js_raw(self)).map(js_cast)
}

///|
pub async fn DirectoryValues::next(
  self : DirectoryValues,
) -> FileSystemHandle? raise OpfsError {
  iterator_next(js_raw(self)).map(js_cast)
}
