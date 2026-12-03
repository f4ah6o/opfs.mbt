///|
extern "js" fn clock_ms() -> Double =
  #| () => performance.now()

///|
priv enum Strategy {
  Reuse
  Allocate
  Async
}

///|
priv struct Timing {
  write_ms : Double
  read_ms : Double
  flush_ms : Double
  close_ms : Double
}

///|
fn page_value(page : Int32, index : Int32) -> Byte {
  match index {
    0 => page.to_byte()
    1 => (page >> 8).to_byte()
    _ => ((page * 71 + index * 29 + index / 256) & 255).to_byte()
  }
}

///|
fn fill_page(buffer : FixedArray[Byte], page : Int32) -> Unit {
  for index in 0..<buffer.length() {
    buffer[index] = page_value(page, index)
  }
}

///|
fn page_offsets(count : Int32, random : Bool) -> Array[Int32] {
  let order = Array::makei(count, i => i)
  if random {
    for i = count - 1, seed = 0x0F500001U; i > 0; {
      let seed = seed * 1664525U + 1013904223U
      let j = (seed % (i + 1).reinterpret_as_uint()).reinterpret_as_int()
      let previous = order[i]
      order[i] = order[j]
      order[j] = previous
      continue i - 1, seed
    }
  }
  order
}

///|
fn check_count(count : Int64, expected : Int32) -> Unit raise @opfs.OpfsError {
  guard count == expected.to_int64() else {
    raise invalid("Short page transfer")
  }
}

///|
async fn run_sync(
  file : @opfs.FileSystemFileHandle,
  order : Array[Int32],
  page_size : Int32,
  reuse : Bool,
) -> Timing raise @opfs.OpfsError {
  let buffer = FixedArray::make(page_size, b'\x00')
  let handle = file.create_sync_access_handle()
  errdefer (handle.close() catch { _ => () })
  let start_write = clock_ms()
  for page in order {
    let bytes = if reuse {
      buffer
    } else {
      FixedArray::make(page_size, b'\x00')
    }
    fill_page(bytes, page)
    check_count(
      handle.write(
        @opfs.BufferSource::from_uint8_array(bytes),
        at=page.to_int64() * page_size.to_int64(),
      ),
      page_size,
    )
  }
  let end_write = clock_ms()
  handle.flush()
  let end_flush = clock_ms()
  handle.close()
  let end_write_close = clock_ms()
  let reader = file.create_sync_access_handle()
  errdefer (reader.close() catch { _ => () })
  let start_read = clock_ms()
  for page in order {
    let bytes = if reuse {
      buffer
    } else {
      FixedArray::make(page_size, b'\x00')
    }
    check_count(
      reader.read(
        @opfs.BufferSource::from_uint8_array(bytes),
        at=page.to_int64() * page_size.to_int64(),
      ),
      page_size,
    )
  }
  let end_read = clock_ms()
  reader.close()
  let end_read_close = clock_ms()
  // Verify every byte after flush and close outside the measured read loop.
  file.with_sync_access(check => {
    for page in order {
      check_count(
        check.read(
          @opfs.BufferSource::from_uint8_array(buffer),
          at=page.to_int64() * page_size.to_int64(),
        ),
        page_size,
      )
      for index in 0..<page_size {
        guard buffer[index] == page_value(page, index) else {
          raise invalid(
            "Page verification failed at page \{page}, byte \{index}",
          )
        }
      }
    }
  })
  {
    write_ms: end_write - start_write,
    read_ms: end_read - start_read,
    flush_ms: end_flush - end_write,
    close_ms: end_write_close - end_flush + end_read_close - end_read,
  }
}

