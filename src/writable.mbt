///|
priv enum StreamState {
  Open
  Busy
  Finished
}

///|
struct WritableFileStream {
  raw : JsValue
  mut state : StreamState
  mut position : Int64
}

///|
pub async fn FileHandle::create_writable(
  self : FileHandle,
  keep_existing_data~ : Bool = false,
) -> WritableFileStream raise OpfsError {
  cancellation_point()
  guard js_can_call(self.raw, "createWritable") else {
    raise local_error(NotSupported, "Browser does not expose writable streams")
  }
  let result = settle(() => js_open_writable(self.raw, keep_existing_data))
  if @async.is_being_cancelled() && js_ok(result) {
    let raw = js_value(result)
    let _ = settle(() => js_method(raw, "abort"))
  }
  cancellation_point()
  { raw: unwrap(result, lock=true), state: Open, position: 0L, }
}

///|
fn WritableFileStream::require_open(
  self : WritableFileStream,
) -> Unit raise OpfsError {
  match self.state {
    Open => ()
    Busy =>
      raise local_error(InvalidState, "Another stream operation is in progress")
    Finished => raise local_error(Closed, "Writable stream has ended")
  }
}

///|
async fn WritableFileStream::operate(
  self : WritableFileStream,
  call : () -> JsValue,
  terminal~ : Bool = false,
  position? : Int64,
) -> Unit raise OpfsError {
  cancellation_point()
  self.state = Busy
  defer {
    self.state = if terminal { Finished } else { Open }
  }
  let result = settle(call)
  if js_ok(result) && position is Some(position) {
    self.position = position
  }
  cancellation_point()
  unwrap(result)
}

///|
pub async fn WritableFileStream::write(
  self : WritableFileStream,
  data : Bytes,
) -> Unit raise OpfsError {
  self.require_open()
  let end = range_end(self.position, data.length().to_int64())
  self.operate(() => js_stream_write(self.raw, data), position=end)
}

///|
pub async fn WritableFileStream::write_at(
  self : WritableFileStream,
  offset : Int64,
  data : Bytes,
) -> Unit raise OpfsError {
  self.require_open()
  let end = range_end(offset, data.length().to_int64())
  self.operate(
    () => js_stream_write_at(self.raw, offset.to_double(), data),
    position=end,
  )
}

///|
pub async fn WritableFileStream::seek(
  self : WritableFileStream,
  offset : Int64,
) -> Unit raise OpfsError {
  self.require_open()
  let numeric = offset_number(offset)
  self.operate(
    () => js_number_method(self.raw, "seek", numeric),
    position=offset,
  )
}

///|
pub async fn WritableFileStream::truncate(
  self : WritableFileStream,
  size : Int64,
) -> Unit raise OpfsError {
  self.require_open()
  let numeric = offset_number(size)
  self.operate(
    () => js_number_method(self.raw, "truncate", numeric),
    position=self.position.min(size),
  )
}

///|
pub async fn WritableFileStream::close(
  self : WritableFileStream,
) -> Unit raise OpfsError {
  self.require_open()
  self.operate(() => js_method(self.raw, "close"), terminal=true)
}

///|
pub async fn WritableFileStream::abort(
  self : WritableFileStream,
) -> Unit raise OpfsError {
  self.require_open()
  self.operate(() => js_method(self.raw, "abort"), terminal=true)
}

///|
async fn WritableFileStream::discard(
  self : WritableFileStream,
) -> Unit noraise + nocancel {
  if self.state is Open {
    self.state = Busy
    defer {
      self.state = Finished
    }
    let _ = settle(() => js_method(self.raw, "abort"))
  }
}

///|
/// Owns stream termination. The callback writes without closing or aborting.
pub async fn[T] FileHandle::with_writable(
  self : FileHandle,
  action : async (WritableFileStream) -> T raise OpfsError,
  keep_existing_data~ : Bool = false,
) -> T raise OpfsError {
  let stream = self.create_writable(keep_existing_data~)
  errdefer stream.discard()
  let value = action(stream)
  stream.close()
  value
}
