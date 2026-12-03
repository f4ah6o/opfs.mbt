///|
extern "js" fn unpaired_utf16() -> String =
  #| () => String.fromCharCode(0xd800)

///|
extern "js" fn number_round_trip(value : Double) -> Double =
  #| value => value

///|
test "path normalization and directory designators" {
  for input in ["a/b/", "/a//😀/../b/.", "a/./b/", "a/b/c/.."] {
    let path = normalize(input)
    assert_eq(path.parts, ["a", "b"])
    assert_true(path.directory_only)
  }
  for input in ["/", ".", "a/..", "//./"] {
    let path = normalize(input)
    assert_true(path.parts.is_empty())
    assert_true(path.directory_only)
  }
  assert_false(normalize("/a/b").directory_only)
  for input in ["", "../a", "a/../../b", "a\\b", "a\u0000b", unpaired_utf16()] {
    let rejected = try {
      let _ = normalize(input)
      false
    } catch {
      OpfsError(kind=InvalidPath, ..) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "normal form is stable (seed 0x0F50)" {
  @quickcheck.check(seed=0x0F50UL, count=400, (numbers : Array[Int32]) => {
    let expected = numbers.map(n => "d\{n}")
    let input = expected.map(part => "\{part}//./discard/..").join("/")
    let normalized = normalize("/" + input + "/.")
    normalized.parts == expected &&
    normalized.directory_only &&
    normalize("/" + normalized.parts.join("/") + "/.").parts == expected
  })
}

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
test "buffer and transfer limits" {
  assert_eq(buffer_count(8, 8, None), 0)
  assert_eq(buffer_count(8, 1, None), 7)
  assert_eq(buffer_count(8, 2, Some(3)), 3)
  for pair in [(-1, 1), (9, 0), (0, -1), (1, 2147483647)] {
    let (start, count) = pair
    let rejected = try {
      let _ = buffer_count(8, start, Some(count))
      false
    } catch {
      OpfsError(kind=InvalidArgument, ..) => true
      _ => false
    }
    assert_true(rejected)
  }
  check_buffer_length(MAX_BUFFER)
  let rejected = try {
    check_buffer_length(MAX_BUFFER + 1L)
    false
  } catch {
    OpfsError(kind=TooLarge, ..) => true
    _ => false
  }
  assert_true(rejected)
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
extern "js" fn fixture_stream() -> JsValue =
  #| () => ({
  #|   seek: async () => {},
  #|   write: async () => { throw new Error('overflow reached browser write'); },
  #| })

///|
async test "sequential stream writes validate the implicit cursor" {
  let stream : WritableFileStream = {
    raw: fixture_stream(),
    state: Open,
    position: 0L,
  }
  stream.seek(MAX_SAFE)
  let rejected = try {
    stream.write(b"x")
    false
  } catch {
    OpfsError(kind=InvalidArgument, ..) => true
    _ => false
  }
  assert_true(rejected)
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
