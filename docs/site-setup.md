# Pleasanter 側の設定（サイトパッケージテンプレート）

`記録テーブル_テンプレート.json` と `フォルダ_テンプレート.json` は Pleasanter のサイトパッケージのエクスポートです。
どちらも `sample/site-sample/` 配下などに置くローカル作業ファイルで、リポジトリには含めません（全行 CRLF、BOM なし）。
記録テーブル側はエクスポート日時つきのファイル名の場合があります。

## 中身の役割

| 項目 | 中身 |
|---|---|
| `Sites[0].SiteSettings.Scripts[].Body` | `loader_site.js` / `loader_folders.js` を読むだけの薄いスタブ。本体は git 管理下 |
| `Sites[0].SiteSettings.Htmls[].Body` | `<link>` と CSS ローダー・環境設定のインライン `<script>`。テンプレート内に直書き |
| `Styles[]` | 「各サイト個別変更箇所」用の枠（アナウンス、列幅、コメント欄の背景色など） |

`記録テーブル_テンプレート.json` の `Styles[0].Body` には、アナウンス・一覧画面の列幅・コメント欄の背景色・更新履歴の非表示・読取専用画面のコードがあります。
多くはコメントアウトしたサンプルで、有効なのはコメント欄の背景色・更新履歴の非表示・読取専用文言の非表示の 3 件です。
コメント欄の `#E7F1FF` / `#AFCBFF` は各サイトで変える箇所のため、デザイントークンを通さない例外として許容しています。

## 注意点

- `Body` は改行が `\n` エスケープされた 1 行の巨大な文字列です。編集後は必ず JSON パースを通して確認してください。
- エクスポートし直すと SiteId が変わります。SiteId をスクリプトに直書きしないでください。
  `js/site_ids.json` に環境別で持たせ、スクリプトでは `siteIds[window.__pleasanterEnv]` で引きます（`holiday_setting.js` が参照実装）。

## テンプレート側で設定する値

- `window.__pleasanterEnv = "dev" | "prod"`: 環境の切り替え（コメントアウトで切り替える運用）
- `window.__pleasanterCustomIconMap`: サイト固有アイコン。`js/common/icon.js` の `ICON_DEFS` にマージされます。

## CDN のブランチ名（本番に影響）

CDN の URL には `@main` がハードコードされています。ブランチを変える、または `main` にマージするときは、以下を同時に書き換えないと本番が壊れます。

- 両テンプレートの Htmls インライン `<script>` 内 `window.__pleasanterCdnBase`（本体）
- `js/loader_site.js`、`js/loader_folders.js`、`js/sites/holiday_setting.js` のフォールバック値
- 両テンプレートの Scripts スタブ内のフォールバック値
- `readonly_tenant/tenant.css` の `@import` の絶対 URL（CSS からは `__pleasanterCdnBase` を参照できないため手動で書き換える）

jsDelivr はブランチ指定でもキャッシュするため、反映確認時はキャッシュの遅延を考慮してください。
