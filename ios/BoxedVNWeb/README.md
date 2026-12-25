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

## 実機で鉛筆描画の遅れを計測する

1. Xcodeで **BoxedVNWeb-Metrics** を選び、iPadを実行先にして Run。通常の **BoxedVNWeb** は計測なしで従来どおり動きます。
2. 新規の白いキャンバスに黒い鉛筆（太さ3〜5程度）で1〜3秒の線を引きます。指とApple Pencilは分け、線を数本ずつ引きます。離すと下の表示に結果が出ます。Xcodeのコンソールでは `BVNINK` の行だけで比較できます。個別の座標や選んだフォルダの名前はログに出しません。
3. まずD:未接続で、**Edit Scheme → Run → Arguments** の `--partial-screen-updates` をオン／オフにして同じ条件で比較します。次に必要であれば、空の試験用フォルダをD:に割り当て、10秒以上の間に複数の線を引いて「D:」の重なりを確認します。描画の手ぶれ補正・ブラシ・ウィンドウサイズを揃えます。

- **入力待ち**はWebKitのイベント時刻からJavaScriptが受け取るまで、**Wasm呼出**は入力を渡す関数の実行時間です。Windows側がその入力を読み出す時刻ではありません。
- **入力→線の画素**は、入力位置の近くに黒い画素が現れ、指を離した後も残る場合だけ集計します。白地・黒い線で検出点数も確認してください。画面の発光までの時間や、何も検出できなかったときの遅れは示しません。
- **色変換**は全画面のRGBA変換、**提示JS**はCanvasへの描画処理、**Canvas MiB**はAPIに渡した描画範囲をRGBA容量で換算した目安です。Boxedwine内のデスクトップ合成時間やGPU実転送量、実際の表示FPSではありません。
- **D:** は重なった外部変更確認の時間と、フォルダ一覧の呼び出しを示します。iCloud同期の完了や、周期的な確認がラグの原因であることを単独では示しません。

### Wineへの入力待ちと画面合成を分ける

26R2のクリーンなチェックアウトに `BOXEDWINE_WEB_INK_PHASES=1 bash tools/boxedwine26r2/apply.sh <Boxedwine>` を実行し、Emscripten 5.0.7 で `make jit`。`Scripts/stage-pilot.sh` でこのビルドを選び、Metricsスキームから起動します。標準のビルドでは以下の項目は「—」になります。

- **X11待ち**は、Boxedwineが指の移動イベントを作ってからWine側が取り出すまでです。相対移動のイベントは待ち時間だけ集計します。
- **入力→X11／X11→線**は、入力位置・時刻とWineが取り出したイベントが一意に対応し、実際に線が残った点だけを分けて集計します。後者には、Windowsの入力処理、SAIの描画、Boxedwineへの受け渡しやフレーム待ちが含まれます。SAI内部のCPU時間ではありません。
- **画面合成**は、BoxedwineがX11デスクトップを消去し、ウィンドウを順番に合成する区間です。その後に行うRGBA変換やCanvasへの受け渡しは含みません。
- まず指で計測します。Apple PencilのWinTabパケット消費時刻と、メニューやダイアログ固有の表示時間はこの計測の対象外です。

色変換の数値が「—」なら、以前の生成済みエンジン素材を使用しています。READMEの手順どおりに元の素材で `Scripts/stage-pilot.sh` を実行してください。

`node Tests/measure-ink.test.cjs` と `python3 Tests/instrument-ink.test.py` で計測と色変換フックを検証できます。

### Wineの描画出力とゲスト実行を詳しく見る

同じ手順で `BOXEDWINE_WEB_INK_DETAILS=1` を使うと、指入力の分離計測に加え、X11の描画面で確認した線の画素と、ゲストプロセス別の実行を計れます。画素・座標・プロセスのパスは送信せず、時刻と件数のみを記録します。

- `x11ReadToOutput` は、対応する入力をX11から取り出してから、線がX11の描画面で観測されるまで。Wineが出力を決める前の待ちとSAI側の処理は、まだこの区間に共存します。
- `x11OutputToInk` は、X11の描画面で線を確認してから、提示する画素に線が現れるまで。画面を隠したり細かく分割されたウィンドウでは対応する点が取れない場合があります。
- `cpuSlices` の実行時間は、SAIを動かすプロセス（Wine DLLを含む）、wineserver、その他のゲストの順です。Boxedwineで各ゲストスレッドを実行した区間の経過時間であり、SAIの筆処理だけのCPU時間ではありません。計測区間の境界をまたぐ実行は除外します。長いXcodeログは直後の `BVNINK+` 行が続きです。