///|
async fn run_async(
  file : @opfs.FileSystemFileHandle,
  order : Array[Int32],
  page_size : Int32,
) -> Timing raise @opfs.OpfsError {
  let (begin_io, end_write) = file.with_writable(stream => {
    let begin_io = clock_ms()
    for page in order {
      let bytes = FixedArray::makei(page_size, index => page_value(page, index))
      stream.write(
        Write(
          Buffer(@opfs.BufferSource::from_uint8_array(bytes)),
          position=Some(page.to_int64() * page_size.to_int64()),
        ),
      )
    }
    (begin_io, clock_ms())
  })
  let end_close = clock_ms()
  let start_read = clock_ms()
  for page in order {
    let bytes = file.read_range(
      page.to_int64() * page_size.to_int64(),
      page_size.to_int64(),
    )
    check_count(bytes.length().to_int64(), page_size)
  }
  let end_read = clock_ms()
  for page in order {
    let bytes = file.read_range(
      page.to_int64() * page_size.to_int64(),
      page_size.to_int64(),
    )
    guard bytes == Bytes::makei(page_size, index => page_value(page, index)) else {
      raise invalid("Page verification failed at page \{page}")
    }
  }
  {
    write_ms: end_write - begin_io,
    read_ms: end_read - start_read,
    close_ms: end_close - end_write,
    flush_ms: 0.0,
  }
}

///|
fn median(values : Array[Double]) -> Double {
  values.sort()
  values[values.length() / 2]
}

///|
fn throughput(ms : Double, total : Int32) -> Json {
  if ms > 0.0 {
    Json::number(total.to_double() * 1000.0 / 1048576.0 / ms)
  } else {
    Json::null()
  }
}

///|
async fn benchmark_case(
  directory : @opfs.FileSystemDirectoryHandle,
  order : Array[Int32],
  page : Int32,
  strategy : Strategy,
  random : Bool,
) -> Json raise @opfs.OpfsError {
  let name = "run-" + random_id()
  let file = directory.get_file_handle(name, create=true)
  let result = Ok(run_samples(file, order, page, strategy, random)) catch {
    err => Err(err)
  }
  directory.remove_entry(name)
  match result {
    Ok(value) => value
    Err(err) => raise err
  }
}

///|
async fn run_samples(
  file : @opfs.FileSystemFileHandle,
  order : Array[Int32],
  page : Int32,
  strategy : Strategy,
  random : Bool,
) -> Json raise @opfs.OpfsError {
  let samples = []
  for run in 0..<4 {
    let timing = match strategy {
      Async => run_async(file, order, page)
      Reuse => run_sync(file, order, page, true)
      Allocate => run_sync(file, order, page, false)
    }
    if run > 0 {
      samples.push(timing)
    }
  }
  let write_ms = median(samples.map(sample => sample.write_ms))
  let read_ms = median(samples.map(sample => sample.read_ms))
  let total = order.length() * page
  {
    "operationOrder": if random {
      "random"
    } else {
      "sequential"
    },
    "strategy": match strategy {
      Reuse => "sync / reuse"
      Allocate => "sync / allocate"
      Async => "async"
    },
    "writeMs": Json::number(write_ms),
    "readMs": Json::number(read_ms),
    "writeMiBs": throughput(write_ms, total),
    "readMiBs": throughput(read_ms, total),
    "flushMs": if strategy is Async {
      Json::null()
    } else {
      Json::number(median(samples.map(sample => sample.flush_ms)))
    },
    "closeMs": Json::number(median(samples.map(sample => sample.close_ms))),
  }
}

///|
async fn run_benchmark(
  total : Int32,
  page_size : Int32,
) -> Json raise @opfs.OpfsError {
  guard total > 0 &&
    total <= 64 * 1024 * 1024 &&
    (page_size == 4096 || page_size == 16384 || page_size == 65536) &&
    total % page_size == 0 else {
    raise invalid(
      "Benchmark requires whole 4, 16, or 64 KiB pages (maximum 64 MiB)",
    )
  }
  let directory = @opfs.get_directory().get_directory_handle(
    benchmark_directory,
    create=true,
  )
  let sync_supported = probe_worker()
  let results = []
  for random in [false, true] {
    let order = page_offsets(total / page_size, random)
    for strategy in [Reuse, Allocate, Async] {
      if sync_supported || strategy is Async {
        results.push(
          benchmark_case(directory, order, page_size, strategy, random),
        )
      }
    }
  }
  {
    "bytes": Json::number(total.to_double()),
    "pageBytes": Json::number(page_size.to_double()),
    "warmups": 1,
    "samples": 3,
    "syncSupported": Json::boolean(sync_supported),
    "cases": Json::array(results),
  }
}

///|
#export_name("benchmark")
pub fn benchmark(total : Int32, page_size : Int32) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    run_benchmark(total, page_size).stringify()
  })
}
