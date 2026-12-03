///|
extern "js" fn storage_fixture() -> () -> Unit =
  #| () => {
  #|   const previous = Object.getOwnPropertyDescriptor(globalThis, 'navigator');
  #|   Object.defineProperty(globalThis, 'navigator', {
  #|     configurable: true,
  #|     value: { storage: {
  #|       estimate: async () => ({ quota: 9007199254740991 }),
  #|       persist: async () => false,
  #|       getDirectory: async () => { throw new DOMException('origin denied', 'SecurityError'); },
  #|     }},
  #|   });
  #|   return () => {
  #|     if (previous) Object.defineProperty(globalThis, 'navigator', previous);
  #|     else delete globalThis.navigator;
  #|   };
  #| }

///|
async test "storage exposure, missing fields, refusal, and JS error identity" {
  let restore = storage_fixture()
  defer restore()
  assert_true(has_opfs_api())
  let estimate = estimate_storage()
  assert_eq(estimate.usage, None)
  assert_eq(estimate.quota, Some(MAX_SAFE))
  assert_false(request_persistence())
  let missing = try {
    let _ = persisted()
    false
  } catch {
    OpfsError(kind=NotSupported, name="", ..) => true
    _ => false
  }
  assert_true(missing)
  let failed = try {
    let _ = get_directory()
    false
  } catch {
    OpfsError(
      kind=PermissionDenied,
      name="SecurityError",
      message="origin denied",
    ) => true
    _ => false
  }
  assert_true(failed)
}
