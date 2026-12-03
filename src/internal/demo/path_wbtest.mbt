///|
extern "js" fn unpaired_utf16() -> String =
  #| () => String.fromCharCode(0xd800)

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
      @opfs.OpfsError(kind=InvalidPath, ..) => true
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
