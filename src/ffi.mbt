///|
#external
priv type JsValue

///|
#external
priv type JsResult

///|
extern "js" fn invoke_async(
  call : () -> JsValue,
) -> @js_async.Promise[JsResult] =
  #| async (call) => {
  #|   try { return { ok: true, value: await call() }; }
  #|   catch (error) { return { ok: false, error }; }
  #| }

///|
extern "js" fn invoke_sync(call : () -> JsValue) -> JsResult =
  #| (call) => {
  #|   try { return { ok: true, value: call() }; }
  #|   catch (error) { return { ok: false, error }; }
  #| }

///|
extern "js" fn js_ok(result : JsResult) -> Bool =
  #| result => result.ok

///|
extern "js" fn js_value(result : JsResult) -> JsValue =
  #| result => result.value

///|
extern "js" fn js_error_name(result : JsResult) -> String =
  #| result => {
  #|   try { return typeof result.error?.name === 'string' ? result.error.name : ''; }
  #|   catch (_) { return ''; }
  #| }

///|
extern "js" fn js_error_message(result : JsResult) -> String =
  #| result => {
  #|   try { return typeof result.error?.message === 'string' ? result.error.message : String(result.error); }
  #|   catch (_) { return '[unprintable JavaScript error]'; }
  #| }

///|
fn[T] unwrap(result : JsResult, lock~ : Bool = false) -> T raise OpfsError {
  if js_ok(result) {
    js_cast(js_value(result))
  } else {
    let name = js_error_name(result)
    let message = js_error_message(result)
    raise OpfsError(kind=classify_error(name, lock, message~), name~, message~)
  }
}

///|
async fn cancellation_point() -> Unit noraise {
  if @async.is_being_cancelled() {
    @async.pause()
  }
}

///|
/// Wait for settlement before observing cancellation. Resource acquisition uses
/// its own settle path so it can dispose of a successful late result first.
async fn[T] browser_call(call : () -> JsValue) -> T raise OpfsError {
  cancellation_point()
  let result = settle(call)
  cancellation_point()
  unwrap(result)
}

///|
async fn settle(call : () -> JsValue) -> JsResult noraise + nocancel {
  @async.protect_from_cancel(async fn() { invoke_async(call).wait() }) catch {
    err => abort("Unexpected failure waiting for a JavaScript result: \{err}")
  }
}

///|
extern "js" fn js_storage_has(operation_name : String) -> Bool =
  #| operation_name => typeof globalThis.navigator?.storage?.[operation_name] === 'function'

///|
extern "js" fn js_storage(operation_name : String) -> JsValue =
  #| operation_name => globalThis.navigator.storage[operation_name]()

///|
extern "js" fn js_sync_available() -> Bool =
  #| () => typeof DedicatedWorkerGlobalScope === 'function' &&
  #|   globalThis instanceof DedicatedWorkerGlobalScope &&
  #|   typeof globalThis.FileSystemFileHandle?.prototype.createSyncAccessHandle === 'function'

///|
extern "js" fn js_has_mode() -> Bool =
  #| () => typeof globalThis.FileSystemSyncAccessHandle === 'function' &&
  #|   'mode' in globalThis.FileSystemSyncAccessHandle.prototype

///|
extern "js" fn js_mode_is(handle : JsValue, mode : String) -> Bool =
  #| (handle, mode) => handle.mode === mode

///|
extern "js" fn js_directory(
  handle : JsValue,
  name : String,
  create : Bool,
) -> JsValue =
  #| (handle, name, create) => handle.getDirectoryHandle(name, { create })

///|
extern "js" fn js_file(
  handle : JsValue,
  name : String,
  create : Bool,
) -> JsValue =
  #| (handle, name, create) => handle.getFileHandle(name, { create })

///|
extern "js" fn js_remove(
  handle : JsValue,
  name : String,
  recursive : Bool,
) -> JsValue =
  #| (handle, name, recursive) => handle.removeEntry(name, { recursive })

///|
extern "js" fn js_entries(handle : JsValue) -> JsValue =
  #| async handle => {
  #|   const entries = [];
  #|   for await (const entry of handle.values()) entries.push(entry);
  #|   return entries;
  #| }

///|
extern "js" fn js_resolve(directory : JsValue, target : JsValue) -> JsValue =
  #| (directory, target) => directory.resolve(target)

///|
extern "js" fn js_same_entry(first : JsValue, second : JsValue) -> JsValue =
  #| (first, second) => first.isSameEntry(second)

///|
extern "js" fn js_is_null(value : JsValue) -> Bool =
  #| value => value === null

///|
fn[T] js_cast(value : JsValue) -> T = "%identity"

///|
extern "js" fn js_name(handle : JsValue) -> String =
  #| handle => handle.name

///|
extern "js" fn js_is_directory(handle : JsValue) -> Bool =
  #| handle => handle.kind === 'directory'

///|
extern "js" fn js_get_file(handle : JsValue) -> JsValue =
  #| handle => handle.getFile()

///|
extern "js" fn js_has_field(value : JsValue, field : String) -> Bool =
  #| (value, field) => value[field] !== undefined

///|
extern "js" fn js_number(value : JsValue, field : String) -> Double =
  #| (value, field) => typeof value[field] === 'number' ? value[field] : NaN

///|
extern "js" fn js_read_blob(
  file : JsValue,
  start : Double,
  end : Double,
) -> JsValue =
  #| async (file, start, end) => new Uint8Array(await file.slice(start, end).arrayBuffer())

///|
extern "js" fn js_open_writable(file : JsValue, keep : Bool) -> JsValue =
  #| (file, keep) => file.createWritable({ keepExistingData: keep })

///|
extern "js" fn js_open_sync(file : JsValue, mode : String) -> JsValue =
  #| (file, mode) => mode === '' ? file.createSyncAccessHandle() : file.createSyncAccessHandle({ mode })

///|
extern "js" fn js_stream_write(stream : JsValue, bytes : Bytes) -> JsValue =
  #| (stream, bytes) => stream.write(bytes)

///|
extern "js" fn js_stream_write_at(
  stream : JsValue,
  at : Double,
  bytes : Bytes,
) -> JsValue =
  #| (stream, position, data) => stream.write({ type: 'write', position, data })

///|
extern "js" fn js_method(handle : JsValue, operation_name : String) -> JsValue =
  #| (handle, operation_name) => handle[operation_name]()

///|
extern "js" fn js_number_method(
  handle : JsValue,
  operation_name : String,
  n : Double,
) -> JsValue =
  #| (handle, operation_name, n) => handle[operation_name](n)

///|
extern "js" fn js_sync_read(
  handle : JsValue,
  bytes : FixedArray[Byte],
  start : Int32,
  end : Int32,
  at : Double,
) -> JsValue =
  #| (handle, bytes, start, end, at) => handle.read(bytes.subarray(start, end), { at })

///|
extern "js" fn js_sync_write(
  handle : JsValue,
  bytes : Bytes,
  start : Int32,
  end : Int32,
  at : Double,
) -> JsValue =
  #| (handle, bytes, start, end, at) => handle.write(bytes.subarray(start, end), { at })

///|
extern "js" fn js_sync_write_from(
  handle : JsValue,
  bytes : FixedArray[Byte],
  start : Int32,
  end : Int32,
  at : Double,
) -> JsValue =
  #| (handle, bytes, start, end, at) => handle.write(bytes.subarray(start, end), { at })

///|
extern "js" fn js_can_call(handle : JsValue, name : String) -> Bool =
  #| (handle, name) => typeof handle[name] === 'function'
