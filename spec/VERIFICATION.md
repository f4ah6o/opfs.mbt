# WHATWG File System API migration verification

Measured on 2026-12-03 JST with MoonBit 0.1.20261126, Playwright 1.65.2, and Node.js 26.14.0 on Ubuntu 24.04. The Linux WebKit run used disposable disk-backed profiles and an isolated Playwright browser directory containing the Ubuntu runtime libraries required by WebKit.

## Results

- `moon info` and `moon fmt` completed. The regenerated interface exposes native File System, File, Blob, and stream types. The old handle, path, and whole-file convenience APIs have been removed from the public interface.
- `moon check --target js --deny-warn`, `moon test --target js --deny-warn`, and `moon build --target js --release --deny-warn` passed. MoonBit ran 11 tests, including README examples, seeded numeric and demo path properties, and deterministic checks for incremental iteration and a child disappearing during `clear()`.
- Playwright passed 43 of 48 tests in both full runs. The five skips were four unavailable extension-mode cases and one quota-limited large-write case.

| Engine | Version | Passed / skipped | Native `remove()` | `ReadOnly` and `ReadWriteUnsafe` | Write beyond 2 GiB |
| --- | --- | --- | --- | --- | --- |
| Chromium | 159.0.8154.6 | 16 / 0 | Removed a nested directory recursively | Both passed | Passed and removed |
| Firefox | 159.0 | 14 / 2 | Returned `NotSupported` | Both unsupported | Passed and removed |
| WebKit | 27.2 | 13 / 3 | Returned `NotSupported` | Both unsupported | Skipped due to quota |

All three engines passed the following checks.

- Directory lookup, native name validation, identity, incremental iteration, and `clear()` on a disposable root that remained usable afterward. The extension test also hid the native `remove` method to exercise the unavailable branch.
- File and directory handles retained their identity after `structuredClone`, Dedicated Worker `postMessage`, and an IndexedDB write and read.
- Native File metadata, Blob slicing, buffer reads, and consumption of a native readable stream. Writable stream tests covered staged commit, abort, overlapping writes, writer lock and release, buffer/text/Blob input, and positioned write, seek, and truncate commands.
- Dedicated Worker sync access with contiguous implicit offsets, mixed implicit and explicit offsets, short reads into a DataView, an ArrayBuffer write, cursor clamping after shrink, cursor retention after growth, and lock conflict. Cancellation tests exercised late writable and sync acquisition, disposal before cancellation returned, and successful reacquisition. [WHATWG File System Standard](https://fs.spec.whatwg.org/)
- Demo upload, range preview, edit, reload, keyboard refresh, deletion, and the benchmark display at 360 px. The separate benchmark test verified page bytes for all three page sizes. VLMKit integrity reported zero findings at 375, 768, and 1280 px.

The WebKit sync lock-conflict test passed. The binding recognizes WebKit’s default `InvalidStateError` during acquisition as `LockConflict` and preserves the native error name. WebKit had less than 2.25 GiB of reported OPFS quota headroom, so the disposable large-write check skipped before writing. Chromium and Firefox wrote at byte 2,147,483,653, checked the file size and a range across that offset, and verified deletion. All engines passed a small-file EOF read beyond 2 GiB.

The demo path property used seed `0x0F50`, the numeric property used `0x01F5`, and the 120-operation browser reference model used `0x0F5A2026`.

## Benchmark

Each case used a Dedicated Worker, an 8 MiB file, 128 pages of 64 KiB, one warm-up, and three timed runs. The sequential and random cases used the same page contents and a fixed random permutation. Tests ran headless with one Playwright worker. Each case checked every byte after reopening the file. Additional verified workloads used 256 KiB files with 4 KiB and 16 KiB pages.

The table shows medians from the first full run. Write time includes page generation. The timed loops exclude handle opening and verification. Sync close sums writer and reader close times, and async close measures commit. A zero indicates that the timer reported zero at its available resolution.

| Engine | Order | Strategy | Write ms | Read ms | Write MiB/s | Read MiB/s | Flush ms | Close ms |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chromium | sequential | sync / reuse | 50.00 | 15.80 | 160.00 | 506.33 | 0.00 | 0.00 |
| Chromium | sequential | sync / allocate | 48.00 | 17.80 | 166.67 | 449.44 | 0.00 | 0.10 |
| Chromium | sequential | async | 67.90 | 35.60 | 117.82 | 224.72 | — | 1.00 |
| Chromium | random | sync / reuse | 52.20 | 15.50 | 153.26 | 516.13 | 0.00 | 0.20 |
| Chromium | random | sync / allocate | 49.70 | 16.70 | 160.97 | 479.04 | 0.00 | 0.10 |
| Chromium | random | async | 68.90 | 40.60 | 116.11 | 197.04 | — | 1.00 |
| Firefox | sequential | sync / reuse | 19.00 | 3.00 | 421.05 | 2666.67 | 4.00 | 6.00 |
| Firefox | sequential | sync / allocate | 29.00 | 5.00 | 275.86 | 1600.00 | 5.00 | 5.00 |
| Firefox | sequential | async | 69.00 | 48.00 | 115.94 | 166.67 | — | 9.00 |
| Firefox | random | sync / reuse | 17.00 | 3.00 | 470.59 | 2666.67 | 4.00 | 7.00 |
| Firefox | random | sync / allocate | 18.00 | 4.00 | 444.44 | 2000.00 | 5.00 | 6.00 |
| Firefox | random | async | 80.00 | 54.00 | 100.00 | 148.15 | — | 10.00 |
| WebKit | sequential | sync / reuse | 9.00 | 1.00 | 888.89 | 8000.00 | 4.00 | 1.00 |
| WebKit | sequential | sync / allocate | 11.00 | 1.00 | 727.27 | 8000.00 | 5.00 | 1.00 |
| WebKit | sequential | async | 40.00 | 53.00 | 200.00 | 150.94 | — | 3.00 |
| WebKit | random | sync / reuse | 9.00 | 0.00 | 888.89 | — | 4.00 | 2.00 |
| WebKit | random | sync / allocate | 10.00 | 1.00 | 800.00 | 8000.00 | 5.00 | 0.00 |
| WebKit | random | async | 36.00 | 53.00 | 222.22 | 150.94 | — | 3.00 |

Run `npm run bench` to generate per-engine JSON in the Playwright results.
