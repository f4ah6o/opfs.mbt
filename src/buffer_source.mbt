///|
#external
pub type ArrayBuffer

///|
/// A native ArrayBuffer or view such as Uint8Array or DataView. JavaScript FFI
/// can pass either directly. The object's byte offset and length are preserved.
#external
pub type BufferSource

///|
pub fn ArrayBuffer::as_buffer_source(self : ArrayBuffer) -> BufferSource = "%identity"

///|
/// Creates a Uint8Array view over the same ArrayBuffer.
pub extern "js" fn ArrayBuffer::as_uint8_array(
  self : ArrayBuffer,
) -> FixedArray[Byte] =
  #| buffer => new Uint8Array(buffer)

///|
/// Copies immutable bytes into a native view that can also be used for reads.
pub extern "js" fn BufferSource::from_bytes(bytes : Bytes) -> BufferSource =
  #| bytes => bytes.slice()

///|
pub fn BufferSource::from_uint8_array(bytes : FixedArray[Byte]) -> BufferSource = "%identity"
