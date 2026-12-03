///|
extern "js" fn removal_fixture() -> FileSystemDirectoryHandle =
  #| () => ({
  #|   calls: [],
  #|   remaining: new Set(['first', 'blocked', 'last']),
  #|   keys() {
  #|     const self = this;
  #|     return (async function* () {
  #|       for (const key of ['first', 'vanished', 'blocked', 'last']) {
  #|         self.calls.push('next:' + key);
  #|         yield key;
  #|       }
  #|       self.calls.push('done');
  #|     })();
  #|   },
  #|   async removeEntry(key, { recursive }) {
  #|     this.calls.push('remove:' + key + ':' + recursive);
  #|     if (key === 'blocked') throw new DOMException('denied', 'NotAllowedError');
  #|     if (!this.remaining.delete(key)) throw new DOMException('missing', 'NotFoundError');
  #|   },
  #| })

///|
extern "js" fn fixture_calls(
  directory : FileSystemDirectoryHandle,
) -> FixedArray[String] =
  #| directory => directory.calls

///|
extern "js" fn fixture_remaining(
  directory : FileSystemDirectoryHandle,
) -> FixedArray[String] =
  #| directory => [...directory.remaining]

///|
async test "keys are pulled one at a time" {
  let directory = removal_fixture()
  let keys = directory.keys()
  assert_eq(fixture_calls(directory), [])
  assert_eq(keys.next(), Some("first"))
  assert_eq(fixture_calls(directory), ["next:first"])
  assert_eq(keys.next(), Some("vanished"))
  assert_eq(fixture_calls(directory), ["next:first", "next:vanished"])
}

///|
async test "clear ignores a vanished child and reports the next error" {
  let directory = removal_fixture()
  let outcome = try {
    directory.clear()
    None
  } catch {
    OpfsError(kind~, ..) => Some(kind)
  }
  assert_true(outcome == Some(PermissionDenied))
  assert_eq(fixture_calls(directory), [
    "next:first", "next:vanished", "next:blocked", "next:last", "done", "remove:first:true",
    "remove:vanished:true", "remove:blocked:true",
  ])
  assert_eq(fixture_remaining(directory), ["blocked", "last"])
}
