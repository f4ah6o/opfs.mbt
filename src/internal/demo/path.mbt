///|
priv struct Path {
  parts : Array[String]
  directory_only : Bool
}

///|
fn validate_path_units(path : String) -> Unit raise @opfs.OpfsError {
  let units = path.code_units()
  let mut needs_low = false
  for unit in units {
    let low = unit >= 0xDC00 && unit <= 0xDFFF
    guard needs_low == low && unit != 0 && unit != 92 else {
      raise invalid_path("Path contains NUL, backslash, or unpaired UTF-16")
    }
    needs_low = unit >= 0xD800 && unit <= 0xDBFF
  }
  guard !needs_low else { raise invalid_path("Path contains unpaired UTF-16") }
}

///|
fn normalize(path : String) -> Path raise @opfs.OpfsError {
  guard !path.is_empty() else { raise invalid_path("Path is empty") }
  validate_path_units(path)
  let parts = []
  let mut directory_only = false
  for part in path.split("/") {
    directory_only = true
    match part {
      "" | "." => ()
      ".." => {
        guard parts.pop() is Some(_) else {
          raise invalid_path("Path escapes its root")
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
  root : @opfs.FileSystemDirectoryHandle,
  parts : ArrayView[String],
  create~ : Bool = false,
) -> @opfs.FileSystemDirectoryHandle raise @opfs.OpfsError {
  for part in parts; dir = root {
    continue dir.get_directory_handle(part, create~)
  } nobreak {
    dir
  }
}

///|
fn Path::leaf(self : Path) -> String raise @opfs.OpfsError {
  match self.parts.last() {
    Some(name) => name
    None => raise invalid_path("Operation requires a name below the root")
  }
}

///|
fn Path::require_file(self : Path) -> Unit raise @opfs.OpfsError {
  guard !self.directory_only && !self.parts.is_empty() else {
    raise @opfs.OpfsError(
      kind=TypeMismatch,
      name="",
      message="Path designates a directory",
    )
  }
}

///|
async fn Path::parent(
  self : Path,
  root : @opfs.FileSystemDirectoryHandle,
) -> @opfs.FileSystemDirectoryHandle raise @opfs.OpfsError {
  walk(root, self.parts[:self.parts.length() - 1])
}

///|
async fn @opfs.FileSystemDirectoryHandle::mkdir_all(
  self : @opfs.FileSystemDirectoryHandle,
  path : String,
) -> @opfs.FileSystemDirectoryHandle raise @opfs.OpfsError {
  walk(self, normalize(path).parts[:], create=true)
}

///|
async fn @opfs.FileSystemDirectoryHandle::open_file(
  self : @opfs.FileSystemDirectoryHandle,
  path : String,
  create~ : Bool = false,
) -> @opfs.FileSystemFileHandle raise @opfs.OpfsError {
  let path = normalize(path)
  path.require_file()
  path.parent(self).get_file_handle(path.leaf(), create~)
}

///|
async fn @opfs.FileSystemDirectoryHandle::remove_all(
  self : @opfs.FileSystemDirectoryHandle,
  path : String,
) -> Unit raise @opfs.OpfsError {
  let path = normalize(path)
  let name = path.leaf()
  try {
    let parent = path.parent(self)
    if path.directory_only {
      let _ = parent.get_directory_handle(name)
    }
    parent.remove_entry(name, recursive=true)
  } catch {
    OpfsError(kind=NotFound, ..) => ()
    err => raise err
  }
}

///|
fn invalid_path(message : String) -> @opfs.OpfsError {
  @opfs.OpfsError(kind=InvalidPath, name="", message~)
}
