///|
fn bytes_chunk(bytes : Bytes) -> @opfs.FileSystemWriteChunkType {
  Data(Buffer(@opfs.BufferSource::from_bytes(bytes)))
}

///|
fn positioned_chunk(
  position : Int64,
  bytes : Bytes,
) -> @opfs.FileSystemWriteChunkType {
  Write(Buffer(@opfs.BufferSource::from_bytes(bytes)), position=Some(position))
}

///|
async fn[T] @opfs.FileSystemFileHandle::with_writable(
  self : @opfs.FileSystemFileHandle,
  action : async (@opfs.FileSystemWritableFileStream) -> T raise @opfs.OpfsError,
  keep_existing_data~ : Bool = false,
) -> T raise @opfs.OpfsError {
  let stream = self.create_writable(keep_existing_data~)
  errdefer (@async.protect_from_cancel(() => stream.abort()) catch { _ => () })
  let result = action(stream)
  stream.close()
  result
}

///|
async fn[T] @opfs.FileSystemFileHandle::with_sync_access(
  self : @opfs.FileSystemFileHandle,
  action : (@opfs.FileSystemSyncAccessHandle) -> T raise @opfs.OpfsError,
) -> T raise @opfs.OpfsError {
  let handle = self.create_sync_access_handle()
  errdefer (handle.close() catch { _ => () })
  let result = action(handle)
  handle.close()
  result
}

///|
async fn @opfs.FileSystemFileHandle::read_range(
  self : @opfs.FileSystemFileHandle,
  offset : Int64,
  length : Int64,
) -> Bytes raise @opfs.OpfsError {
  guard length <= 9007199254740991L - offset else {
    raise invalid("Read extends beyond the supported offset range")
  }
  self
  .get_file()
  .slice(start=offset, end=offset + length)
  .array_buffer()
  .as_uint8_array()
  .unsafe_reinterpret_as_bytes()
}
