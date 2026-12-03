///|
pub(all) struct FileInfo {
  size : Int64
  last_modified_ms : Int64
}

///|
fn file_size(snapshot : JsValue) -> Int64 raise OpfsError {
  checked_number(js_number(snapshot, "size"), "file size")
}

///|
pub async fn FileHandle::info(self : FileHandle) -> FileInfo raise OpfsError {
  let snapshot = browser_call(() => js_get_file(self.raw))
  {
    size: file_size(snapshot),
    last_modified_ms: checked_number(
      js_number(snapshot, "lastModified"),
      "lastModified",
      min=-MAX_SAFE,
    ),
  }
}

///|
async fn read_slice(
  snapshot : JsValue,
  start : Int64,
  end : Int64,
) -> Bytes raise OpfsError {
  let length = end - start
  check_buffer_length(length)
  if length == 0L {
    return b""
  }
  let data : Bytes = browser_call(() => {
    js_read_blob(snapshot, start.to_double(), end.to_double())
  })
  guard data.length().to_int64() == length else {
    raise local_error(
      InvalidState,
      "Browser returned an unexpected Blob length",
    )
  }
  data
}

///|
pub async fn FileHandle::read(self : FileHandle) -> Bytes raise OpfsError {
  let snapshot = browser_call(() => js_get_file(self.raw))
  read_slice(snapshot, 0L, file_size(snapshot))
}

///|
/// Reads at most length bytes from a single File snapshot.
pub async fn FileHandle::read_range(
  self : FileHandle,
  offset : Int64,
  length : Int64,
) -> Bytes raise OpfsError {
  let end = range_end(offset, length)
  let snapshot = browser_call(() => js_get_file(self.raw))
  let size = file_size(snapshot)
  read_slice(snapshot, offset.min(size), end.min(size))
}

///|
/// Replaces the full file on commit.
pub async fn FileHandle::write(
  self : FileHandle,
  data : Bytes,
) -> Unit raise OpfsError {
  self.with_writable(stream => stream.write(data))
}

///|
pub async fn FileHandle::write_at(
  self : FileHandle,
  offset : Int64,
  data : Bytes,
  keep_existing_data~ : Bool,
) -> Unit raise OpfsError {
  let _ = range_end(offset, data.length().to_int64())
  self.with_writable(keep_existing_data~, stream => {
    stream.write_at(offset, data)
  })
}

///|
pub async fn FileHandle::truncate(
  self : FileHandle,
  size : Int64,
) -> Unit raise OpfsError {
  let _ = offset_number(size)
  self.with_writable(keep_existing_data=true, stream => stream.truncate(size))
}
