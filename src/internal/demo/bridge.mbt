///|
let demo_directory = "moonbit-opfs-demo"

///|
let benchmark_directory = "moonbit-opfs-benchmark"

///|
async fn demo_root() -> @opfs.FileSystemDirectoryHandle raise @opfs.OpfsError {
  @opfs.get_directory().get_directory_handle(demo_directory, create=true)
}

///|
fn invalid(message : String) -> @opfs.OpfsError {
  @opfs.OpfsError(kind=InvalidArgument, name="", message~)
}

///|
fn parse_offset(offset : String) -> Int64 raise @opfs.OpfsError {
  let value = @string.parse_int64(offset) catch {
    _ => raise invalid("Enter a whole number for the byte offset")
  }
  guard value >= 0L && value <= 9007199254740991L else {
    raise invalid("Offset must be between 0 and 9007199254740991")
  }
  value
}

///|
async fn tree(
  directory : @opfs.FileSystemDirectoryHandle,
  prefix : String,
) -> Array[Json] raise @opfs.OpfsError {
  let rows : Array[Json] = []
  let entries = directory.entries()
  while entries.next() is Some((name, entry)) {
    let path = prefix + name
    match entry.as_directory() {
      None => rows.push({ "path": Json::string(path), "kind": "file" })
      Some(child) => {
        rows.push({ "path": Json::string(path), "kind": "directory" })
        rows.append(tree(child, path + "/"))
      }
    }
  }
  rows
}

///|
fn size_json(size : Int64?) -> Json {
  match size {
    Some(value) => Json::number(value.to_double())
    None => Json::null()
  }
}

///|
async fn storage_status() -> Json {
  let availability = try {
    let _ = @opfs.get_directory()
    "Available"
  } catch {
    OpfsError(kind=NotSupported, ..) => "Unavailable"
    _ => "Access failed"
  }
  let estimate = Some(@opfs.estimate_storage()) catch { _ => None }
  let persistence = Json::boolean(@opfs.persisted()) catch { _ => Json::null() }
  {
    "availability": Json::string(availability),
    "usage": size_json(estimate.bind(value => value.usage)),
    "quota": size_json(estimate.bind(value => value.quota)),
    "persisted": persistence,
  }
}

///|
#export_name("command")
pub fn command(operation : String, path : String) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    let result : Json = match operation {
      "status" => storage_status()
      "persist" => Json::boolean(@opfs.request_persistence())
      "tree" => Json::array(tree(demo_root(), ""))
      "mkdir" => {
        let _ = demo_root().mkdir_all(path)
        Json::null()
      }
      "create" => {
        let _ = demo_root().open_file(path, create=true)
        Json::null()
      }
      "delete" => {
        demo_root().remove_all(path)
        Json::null()
      }
      _ => raise invalid("Unrecognized operation")
    }
    result.stringify()
  })
}

///|
#export_name("read")
pub fn read(
  path : String,
  offset : String,
  count : Int32,
) -> @js_async.Promise[Bytes] {
  @js_async.Promise::from_async(() => {
    guard count >= 0 && count <= 65536 else {
      raise invalid("Preview length must be 0–65536 bytes")
    }
    demo_root()
    .open_file(path)
    .read_range(parse_offset(offset), count.to_int64())
  })
}

///|
#export_name("writeAt")
pub fn write_at(
  path : String,
  offset : String,
  data : Bytes,
) -> @js_async.Promise[Unit] {
  @js_async.Promise::from_async(() => {
    let offset = parse_offset(offset)
    guard data.length().to_int64() <= 9007199254740991L - offset else {
      raise invalid("Write extends beyond the supported offset range")
    }
    demo_root()
    .open_file(path, create=true)
    .with_writable(keep_existing_data=true, stream => {
      stream.write(positioned_chunk(offset, data))
    })
  })
}

///|
#external
type Upload

///|
extern "js" fn upload_size(upload : Upload) -> Double =
  #| file => file.size

///|
extern "js" fn upload_chunk(
  upload : Upload,
  start : Double,
  end : Double,
) -> @js_async.Promise[Bytes] =
  #| async (file, start, end) => new Uint8Array(await file.slice(start, end).arrayBuffer())

///|
#export_name("upload")
pub fn upload_file(path : String, upload : Upload) -> @js_async.Promise[Unit] {
  @js_async.Promise::from_async(() => {
    let size = upload_size(upload)
    guard size.is_finite() &&
      size == size.trunc() &&
      size >= 0.0 &&
      size <= 9007199254740991.0 else {
      raise invalid("Upload size is outside the supported range")
    }
    let file = demo_root().open_file(path, create=true)
    file.with_writable(stream => {
      for start = 0.0; start < size; {
        let end = (start + 1048576.0).min(size)
        let bytes = upload_chunk(upload, start, end).wait() catch {
          error => raise invalid("Could not read upload: \{error}")
        }
        stream.write(bytes_chunk(bytes))
        continue end
      }
    })
  })
}

///|
#export_name("workerCapability")
pub fn worker_capability() -> @js_async.Promise[Bool] {
  @js_async.Promise::from_async(() => probe_worker())
}

///|
async fn probe_worker() -> Bool raise @opfs.OpfsError {
  if !@opfs.has_sync_access_api() {
    return false
  }
  let root = @opfs.get_directory().get_directory_handle(
    benchmark_directory,
    create=true,
  )
  let name = "capability-" + random_id()
  let file = root.get_file_handle(name, create=true)
  let result = Ok(file.with_sync_access(_ => ())) catch { err => Err(err) }
  root.remove_entry(name)
  match result {
    Ok(_) => true
    Err(@opfs.OpfsError(kind=NotSupported, ..)) => false
    Err(err) => raise err
  }
}

///|
extern "js" fn random_id() -> String =
  #| () => crypto.randomUUID()
