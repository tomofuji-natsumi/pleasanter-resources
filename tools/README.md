# tools/

開発用スクリプトを役割別に分けたフォルダ。実行はプロジェクトのルートで行う。

| フォルダ | 役割 | 中身 |
|---|---|---|
| `dev/` | 開発サーバー起動・Electron 化 | `dev-open.bat`（サーバー起動からブラウザ表示まで）、`electron-build.bat`（HTML/JS 版のみ。`run` / `pack`）、`serve-screens.py`（`source/` と `styles/` だけを 127.0.0.1 で配信する画面確認用。ドット始まりと `.env` 系は返さない） |
| `test/` | テスト結果の整形・ログの絞り込み | `run-filtered.bat`（全文は `.claude-cache\last-run.log`、コンソールはエラー行だけ）、`make-test-report.ps1`・`narrow-node-test.cjs`（`run-tests.bat` から呼ばれる） |
| `structure/` | 構造解析（graphify / repo-map） | `structure-snapshot.ps1`（変更判定・`-Write` でスナップショット更新・`-Exclude` で除外を追加）、`structure-graph.mjs`（graph.json の機械的部分）、`structure-validate.ps1`（graph.json の整合チェック） |
| `maintenance/` | 点検・整理 | `check-todo.mjs`（複製ページの置き換え漏れ） |

使用例:

```powershell
tools\dev\dev-open.bat
python -I -B tools/dev/serve-screens.py
tools\test\run-filtered.bat npm test
node tools/maintenance/check-todo.mjs index.html
```

`styles/layouts/common-layout/dev-open-demo.bat` は共通レイアウトの見本専用で、このフォルダにはない。
`tools/test/run-filtered.bat` は hook（`guard-workdir-scope.ps1`）が自動で経由させるため、移動するときは hook の参照も合わせて直す。
