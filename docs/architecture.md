# 読み込みの仕組み

Pleasanter のサイト設定に JS/CSS を直接貼らず、マニフェスト方式で間接的に読み込みます。
機能の追加・削除は原則 `js/manifest_*.json` の編集だけで済み、Pleasanter 側の設定変更は不要です。

## 流れ

```
Pleasanter サイト設定（SitePackage の Scripts / Htmls）
 └─ ローダー読み込みスタブ（インライン・数行。<script src> を挿入するだけ）
     └─ js/loader_site.js（記録テーブル）/ js/loader_folders.js（フォルダ）
         ├─ URL から画面種別を判定  /items/{SiteId}/{action}（記録テーブルのみ）
         │    edit・new → Edit, calendar → Calendar,
         │    timeseries → TimeSeries, imagelib → ImageLib, それ以外 → Index
         ├─ manifest_site.json / manifest_folder.json を fetch
         └─ Js: All + 画面種別 の配列を <script> で順に挿入
            Css: All + 画面種別 の配列を <link> で挿入
```

## マニフェストの種類

| ファイル | 対象 | カテゴリ |
|---|---|---|
| `js/manifest_site.json` | 記録テーブル（ReferenceType: Results） | 画面種別ごと |
| `js/manifest_folder.json` | フォルダ（ReferenceType: Sites） | `All` のみ |

## 直接読み込みしている CSS

- `css/definition.css`（デザイントークン）
- `css/custom_common.css`

これらはマニフェストを通さず `<link>` で直接読みます。初期描画のちらつきを避けるための例外（commit 2523eba）なので、マニフェストへ戻さないでください。

## 新しいスクリプトを足すとき

1. `js/common/`（全画面共通）か `js/sites/`（画面依存）にファイルを置く
2. 該当マニフェストの適切なカテゴリにパスを文字列で追記する
3. スクリプトは読み込まれた瞬間に自分で動く前提で書き、画面依存の処理は自分でガードする
   （例: `holiday_setting.js` は URL とダッシュボードウィジェットの両方で判定）

## マニフェストに未登録のファイル

以下はどのマニフェストからも参照されていません。個別サイトへの手貼り用、またはテーマ差し替え用の予備なので、消さないでください。

- `js/common/`: `empty_grid_message.js`, `lock_save_during_upload.js`, `prevent_double_submit.js`, `scroll_to_top.js`
- `js/sites/`: `comment_color.js`, `get_record_data.js`, `message_output.js`, `scroll_to_error.js`（不具合のため無効化中。理由と再有効化の手順はファイル冒頭のコメント）
- `css/`: `custom_cherry.css`

## readonly_tenant（テナント画面）

- `loader_tenant.js` が jQuery → critical CSS → `theme-ready` の順で初期化し、`js/loader_folders.js` を読む。
- `loader_folders.js` は `manifest_folder.json` を読み、フォルダ画面と同じスクリプトをテナント画面にも適用する。
- `loader_folders.js` が公開する入口は 2 つ。`window.runTenantScripts()`（初回読み込み）と `window.reapplyFolderScripts()`（`pjax:complete` ごとの再適用。読み込み済みは飛ばし、失敗した分だけ再試行する）。
- 多重実行は `loader_tenant.js` の `__running` / `__pending` で防ぐ。
- スクリプトの挿入に `$.getScript` は使わない（`cache:false` により毎回キャッシュを外れるため）。`<script>` 要素を自前で挿入し、`async = false` で記載順を保つ。
- テナントの CSS は `tenant.css` が担当する。Pleasanter のテナント設定「スタイル」欄に直書きする運用のため、`css/` の相対パスは効かず、絶対 CDN URL で `@import` する（現在は `definition.css` と `custom_common.css`。実機確認済み: 2026-09-24）。
