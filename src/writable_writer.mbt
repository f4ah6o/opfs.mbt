///|
#external
pub type WritableStreamDefaultWriter

///|
pub async fn WritableStreamDefaultWriter::write(
  self : WritableStreamDefaultWriter,
  chunk : FileSystemWriteChunkType,
) -> Unit raise OpfsError {
  let chunk = chunk.native()
  browser_call(() => js_write(js_raw(self), chunk))
}

///|
pub async fn WritableStreamDefaultWriter::close(
  self : WritableStreamDefaultWriter,
) -> Unit raise OpfsError {
  browser_call(() => js_method(js_raw(self), "close"))
}

///|
pub async fn WritableStreamDefaultWriter::abort(
  self : WritableStreamDefaultWriter,
) -> Unit raise OpfsError {
  browser_call(() => js_method(js_raw(self), "abort"))
}

///|
pub fn WritableStreamDefaultWriter::release_lock(
  self : WritableStreamDefaultWriter,
) -> Unit raise OpfsError {
  unwrap(invoke_sync(() => js_method(js_raw(self), "releaseLock")))
}
