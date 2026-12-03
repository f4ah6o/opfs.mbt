///|
priv struct Path {
  parts : Array[String]
  directory_only : Bool
}

///|
fn validate_path_units(path : String) -> Unit raise OpfsError {
  let units = path.code_units()
  let mut needs_low = false
  for unit in units {
    let low = unit >= 0xDC00 && unit <= 0xDFFF
    guard needs_low == low && unit != 0 && unit != 92 else {
      raise local_error(
        InvalidPath,
        "Path contains NUL, backslash, or unpaired UTF-16",
      )
    }
    needs_low = unit >= 0xD800 && unit <= 0xDBFF
  }
  guard !needs_low else {
    raise local_error(InvalidPath, "Path contains unpaired UTF-16")
  }
}

///|
fn validate_name(name : String) -> Unit raise OpfsError {
  validate_path_units(name)
  guard !name.is_empty() &&
    name != "." &&
    name != ".." &&
    !name.contains_code_unit(47) else {
    raise local_error(InvalidPath, "Expected one file or directory name")
  }
}

///|
fn normalize(path : String) -> Path raise OpfsError {
  guard !path.is_empty() else {
    raise local_error(InvalidPath, "Path is empty")
  }
  validate_path_units(path)
  let parts = []
  let mut directory_only = false
  for part in path.split("/") {
    directory_only = true
    match part {
      "" | "." => ()
      ".." => {
        guard parts.pop() is Some(_) else {
          raise local_error(InvalidPath, "Path escapes its root")
        }
      }
      _ => {
        parts.push(part.to_owned())
        directory_only = false
      }
    }
  }
  { parts, directory_only, }
}

///|
async fn walk(
  root : DirectoryHandle,
  parts : ArrayView[String],
  create~ : Bool = false,
) -> DirectoryHandle raise OpfsError {
  for part in parts; dir = root {
    continue dir.get_directory(part, create~)
  } nobreak {
    dir
  }
}

///|
fn Path::leaf(self : Path) -> String raise OpfsError {
  match self.parts.last() {
    Some(name) => name
    None =>
      raise local_error(InvalidPath, "Operation requires a name below the root")
  }
}

///|
fn Path::require_file(self : Path) -> Unit raise OpfsError {
  guard !self.directory_only && !self.parts.is_empty() else {
    raise local_error(TypeMismatch, "Path designates a directory")
  }
}

///|
async fn Path::parent(
  self : Path,
  root : DirectoryHandle,
) -> DirectoryHandle raise OpfsError {
  walk(root, self.parts[:self.parts.length() - 1])
}

///|
async fn lookup(root : DirectoryHandle, path : Path) -> Entry raise OpfsError {
  if path.directory_only {
    return Directory(walk(root, path.parts[:]))
  }
  let name = path.leaf()
  let parent = path.parent(root)
  File(parent.get_file(name)) catch {
    OpfsError(kind=TypeMismatch, ..) => Directory(parent.get_directory(name))
    err => raise err
  }
}

///|
pub async fn DirectoryHandle::exists(
  self : DirectoryHandle,
  path : String,
) -> Bool raise OpfsError {
  try {
    let _ = lookup(self, normalize(path))
    true
  } catch {
    OpfsError(kind=NotFound, ..) => false
    err => raise err
  }
}

///|
pub(all) enum Stat {
  File(FileInfo)
  Directory
}

///|
pub async fn DirectoryHandle::stat(
  self : DirectoryHandle,
  path : String,
) -> Stat raise OpfsError {
  match lookup(self, normalize(path)) {
    File(file) => Stat::File(file.info())
    Directory(_) => Stat::Directory
  }
}

///|
pub async fn DirectoryHandle::mkdir(
  self : DirectoryHandle,
  path : String,
) -> DirectoryHandle raise OpfsError {
  let path = normalize(path)
  if path.parts.is_empty() {
    return self
  }
  path.parent(self).get_directory(path.leaf(), create=true)
}

///|
pub async fn DirectoryHandle::mkdir_all(
  self : DirectoryHandle,
  path : String,
) -> DirectoryHandle raise OpfsError {
  walk(self, normalize(path).parts[:], create=true)
}

///|
pub async fn DirectoryHandle::open_file(
  self : DirectoryHandle,
  path : String,
  create~ : Bool = false,
) -> FileHandle raise OpfsError {
  let path = normalize(path)
  path.require_file()
  path.parent(self).get_file(path.leaf(), create~)
}

///|
pub async fn DirectoryHandle::read_file(
  self : DirectoryHandle,
  path : String,
) -> Bytes raise OpfsError {
  self.open_file(path).read()
}

///|
pub async fn DirectoryHandle::write_file(
  self : DirectoryHandle,
  path : String,
  data : Bytes,
) -> Unit raise OpfsError {
  self.open_file(path, create=true).write(data)
}

///|
pub async fn DirectoryHandle::read_dir(
  self : DirectoryHandle,
  path : String,
) -> Array[Entry] raise OpfsError {
  walk(self, normalize(path).parts[:]).list_entries()
}

///|
/// Type check and removal are separate browser operations.
pub async fn DirectoryHandle::remove_file(
  self : DirectoryHandle,
  path : String,
) -> Unit raise OpfsError {
  let path = normalize(path)
  let name = path.leaf()
  path.require_file()
  let parent = path.parent(self)
  let _ = parent.get_file(name)
  parent.remove_entry(name)
}

///|
/// Removes an empty directory. Type check and removal are separate operations.
pub async fn DirectoryHandle::remove_dir(
  self : DirectoryHandle,
  path : String,
) -> Unit raise OpfsError {
  let path = normalize(path)
  let name = path.leaf()
  let parent = path.parent(self)
  let _ = parent.get_directory(name)
  parent.remove_entry(name)
}

///|
/// Recursively removes a path, accepting absence only. A trailing directory
/// designator requires the target to be a directory before removal.
pub async fn DirectoryHandle::remove_all(
  self : DirectoryHandle,
  path : String,
) -> Unit raise OpfsError {
  let path = normalize(path)
  let name = path.leaf()
  try {
    let parent = path.parent(self)
    if path.directory_only {
      let _ = parent.get_directory(name)
    }
    parent.remove_entry(name, recursive=true)
  } catch {
    OpfsError(kind=NotFound, ..) => ()
    err => raise err
  }
}
