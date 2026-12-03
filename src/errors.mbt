///|
#derive(Eq, Debug)
pub(all) enum ErrorKind {
  NotSupported
  NotFound
  TypeMismatch
  InvalidPath
  InvalidArgument
  InvalidState
  PermissionDenied
  QuotaExceeded
  LockConflict
  Aborted
  Closed
  TooLarge
  Unknown
}

///|
#derive(Debug)
pub(all) suberror OpfsError {
  OpfsError(kind~ : ErrorKind, name~ : String, message~ : String)
}

///|
pub impl Show for OpfsError with fn output(self, logger) {
  let OpfsError(kind~, name~, message~) = self
  logger <+ "\{Repr(kind)}"
  if !name.is_empty() {
    logger <+ " (\{name})"
  }
  logger <+ ": \{message}"
}

///|
fn local_error(kind : ErrorKind, message : String) -> OpfsError {
  OpfsError(kind~, name="", message~)
}

///|
fn classify_error(
  name : String,
  lock : Bool,
  message~ : String = "",
) -> ErrorKind {
  match name {
    "NotSupportedError" => NotSupported
    "NotFoundError" => NotFound
    "TypeMismatchError" => TypeMismatch
    "NotAllowedError" | "SecurityError" => PermissionDenied
    "NoModificationAllowedError" if lock => LockConflict
    // WebKit's storage backend returns the default InvalidStateError for lock
    // conflicts. Other InvalidStateError messages describe invalid handles.
    "InvalidStateError" if lock &&
      message == "The object is in an invalid state." => LockConflict
    "NoModificationAllowedError"
    | "InvalidModificationError"
    | "InvalidStateError" => InvalidState
    "QuotaExceededError" => QuotaExceeded
    "AbortError" => Aborted
    "TypeError" | "RangeError" => InvalidArgument
    _ => Unknown
  }
}

///|
const MAX_SAFE : Int64 = 9007199254740991L

///|
const MAX_BUFFER : Int64 = 2147483647L

///|
fn offset_number(value : Int64) -> Double raise OpfsError {
  guard value >= 0L && value <= MAX_SAFE else {
    raise local_error(InvalidArgument, "Size or offset is outside 0..2^53-1")
  }
  value.to_double()
}

///|
fn range_end(start : Int64, length : Int64) -> Int64 raise OpfsError {
  let _ = offset_number(start)
  guard length >= 0L && length <= MAX_SAFE - start else {
    raise local_error(InvalidArgument, "Range end is outside 0..2^53-1")
  }
  start + length
}

///|
fn checked_number(
  value : Double,
  field : String,
  min~ : Int64 = 0L,
  max~ : Int64 = MAX_SAFE,
) -> Int64 raise OpfsError {
  guard value.is_finite() &&
    value == value.trunc() &&
    value >= min.to_double() &&
    value <= max.to_double() else {
    raise local_error(InvalidState, "Browser returned an invalid \{field}")
  }
  value.to_int64()
}

///|
fn check_buffer_length(length : Int64) -> Unit raise OpfsError {
  guard length <= MAX_BUFFER else {
    raise local_error(
      TooLarge,
      "Result cannot fit in Bytes. Use read_range with smaller chunks.",
    )
  }
}

///|
fn buffer_count(
  capacity : Int32,
  start : Int32,
  length : Int32?,
) -> Int32 raise OpfsError {
  guard start >= 0 && start <= capacity else {
    raise local_error(InvalidArgument, "Buffer offset is out of bounds")
  }
  let count = length.unwrap_or(capacity - start)
  guard count >= 0 && count <= capacity - start else {
    raise local_error(InvalidArgument, "Buffer length is out of bounds")
  }
  count
}
