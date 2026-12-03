///|
#external
pub type FileSystemWritableFileStream

///|
pub(all) enum WriteData {
  Buffer(BufferSource)
  Text(String)
  Blob(Blob)
}

///|
pub(all) enum FileSystemWriteChunkType {
  Data(WriteData)
  Write(WriteData, position~ : Int64?)
  Seek(Int64)
  Truncate(Int64)
}

///|
pub async fn FileSystemFileHandle::create_writable(
  self : FileSystemFileHandle,
  keep_existing_data~ : Bool = false,
) -> FileSystemWritableFileStream raise OpfsError {
  cancellation_point()
  let raw = js_raw(self)
  guard js_can_call(raw, "createWritable") else {
    raise local_error(NotSupported, "Browser does not expose writable streams")
  }
  let result = settle(() => js_open_writable(raw, keep_existing_data))
  if @async.is_being_cancelled() && js_ok(result) {
    let _ = settle(() => js_method(js_value(result), "abort"))
  }
  cancellation_point()
  unwrap(result, lock=true)
}

///|
fn WriteData::native(self : WriteData) -> JsValue {
  match self {
    Buffer(buffer) => js_raw(buffer)
    Text(text) => js_raw(text)
    Blob(blob) => js_raw(blob)
  }
}

///|
extern "js" fn js_write_params(data : JsValue, position : Double) -> JsValue =
  #| (data, position) => Number.isNaN(position)
  #|   ? { type: 'write', data }
  #|   : { type: 'write', data, position }

///|
extern "js" fn js_seek_params(position : Double) -> JsValue =
  #| position => ({ type: 'seek', position })

///|
extern "js" fn js_truncate_params(size : Double) -> JsValue =
  #| size => ({ type: 'truncate', size })

///|
fn FileSystemWriteChunkType::native(
  self : FileSystemWriteChunkType,
) -> JsValue raise OpfsError {
  match self {
    Data(data) => data.native()
    Write(data, position~) => {
      let position = match position {
        Some(position) => offset_number(position)
        None => 0.0 / 0.0
      }
      js_write_params(data.native(), position)
    }
    Seek(position) => js_seek_params(offset_number(position))
    Truncate(size) => js_truncate_params(offset_number(size))
  }
}

///|
extern "js" fn js_write(stream : JsValue, chunk : JsValue) -> JsValue =
  #| (stream, chunk) => stream.write(chunk)

///|
pub async fn FileSystemWritableFileStream::write(
  self : FileSystemWritableFileStream,
  chunk : FileSystemWriteChunkType,
) -> Unit raise OpfsError {
  let chunk = chunk.native()
  browser_call(() => js_write(js_raw(self), chunk))
}

///|
pub async fn FileSystemWritableFileStream::seek(
  self : FileSystemWritableFileStream,
  position : Int64,
) -> Unit raise OpfsError {
  let position = offset_number(position)
  browser_call(() => js_number_method(js_raw(self), "seek", position))
}

///|
pub async fn FileSystemWritableFileStream::truncate(
  self : FileSystemWritableFileStream,
  size : Int64,
) -> Unit raise OpfsError {
  let size = offset_number(size)
  browser_call(() => js_number_method(js_raw(self), "truncate", size))
}

///|
pub async fn FileSystemWritableFileStream::close(
  self : FileSystemWritableFileStream,
) -> Unit raise OpfsError {
  browser_call(() => js_method(js_raw(self), "close"))
}

///|
pub async fn FileSystemWritableFileStream::abort(
  self : FileSystemWritableFileStream,
) -> Unit raise OpfsError {
  browser_call(() => js_method(js_raw(self), "abort"))
}

///|
pub extern "js" fn FileSystemWritableFileStream::locked(
  self : FileSystemWritableFileStream,
) -> Bool =
  #| stream => stream.locked

///|
pub fn FileSystemWritableFileStream::get_writer(
  self : FileSystemWritableFileStream,
) -> WritableStreamDefaultWriter raise OpfsError {
  unwrap(invoke_sync(() => js_method(js_raw(self), "getWriter")))
}
