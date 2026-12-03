///|
struct DirectoryHandle {
  raw : JsValue
}

///|
struct FileHandle {
  raw : JsValue
}

///|
pub(all) enum Entry {
  File(FileHandle)
  Directory(DirectoryHandle)
}

///|
fn Entry::raw(self : Entry) -> JsValue {
  match self {
    File(file) => file.raw
    Directory(directory) => directory.raw
  }
}

///|
pub fn Entry::name(self : Entry) -> String {
  js_name(self.raw())
}

///|
pub fn DirectoryHandle::name(self : DirectoryHandle) -> String {
  js_name(self.raw)
}

///|
pub fn FileHandle::name(self : FileHandle) -> String {
  js_name(self.raw)
}

///|
pub async fn DirectoryHandle::get_file(
  self : DirectoryHandle,
  name : String,
  create~ : Bool = false,
) -> FileHandle raise OpfsError {
  validate_name(name)
  { raw: browser_call(() => js_file(self.raw, name, create)), }
}

///|
pub async fn DirectoryHandle::get_directory(
  self : DirectoryHandle,
  name : String,
  create~ : Bool = false,
) -> DirectoryHandle raise OpfsError {
  validate_name(name)
  { raw: browser_call(() => js_directory(self.raw, name, create)), }
}

///|
pub async fn DirectoryHandle::remove_entry(
  self : DirectoryHandle,
  name : String,
  recursive~ : Bool = false,
) -> Unit raise OpfsError {
  validate_name(name)
  browser_call(() => js_remove(self.raw, name, recursive))
}

///|
pub async fn DirectoryHandle::list_entries(
  self : DirectoryHandle,
) -> Array[Entry] raise OpfsError {
  let raw : FixedArray[JsValue] = browser_call(() => js_entries(self.raw))
  Array::from_fixed_array(raw).map(entry => {
    if js_is_directory(entry) {
      Directory({ raw: entry, })
    } else {
      File({ raw: entry, })
    }
  })
}

///|
/// Returns an empty array for the directory itself, or None outside its subtree.
pub async fn DirectoryHandle::resolve(
  self : DirectoryHandle,
  target : Entry,
) -> Array[String]? raise OpfsError {
  let raw = browser_call(() => js_resolve(self.raw, target.raw()))
  if js_is_null(raw) {
    None
  } else {
    Some(Array::from_fixed_array(js_cast(raw)))
  }
}

///|
pub async fn Entry::is_same_entry(
  self : Entry,
  target : Entry,
) -> Bool raise OpfsError {
  browser_call(() => js_same_entry(self.raw(), target.raw()))
}

///|
pub async fn DirectoryHandle::is_same_entry(
  self : DirectoryHandle,
  target : Entry,
) -> Bool raise OpfsError {
  Entry::Directory(self).is_same_entry(target)
}

///|
pub async fn FileHandle::is_same_entry(
  self : FileHandle,
  target : Entry,
) -> Bool raise OpfsError {
  Entry::File(self).is_same_entry(target)
}
