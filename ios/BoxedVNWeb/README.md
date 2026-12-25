# BoxedVN Web for iPad — 26R2 試作

既存のネイティブ版BoxedVNとは別アプリです。iPad内のWKWebViewでBoxedWine 26R2 ST Wasm JIT版とWineを実行します。 実機で観測したWebKitのメモリ増加を抑えるため、1回の起動中に新しくJITへ渡すWasmコードを96 MiBまでに抑えます。上限後も既に変換したコードは使い、未変換の箇所はインタープリターで実行します。96 MiBはプロセス全体の上限ではありません。Mac側でサーバーを起動する必要はありません。

## Xcodeから試す

1. `BoxedVNWeb.xcodeproj` を開く。
2. `BoxedVNWeb` ターゲットの **Signing & Capabilities** で自分のTeamを選び、実行先をiPadにしてRun。Bundle IDは `net.kikuchy.boxedvn.webpilot`。通常版BoxedVNとは別IDです。
3. 起動するとSAIが開きます。試用版では、SAI自身のライセンス案内で「OK」を押してください。試用版の制限は解除していません。
4. 右下の **D:** で「ファイルからフォルダを選ぶ」→「このiPad内」または「iCloud Drive」から**空の試験用フォルダ**を選択。SAIを再起動して選んだフォルダを `D:\` に割り当てます。フォルダを切り替える前に現在の作業を保存してください。

D:の読み書きはiPadOSのファイル選択権限に基づきます。Windows側はBoxedWineの仮想ドライブを使い、変更は選択先へ反映します。iCloud Drive内なら、その後の同期はiPadOSが担当します。右下のD:メニューから書き込みの反映を確認できます。OS側のアップロード完了を示すものではありません。Windows側と「ファイル」側で同じファイルを変更した場合や書き込みに失敗した場合は、反映を確認できるまでフォルダ切り替えを止めます。SAIを閉じず、必要なら別名でも保存して、反映先を「ファイル」で確認してください。

試作の目安は、選んだフォルダの配下に合計500項目・256 MB以内、1ファイル192 MB以内です。ファイルの読み書きや削除が反映されるので、既存の作品フォルダは試験に使わないでください。SAIのライセンスファイルや既存の作品はこのプロジェクトでは配布していません。試用版SAI自体の保存は制限されるため、Windowsの機能試験と区別します。

## 別のMacでランタイムを配置する

ランタイムとSAIのバイナリはGitに含めません。既存の私用パイロットを使えるMacでは、Xcodeの実行前に一度 `Scripts/stage-pilot.sh <パイロット素材ディレクトリ> <修正したBoxedWineのBuild/Jitディレクトリ>` を実行してください。第2引数には、下記の手順でファイル上書き修正を適用し、再ビルドした `boxedwine.js` と `boxedwine.wasm` の組を指定します。準備には32ビットMinGWとPython 3が必要です。パイロットの素材名はスクリプトの冒頭、Wasm版の再ビルド方法はリポジトリの `tools/boxedwine26r2/README.md` を参照してください。D: の版チェックに対応するため、既存の環境でもこの変更を取得した後は同じ素材で一度ステージし直してください。Xcodeプロジェクト本体は生成済みです。設定を変えた場合だけ `xcodegen generate` で再生成できます。

## テスト

- `python3 Tests/bound-web-jit.test.py`: JITの上限到達後に既存のインタープリター移行経路へ入ることを確認。
- `node Tests/filename.test.cjs`: BoxedWineの内部エスケープと実ファイル名の往復。
- `bash Tests/drive-revision.test.sh`（Mac）: 使い捨てのフォルダで、書き込み中の外部更新・新規作成、分割読み込み中の差し替え、通常の保存を確認。
- `node Tests/drive-flush.test.cjs`: 配置済みのFSFSで同時更新・書き込み失敗・再試行を再現。
- Xcodeの `ViewportUITests`: iPadシミュレーターでPortrait→Landscape→PortraitのSAIウィンドウ実寸をチェック。
- iPadシミュレーターで `--drive-self-test` 起動: 試験用フォルダに対するWindowsのUnicodeファイル読み取り、一時ファイルの上書きリネーム、再オープン。個人のフォルダには触れません。

## 解像度を変えずに差分描画を試す

`BoxedVNWeb` スキームでは、Xcodeで **Run** すると差分更新を試せます。従来の全画面更新と比較するには、**Edit Scheme → Run → Arguments Passed On Launch** で `--partial-screen-updates` のチェックを外してください。XcodeのRunを使わずにホーム画面から起動する場合、差分更新は有効になりません。比較版はWebKitに渡す更新範囲だけを変えます。表示解像度、色、入力経路、Wineは共通です。

`node Tests/partial-screen-updates.test.cjs` で、更新範囲、フレームの最終画素、サイズ変更時の全画面更新とフォールバックを確認できます。iPad実機で描画ラグが減るかは未確認です。
