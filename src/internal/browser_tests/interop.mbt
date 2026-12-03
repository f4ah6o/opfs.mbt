///|
extern "js" fn same_object(
  base : @opfs.FileSystemHandle,
  file : @opfs.FileSystemFileHandle,
  directory : @opfs.FileSystemDirectoryHandle,
  parent : @opfs.FileSystemHandle,
) -> Bool =
  #| (base, file, directory, parent) =>
  #|   base === file && directory === parent &&
  #|   file instanceof FileSystemFileHandle &&
  #|   directory instanceof FileSystemDirectoryHandle

///|
extern "js" fn clone_handle(
  handle : @opfs.FileSystemHandle,
) -> @opfs.FileSystemHandle =
  #| handle => structuredClone(handle)

///|
extern "js" fn worker_roundtrip(
  handle : @opfs.FileSystemHandle,
) -> @js_async.Promise[@opfs.FileSystemHandle] =
  #| async handle => {
  #|   const worker = new Worker('./fixture-worker.js', { type: 'module' });
  #|   try {
  #|     return await new Promise((resolve, reject) => {
  #|       worker.onmessage = ({ data }) => {
  #|         if (data.error) reject(new Error(data.error));
  #|         else resolve(data.handle);
  #|       };
  #|       worker.onmessageerror = reject;
  #|       worker.onerror = reject;
  #|       worker.postMessage({ handle });
  #|     });
  #|   } finally {
  #|     worker.terminate();
  #|   }
  #| }

///|
extern "js" fn indexed_db_roundtrip(
  handle : @opfs.FileSystemHandle,
) -> @js_async.Promise[@opfs.FileSystemHandle] =
  #| async handle => {
  #|   const dbName = 'opfs-handles-' + crypto.randomUUID();
  #|   const result = request => new Promise((resolve, reject) => {
  #|     request.onsuccess = () => resolve(request.result);
  #|     request.onerror = () => reject(request.error);
  #|   });
  #|   const open = indexedDB.open(dbName);
  #|   open.onupgradeneeded = () => open.result.createObjectStore('handles');
  #|   const db = await result(open);
  #|   try {
  #|     const write = db.transaction('handles', 'readwrite');
  #|     write.objectStore('handles').put(handle, 'entry');
  #|     await new Promise((resolve, reject) => {
  #|       write.oncomplete = resolve;
  #|       write.onabort = () => reject(write.error);
  #|     });
  #|     const read = db.transaction('handles', 'readonly');
  #|     return await result(read.objectStore('handles').get('entry'));
  #|   } finally {
  #|     db.close();
  #|     await result(indexedDB.deleteDatabase(dbName));
  #|   }
  #| }

///|
async fn interop_cases(dir : @opfs.FileSystemDirectoryHandle) -> String {
  let file = dir.get_file_handle("roundtrip", create=true)
  let base = file.as_handle()
  let parent = dir.as_handle()
  guard base.as_file() is Some(typed_file) &&
    parent.as_directory() is Some(typed_dir) else {
    fail("Expected both handle casts to succeed")
  }
  require(
    same_object(base, typed_file, typed_dir, parent),
    "Casts preserve JS identity",
  )
  for handle in [base, parent] {
    let clone = clone_handle(handle)
    require(handle.is_same_entry(clone), "Structured clone identity")
    let worker = worker_roundtrip(handle).wait()
    require(handle.is_same_entry(worker), "Worker identity")
    let stored = indexed_db_roundtrip(handle).wait()
    require(handle.is_same_entry(stored), "IndexedDB identity")
  }
  "ok"
}
