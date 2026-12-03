///|
#external
pub type FileSystemFileHandle

///|
pub fn FileSystemFileHandle::as_handle(
  self : FileSystemFileHandle,
) -> FileSystemHandle = "%identity"

///|
pub async fn FileSystemFileHandle::get_file(
  self : FileSystemFileHandle,
) -> File raise OpfsError {
  browser_call(() => js_get_file(js_raw(self)))
}

///|
#external
pub type File

///|
pub fn File::as_blob(self : File) -> Blob = "%identity"

///|
pub fn File::name(self : File) -> String {
  js_name(js_raw(self))
}

///|
pub fn File::last_modified(self : File) -> Int64 raise OpfsError {
  checked_number(
    js_number(js_raw(self), "lastModified"),
    "lastModified",
    min=-MAX_SAFE,
  )
}

///|
pub fn File::size(self : File) -> Int64 raise OpfsError {
  self.as_blob().size()
}

///|
pub fn File::mime_type(self : File) -> String {
  self.as_blob().mime_type()
}

///|
pub fn File::slice(
  self : File,
  start~ : Int64 = 0L,
  end? : Int64,
  content_type~ : String = "",
) -> Blob raise OpfsError {
  self.as_blob().slice(start~, end?, content_type~)
}

///|
pub async fn File::text(self : File) -> String raise OpfsError {
  self.as_blob().text()
}

///|
pub async fn File::array_buffer(self : File) -> ArrayBuffer raise OpfsError {
  self.as_blob().array_buffer()
}

///|
pub fn File::stream(self : File) -> ReadableStream {
  self.as_blob().stream()
}
