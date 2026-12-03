///|
#external
pub type Blob

///|
#external
pub type ReadableStream

///|
pub fn Blob::size(self : Blob) -> Int64 raise OpfsError {
  checked_number(js_number(js_raw(self), "size"), "Blob size")
}

///|
pub extern "js" fn Blob::mime_type(self : Blob) -> String =
  #| blob => blob.type

///|
extern "js" fn js_slice(
  blob : Blob,
  start : Double,
  end : Double,
  content_type : String,
) -> Blob =
  #| (blob, start, end, contentType) =>
  #|   blob.slice(start, Number.isNaN(end) ? undefined : end, contentType)

///|
fn blob_index(index : Int64) -> Double raise OpfsError {
  guard index >= -MAX_SAFE && index <= MAX_SAFE else {
    raise local_error(
      InvalidArgument,
      "Blob index is outside the safe integer range",
    )
  }
  index.to_double()
}

///|
pub fn Blob::slice(
  self : Blob,
  start~ : Int64 = 0L,
  end? : Int64,
  content_type~ : String = "",
) -> Blob raise OpfsError {
  let start = blob_index(start)
  let end = match end {
    Some(end) => blob_index(end)
    None => 0.0 / 0.0
  }
  js_slice(self, start, end, content_type)
}

///|
pub async fn Blob::text(self : Blob) -> String raise OpfsError {
  browser_call(() => js_method(js_raw(self), "text"))
}

///|
pub async fn Blob::array_buffer(self : Blob) -> ArrayBuffer raise OpfsError {
  browser_call(() => js_method(js_raw(self), "arrayBuffer"))
}

///|
pub extern "js" fn Blob::stream(self : Blob) -> ReadableStream =
  #| blob => blob.stream()
