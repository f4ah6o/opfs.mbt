# `f4ah6o/opfs` v0.1.0 実装計画

この文書は初版の実装計画です。現在の公開 API は [README](../README.mbt.md) と [設計書](DESIGN.md) を参照してください。
## 方針

`f4ah6o/opfs` を MoonBit の JS 専用パッケージとして実装する。ブラウザ標準に沿ったハンドル API、ディレクトリを起点とするパス API、Dedicated Worker 向け同期 I/O を提供する。最初に `spec/PLAN.md` を更新し、ライブラリ、実ブラウザ検証、ページストレージ、ベンチマーク、静的デモまで進める。ライブラリの依存は MoonBit 標準ライブラリに限る。

現行の `moon 0.1.20261126` は `moon.mod.json` を受け付けないため、メタデータを `moon.mod` に移行する。パッケージ名、`src` を起点とする構成、Apache-2.0、初版 `0.1.0` を引き継ぎ、リポジトリ URL、説明、キーワード、JS ターゲットを設定する。サンプルの `fib`、`sum`、関連テスト、サンプル CLI を取り除き、ツールチェーンのピンを揃える。調査時のコンパイルプローブでは、標準の `js_async` による Promise 待機、JS 例外の取得、`Uint8Array` の共有、`2^53−1` の数値往復、遅延取得後のキャンセル時クリーンアップを確認した。 [MoonBit FFI](https://docs.moonbitlang.com/en/latest/language/ffi.html) · [MoonBit async](https://docs.moonbitlang.com/en/stable/language/async-experimental.html)

## 公開 API と動作

- **環境とストレージ**。`has_opfs_api`、`has_sync_access_api` は API の露出を示し、`get_root` と `FileHandle::open_sync_access` の成功を実際の利用可否とする。`estimate_storage` は使用量とクォータを個別の `Int64?` で返す。`persisted` と `request_persistence` は `Bool` を返し、要求への `false`、API の欠如、呼び出しの失敗を区別する。 [Storage Standard](https://storage.spec.whatwg.org/#storagemanager)
- **ハンドル**。opaque な `DirectoryHandle`、`FileHandle`、`WritableFileStream`、`SyncAccessHandle` を公開する。ディレクトリには名前単位の取得・作成・削除、再帰削除、`list_entries`、`resolve`、`is_same_entry` を提供する。`Entry` はファイルとディレクトリの型付きハンドルを保持する。`resolve` は対象が同一なら空のセグメント列、配下にない場合は `None` を返す。
- **非同期 I/O**。`FileHandle` に `info`、`read`、`read_range`、`write`、`write_at`、`truncate`、`create_writable` を提供する。`read_range` は `Blob.slice` で必要範囲だけを読み、EOF では空または短い `Bytes` を返す。`write` は全置換とし、`write_at` は `keep_existing_data` の明示指定を必須とする。ストリームは `write`、位置指定書き込み、`seek`、`truncate`、`close`、`abort` を提供する。`with_writable` はコールバック成功時に `close` で確定し、確定開始前のエラーやキャンセル時には `abort` する。操作中の同じストリームへの呼び出しは `InvalidState`、終了後は `Closed` を返す。 [File System Standard](https://fs.spec.whatwg.org/#api-filesystemwritablefilestream)
- **同期 I/O**。`SyncAccessHandle` に `read`、`write`、`write_from`、`get_size`、`truncate`、`flush`、`close` を提供する。読み込み先と再利用する書き込み元には `FixedArray[Byte]`、不変の書き込み元には `Bytes` を使う。部分バッファーは `subarray` ビューで渡し、実際の転送数を `Int` で返す。`close` は冪等とし、その後の I/O は `Closed` とする。`with_sync_access` はスコープ終了時に閉じる。`flush` は呼び出し側が明示する。
- **同期アクセスモード**。既定の `ReadWrite` は標準の引数なし呼び出しを使う。`ReadOnly` と `ReadWriteUnsafe` はブラウザ拡張として公開し、ネイティブの `mode` 属性の存在と取得したハンドルのモードを検証する。確認できない場合は取得済みハンドルを閉じて `NotSupported` を返す。`ReadOnly` の書き込み・サイズ変更・`flush` は `PermissionDenied` とする。メインスレッドからの同期オープンは `NotSupported`、既定モードのロック競合は `LockConflict` とする。 [Chromium の IDL](https://github.com/chromium/chromium/blob/main/third_party/blink/renderer/modules/file_system_access/file_system_sync_access_handle.idl) · [ブラウザ互換性データ](https://github.com/mdn/browser-compat-data/blob/main/api/FileSystemFileHandle.json)
- **パス API**。`DirectoryHandle` に `exists`、`stat`、`mkdir`、`mkdir_all`、`open_file`、`read_file`、`write_file`、`read_dir`、`remove_file`、`remove_dir`、`remove_all` を追加する。`a/b` と `/a/b` はどちらも受け手ディレクトリが起点。`/` と `.` はそのルートとし、空文字は拒否する。連続する `/` はまとめ、`.` は除き、`..` は直前の要素を取り消す。ルートを越える `..`、バックスラッシュ、NUL、不正な UTF-16 は `InvalidPath`。末尾の `/`、`.`、`..` はディレクトリ指定として扱い、正規化後のルートの削除を拒否する。`mkdir` は親の存在を要求し、`mkdir_all` は不足する親を作る。`exists` と `remove_all` は `NotFound` のみを吸収する。型を確認してから名前で削除する操作には、同時変更に対する排他性がないことを文書化する。

## 数値・エラー・リソース管理

- サイズとオフセットは `Int64` とし、`0..2^53−1` と範囲の終端を加算前に検査してから JS `Number` に変換する。更新日時は符号付きの Unix ミリ秒とする。ブラウザからの値も有限性・整数性・精度・転送数の上限を検査する。全読み込みがバッファー表現の上限を超える場合は型付きエラーを返し、範囲読み込みを案内する。
- `OpfsError` は指定された分類と元の JS エラー名・メッセージを保持する。`NoModificationAllowedError` は標準がロック取得の失敗を定義する呼び出しで `LockConflict` とし、読み取り専用違反と区別する。`InvalidModificationError` は `InvalidState`、認識できない名前は `Unknown` とする。FFI はブラウザ呼び出し、例外値の取り出し、ビュー生成に絞り、分類・入力検証・リソース状態は MoonBit で管理する。
- OPFS の Promise は決着まで待つ。待機中にキャンセルされた取得は、返ってきたストリームの `abort` または同期ハンドルの `close` を済ませてからキャンセルを伝播する。確定開始後は `close` の結果を待ち、同期書き込みは完了済みの変更が残り得ることを文書化する。ブラウザ内部でのコピー、クォータ、オリジン単位の削除、永続化要求の拒否、`flush` の保証範囲を README と設計書に記載する。

## 検証・デモ・仕上げ

- **Unit Test と PBT**。`moon test --target js --deny-warn` でパスの正規化と解決、エラーマッピング、バッファー境界、`2^31`・`2^53−1`、数値往復と加算オーバーフローを検証する。PBT は core の QuickCheck を使い、失敗時に再現できるシードを記録する。
- **実ブラウザ**。Playwright の Chromium、Firefox、WebKit で公開 API を呼び、作成・一覧・削除、バイナリ、範囲 I/O、リロード後の永続性、`close` と `abort`、Worker 内同期 I/O、ロック、拡張モード、キャンセル後の再取得を検証する。シード付きの読み書き・切り詰め操作列をメモリ上の参照モデルと比較する。`2^31` 超は小容量ファイルの EOF 読み込みでも検証し、実際にその位置へ書く試験はクォータと空き容量を確認してエンジンごとに実行・削除する。未対応、容量不足、環境起動の失敗、アサーション失敗を区別して報告する。
- **ページストレージとベンチマーク**。Dedicated Worker のサンプルで 4、16、64 KiB ページを再利用バッファーでランダムに読み書きし、`flush`・`close`・再オープン後にバイト単位で照合する。既定 8 MiB／64 KiB、ウォームアップ後 3 回で、順次・ランダムの読み書き、同期バッファーの再利用と毎回確保、非同期と同期を比較する。ブラウザの版、測定条件、中央値、スループット、`close`／`flush` の時間を記録する。
- **静的デモ**。オリジン内の専用ディレクトリで、対応状況、ツリー、アップロード、作成・削除、テキストと HEX 表示、オフセット指定の読み書き、使用量・クォータ、ベンチマーク、リロード後の内容照合を提供する。MoonBit の公開 API がストレージ操作を担当し、JS は DOM と Worker 通信を担当する。アップロードは 1 MiB ごと、プレビューは最大 64 KiB とする。`npm run build:demo` で相対 URL の静的成果物を生成し、サブパス配信と狭い画面での操作を検証する。
- **公開準備**。README の利用例をコンパイルし、対応する操作を実ブラウザでも確かめる。DuckDB 側の残作業は Worker 内のストレージ接続、ロック戦略、WASM バッファー境界の検証として記録する。`moon info`、`moon fmt`、`moon check --target js --deny-warn`、`moon build --target js --release --deny-warn`、`moon package --list` とローカルパッケージ生成を確認する。最終報告には公開 API、変更ファイル、テスト結果、エンジン別対応、実測値、既知の制約、Mooncakes 準備状況、`git diff` と `git status` を含める。既存の未追跡 `.agents/` は保全し、コミット・プッシュ・公開は別途承認の範囲とする。

Plan Mode で実施済みなのは調査と独立したコンパイルプローブまで。リポジトリの実装変更、実ブラウザ統合テスト、ベンチマークは未実施。
