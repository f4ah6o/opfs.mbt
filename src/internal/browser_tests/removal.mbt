///|
extern "js" fn supports_remove(handle : @opfs.FileSystemHandle) -> Bool =
  #| handle => typeof handle.remove === 'function'

///|
extern "js" fn hide_remove(handle : @opfs.FileSystemHandle) -> () -> Unit =
  #| handle => {
  #|   Object.defineProperty(handle, 'remove', { value: undefined, configurable: true });
  #|   return () => { delete handle.remove; };
  #| }

///|
async fn remove_extension_cases(
  dir : @opfs.FileSystemDirectoryHandle,
) -> String {
  let child = dir.get_directory_handle("delete-me", create=true)
  let _ = child.get_file_handle("nested", create=true)
  let handle = child.as_handle()
  let native = supports_remove(handle)
  {
    let restore = hide_remove(handle)
    defer restore()
    expect_kind(NotSupported, () => handle.remove(recursive=true))
  }
  if native {
    expect_kind(InvalidState, () => handle.remove())
    handle.remove(recursive=true)
    require(dir.keys().next() is None, "Native removal deleted the subtree")
  } else {
    expect_kind(NotSupported, () => handle.remove())
    require(
      child.keys().next() == Some("nested"),
      "Unavailable remove leaves contents",
    )
  }
  if native {
    "ok: native remove"
  } else {
    "ok: remove unavailable"
  }
}

///|
async fn clear_root_case() -> String {
  // Playwright gives each invocation a disposable, initially empty profile.
  let root = @opfs.get_directory()
  require(root.keys().next() is None, "Root fixture must start empty")
  let child = root.get_directory_handle("subtree", create=true)
  let _ = child.get_file_handle("nested", create=true)
  let _ = root.get_file_handle("file", create=true)
  root.clear()
  require(root.entries().next() is None, "Clear removed every child")
  require(
    root.as_handle().is_same_entry(@opfs.get_directory().as_handle()),
    "Root retained",
  )
  root.clear()
  let _ = root.get_file_handle("after-clear", create=true)
  require(root.keys().next() == Some("after-clear"), "Root remains writable")
  "ok"
}
