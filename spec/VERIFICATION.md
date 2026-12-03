# OPFS v0.1.0 verification

Measured on 2026-12-03 JST with MoonBit 0.1.20261126, Playwright 1.65.2, and Node.js 26.14.0. The host ran Ubuntu 24.04 on an Intel Core i9-12900H with ext4 on NVMe.

## Tests

- `moon test --target js --deny-warn` passed 10 tests, including two seeded QuickCheck properties. Both README examples compiled and exited through their feature guards in Node.js. The browser fixtures exercised the corresponding I/O. The path seed is `0x0F50`, the numeric seed is `0x01F5`, and the browser reference model uses `0x0F5A2026` for 120 operations.
- Playwright passed 31 of 36 tests across Chromium, Firefox, and WebKit. Four skips reflect unavailable extension modes and one reflects the WebKit quota check. The Linux WebKit run used an isolated disk-backed profile and process-local copies of the missing Ubuntu runtime libraries. The browser started successfully after these adjustments.

| Engine | Version | Directory and async I/O | Worker sync, lock, and cancellation | ReadOnly and ReadWriteUnsafe | Actual write beyond 2 GiB | Demo at 360 px and reload |
| --- | --- | --- | --- | --- | --- | --- |
| Chromium | 159.0.8154.6 | Passed | Passed | Both passed | Passed and removed | Passed |
| Firefox | 159.0 | Passed | Passed | Both unsupported | Passed and removed | Passed |
| WebKit | 27.2 | Passed | Passed | Both unsupported | Skipped. Quota headroom was below 2.25 GiB. | Passed |

The large-write test used a disposable disk-backed profile after checking at least 3 GiB of host space and 2.25 GiB of browser quota headroom. It wrote at byte 2,147,483,653, checked the file size and a range across that offset, verified the whole-file read limit, and checked removal. Small-file EOF above 2 GiB passed in all three engines. The demo test covered a 1 MiB plus 3-byte upload, text and HEX views, keyboard refresh, positioned editing, reload digest verification, deletion, and the benchmark display.

VLMKit reported clean integrity and zero horizontal overflow over 320–1280 px. It found all 20 required labels. The generic interaction probe warned that refreshing an unchanged tree had no observable effect. The Playwright keyboard test verified the refresh by adding a file before pressing Enter.

`moon info`, `moon fmt`, the warning-denied JS check and release build, `moon package --list`, and `moon package` succeeded. The local Mooncakes ZIP passed an integrity check and all 10 MoonBit tests from an extracted copy.

## Benchmark

Each case used a Dedicated Worker, an 8 MiB file, 128 pages of 64 KiB, one warm-up, and three timed runs. The sequential and random cases used the same page contents and a fixed random permutation. Tests ran headless with one Playwright worker. Chromium and Firefox used ephemeral benchmark contexts and WebKit used a temporary on-disk context. Each run checked every byte after closing and reopening the file. Additional verified workloads used 256 KiB files with 4 KiB and 16 KiB pages in every engine.

The table shows medians. Write time includes page generation, and timed read and write loops exclude handle opening and verification. Sync close is the sum of writer and reader close times in each sample. Async close is the commit time. A zero indicates the duration rounded to zero at the available clock resolution.

| Engine | Order | Strategy | Write ms | Read ms | Write MiB/s | Read MiB/s | Flush ms | Close ms |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Chromium | sequential | sync / reuse | 57.00 | 26.70 | 140.35 | 299.63 | 0.00 | 0.10 |
| Chromium | sequential | sync / allocate | 66.10 | 25.90 | 121.03 | 308.88 | 0.00 | 0.10 |
| Chromium | sequential | async | 129.70 | 60.50 | 61.68 | 132.23 | — | 0.80 |
| Chromium | random | sync / reuse | 56.90 | 21.10 | 140.60 | 379.15 | 0.00 | 0.00 |
| Chromium | random | sync / allocate | 51.30 | 24.00 | 155.95 | 333.33 | 0.00 | 0.20 |
| Chromium | random | async | 122.30 | 51.10 | 65.41 | 156.56 | — | 1.10 |
| Firefox | sequential | sync / reuse | 24.00 | 4.00 | 333.33 | 2000.00 | 4.00 | 8.00 |
| Firefox | sequential | sync / allocate | 28.00 | 6.00 | 285.71 | 1333.33 | 5.00 | 5.00 |
| Firefox | sequential | async | 106.00 | 63.00 | 75.47 | 126.98 | — | 13.00 |
| Firefox | random | sync / reuse | 22.00 | 3.00 | 363.64 | 2666.67 | 4.00 | 7.00 |
| Firefox | random | sync / allocate | 31.00 | 5.00 | 258.06 | 1600.00 | 4.00 | 8.00 |
| Firefox | random | async | 103.00 | 61.00 | 77.67 | 131.15 | — | 11.00 |
| WebKit | sequential | sync / reuse | 9.00 | 1.00 | 888.89 | 8000.00 | 4.00 | 0.00 |
| WebKit | sequential | sync / allocate | 10.00 | 2.00 | 800.00 | 4000.00 | 4.00 | 1.00 |
| WebKit | sequential | async | 47.00 | 83.00 | 170.21 | 96.39 | — | 5.00 |
| WebKit | random | sync / reuse | 8.00 | 1.00 | 1000.00 | 8000.00 | 5.00 | 1.00 |
| WebKit | random | sync / allocate | 11.00 | 2.00 | 727.27 | 4000.00 | 4.00 | 1.00 |
| WebKit | random | async | 51.00 | 78.00 | 156.86 | 102.56 | — | 7.00 |

Run `npm run bench` to reproduce the measurements and generate per-engine JSON in the Playwright results.
