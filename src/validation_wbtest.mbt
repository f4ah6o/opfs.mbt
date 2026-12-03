///|
extern "js" fn number_round_trip(value : Double) -> Double =
  #| value => value

///|
test "JS safe integer round trip (seed 0x01F5)" {
  @quickcheck.check(seed=0x01F5UL, count=400, (bits : UInt64) => {
    let offset = (bits & 0x1FFFFFFFFFFFFFUL).reinterpret_as_int64()
    checked_number(number_round_trip(offset_number(offset)), "offset") == offset
  })
  for value in [0L, 2147483647L, 2147483648L, MAX_SAFE] {
    assert_eq(
      checked_number(number_round_trip(offset_number(value)), "offset"),
      value,
    )
  }
  assert_eq(checked_number(-1.0, "timestamp", min=-MAX_SAFE), -1L)
  assert_eq(range_end(MAX_SAFE - 1L, 1L), MAX_SAFE)
  for pair in [(MAX_SAFE, 1L), (1L, 9223372036854775807L), (-1L, 1L), (1L, -1L)] {
    let (start, length) = pair
    let rejected = try {
      let _ = range_end(start, length)
      false
    } catch {
      OpfsError(kind=InvalidArgument, ..) => true
      _ => false
    }
    assert_true(rejected)
  }
  for value in [0.5, -1.0, 9007199254740992.0, 1.0 / 0.0, 0.0 / 0.0] {
    let rejected = try {
      let _ = checked_number(value, "size")
      false
    } catch {
      OpfsError(kind=InvalidState, ..) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "DOMException classification" {
  for
    pair in [
      ("NotSupportedError", NotSupported),
      ("NotFoundError", NotFound),
      ("TypeMismatchError", TypeMismatch),
      ("NotAllowedError", PermissionDenied),
      ("SecurityError", PermissionDenied),
      ("QuotaExceededError", QuotaExceeded),
      ("InvalidModificationError", InvalidState),
      ("InvalidStateError", InvalidState),
      ("NoModificationAllowedError", InvalidState),
      ("AbortError", Aborted),
      ("TypeError", InvalidArgument),
      ("RangeError", InvalidArgument),
      ("custom", Unknown),
    ] {
    let (name, kind) = pair
    assert_true(classify_error(name, false) == kind)
  }
  assert_true(
    classify_error("NoModificationAllowedError", true) == LockConflict,
  )
}

///|
test "WebKit lock error is contextual" {
  let message = "The object is in an invalid state."
  assert_true(
    classify_error("InvalidStateError", true, message~) == LockConflict,
  )
  assert_true(
    classify_error("InvalidStateError", false, message~) == InvalidState,
  )
  assert_true(
    classify_error("InvalidStateError", true, message="Handle is invalid") ==
    InvalidState,
  )
}

///|
extern "js" fn test_mutate_buffer(buffer : BufferSource) -> Unit =
  #| buffer => { buffer[0] = 0; }

///|
test "a BufferSource made from immutable bytes can be mutated independently" {
  let bytes = b"abc"
  test_mutate_buffer(BufferSource::from_bytes(bytes))
  assert_eq(bytes, b"abc")
}
