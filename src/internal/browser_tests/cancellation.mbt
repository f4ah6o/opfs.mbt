///|
#external
priv type Gate

///|
/// Wrap one native call. The browser still acquires the real handle or performs
/// the real I/O. Hold its Promise before releasing the result to MoonBit.
extern "js" fn install_gate(
  interface_name : String,
  operation : String,
  disposer : String,
) -> Gate =
  #| (interfaceName, operation, disposer) => {
  #|   let proto = globalThis[interfaceName].prototype;
  #|   while (proto && !Object.hasOwn(proto, operation)) proto = Object.getPrototypeOf(proto);
  #|   if (!proto) throw new Error("Missing native operation: " + operation);
  #|   const descriptor = Object.getOwnPropertyDescriptor(proto, operation);
  #|   let entered, release;
  #|   const gate = {
  #|     entered: new Promise(resolve => { entered = resolve; }),
  #|     pause: new Promise(resolve => { release = resolve; }),
  #|     disposals: 0,
  #|     release: () => release(),
  #|     restore: () => Object.defineProperty(proto, operation, descriptor),
  #|   };
  #|   Object.defineProperty(proto, operation, {
  #|     ...descriptor,
  #|     async value(...args) {
  #|       gate.restore();
  #|       const resource = await descriptor.value.apply(this, args);
  #|       if (disposer) {
  #|         const original = resource[disposer];
  #|         resource[disposer] = function (...args) {
  #|           const result = original.apply(this, args);
  #|           if (result instanceof Promise) {
  #|             return result.then(value => { gate.disposals++; return value; });
  #|           }
  #|           gate.disposals++;
  #|           return result;
  #|         };
  #|       }
  #|       entered();
  #|       await gate.pause;
  #|       return resource;
  #|     },
  #|   });
  #|   return gate;
  #| }

///|
extern "js" fn gate_entered(gate : Gate) -> @js_async.Promise[Unit] =
  #| gate => gate.entered

///|
extern "js" fn gate_release(gate : Gate) -> Unit =
  #| gate => gate.release()

///|
extern "js" fn gate_restore(gate : Gate) -> Unit =
  #| gate => { gate.restore(); gate.release(); }

///|
extern "js" fn gate_disposals(gate : Gate) -> Int32 =
  #| gate => gate.disposals

///|
extern "js" fn cancelled(
  promise : @js_async.Promise[Unit],
) -> @js_async.Promise[Bool] =
  #| async promise => {
  #|   try { await promise; return false; }
  #|   catch (error) {
  #|     if (error?.name === 'AbortError') return true;
  #|     throw error;
  #|   }
  #| }

///|
async fn cancel_acquisition(
  dir : @opfs.DirectoryHandle,
  sync_access : Bool,
) -> String {
  let file = dir.get_file("acquisition", create=true)
  try {
    if sync_access {
      file.with_sync_access(_ => ())
    } else {
      file.write(b"committed")
    }
  } catch {
    @opfs.OpfsError(kind=NotSupported, ..) => return "unsupported: acquisition"
    err => raise err
  }
  let gate = if sync_access {
    install_gate("FileSystemFileHandle", "createSyncAccessHandle", "close")
  } else {
    install_gate("FileSystemFileHandle", "createWritable", "abort")
  }
  defer gate_restore(gate)
  let controller = @js_async.AbortController()
  let eventual = cancelled(
    @js_async.Promise::from_async(abort_signal=controller.signal(), () => {
      if sync_access {
        file.open_sync_access().close()
      } else {
        file.create_writable().close()
      }
    }),
  )
  gate_entered(gate).wait()
  controller.abort()
  gate_release(gate)
  require(eventual.wait(), "Acquisition must propagate cancellation")
  require(
    gate_disposals(gate) == 1,
    "Acquired resource must be disposed before cancellation returns",
  )
  if sync_access {
    file.with_sync_access(_ => ())
  } else {
    require(
      file.read() == b"committed",
      "Cancelled acquisition leaves committed bytes intact",
    )
    file.write(b"reopened")
    require(file.read() == b"reopened", "Write after cancelled acquisition")
  }
  "ok"
}

///|
async fn cancel_scope(dir : @opfs.DirectoryHandle) -> String {
  let file = dir.get_file("scope", create=true)
  file.write(b"original") catch {
    @opfs.OpfsError(kind=NotSupported, ..) =>
      return "unsupported: writable streams"
    err => raise err
  }
  let write_gate = install_gate("FileSystemWritableFileStream", "write", "")
  defer gate_restore(write_gate)
  let controller = @js_async.AbortController()
  let eventual = cancelled(
    @js_async.Promise::from_async(abort_signal=controller.signal(), () => {
      file.with_writable(stream => stream.write(b"cancelled"))
    }),
  )
  gate_entered(write_gate).wait()
  controller.abort()
  gate_release(write_gate)
  require(
    eventual.wait() && file.read() == b"original",
    "Scope aborted before close",
  )
  let stream = file.create_writable()
  stream.write(b"committed")
  let close_gate = install_gate("FileSystemWritableFileStream", "close", "")
  defer gate_restore(close_gate)
  let close_controller = @js_async.AbortController()
  let closing = cancelled(
    @js_async.Promise::from_async(abort_signal=close_controller.signal(), () => {
      stream.close()
    }),
  )
  gate_entered(close_gate).wait()
  expect_kind(InvalidState, () => stream.write(b"too late"))
  close_controller.abort()
  gate_release(close_gate)
  require(closing.wait(), "Close cancellation propagated after settlement")
  expect_kind(Closed, () => stream.abort())
  require(
    file.read() == b"committed",
    "Started close commits despite cancellation",
  )
  "ok"
}
