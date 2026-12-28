# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 参照資料（該当する作業のときに読む）

| 内容 | ファイル |
|---|---|
| Pleasanter の概要・用語・作業前提 | [.claude/docs/pleasanter-overview.md](.claude/docs/pleasanter-overview.md) |
| 全体像・所在・規約を調べる順序 | `.claude/docs/context-lookup.md` |
| 読み込みの仕組み・`readonly_tenant/` | [docs/architecture.md](docs/architecture.md) |
| サイトパッケージテンプレートの編集 | [docs/site-setup.md](docs/site-setup.md) |
| CSS の構成・色 | [docs/css-guide.md](docs/css-guide.md) |
| 検証・生成ツール | [docs/tools.md](docs/tools.md) |

## リポジトリの性格

Pleasanter のカスタマイズ資産置き場。ビルド・テスト・パッケージマネージャは無い。
**CDN から直接配信される素材** であり、`git push` した瞬間が「デプロイ」になる。

- リモート: `https://github.com/tomofuji-natsumi/pleasanter-resources`
- 配信元1: `https://cdn.jsdelivr.net/gh/tomofuji-natsumi/pleasanter-resources@main/...`（サイトパッケージ側。マニフェストとスクリプトもここ）
- 配信元2: `https://tomofuji-natsumi.github.io/pleasanter-resources/...`（`js/loader_folders.js`、`readonly_tenant/loader_tenant.js`）

**このリポジトリは公開されている。** `sample/site-sample/`（サイトの実出力）・`gitignore/`（社内メモ）は
`.gitignore` の除外を外さないこと。

**⚠️ CDN URL にブランチ名 `@main` がハードコードされている。**
ブランチを変える／`main` にマージする際は、以下を同時に書き換えないと本番が壊れる:

- 両テンプレートの Htmls インライン `<script>` 内 `window.__pleasanterCdnBase` の定義（本体）
- `js/loader_site.js`・`js/loader_folders.js`・`js/sites/holiday_setting.js` のフォールバック値
- 両テンプレートの Scripts スタブ内のフォールバック値
- `readonly_tenant/tenant.css` の `@import` 絶対URL

jsdelivr はブランチ指定でもキャッシュする。即時反映は push 後に `tools/purge_jsdelivr.py`。

## 検証

ローカルで確認できるのは構文だけで、動作は Pleasanter 実機で確認する。`node` は未導入の前提。

```bash
python tools/check_js_syntax.py
```

```bash
python tools/check_manifest.py
```

`manifest_*.json` を編集したら `check_manifest.py` を必ず実行する（キーのタイポは JSON としては正しく、読み込まれないまま気づけない）。

## 読み込みの仕組み

サイト設定のスタブ → `js/loader_site.js`（記録テーブル）/ `js/loader_folders.js`（フォルダ）
→ `js/manifest_site.json` / `js/manifest_folder.json` の `All`＋画面種別を読み込む。

- 機能の追加・削除は原則マニフェストの編集だけで完結する。
- スクリプトは `js/common/`（全画面共通）か `js/sites/`（画面依存）に置き、マニフェストにパスを追記する。読み込まれた瞬間に自分で動き、画面依存の処理は自身でガードする。
- `css/definition.css` と `css/custom_common.css` はマニフェストを経由せず `<link>` で直接読む（ちらつき防止）。マニフェストへ戻さない。
- マニフェスト未登録のファイルは予備。**消さないこと**（一覧は `docs/architecture.md`）。

## サイトパッケージテンプレート（git 管理外）

- `記録テーブル_テンプレート.json` / `フォルダ_テンプレート.json` は**リポジトリに含めない**。
- `Body` は 1 行の巨大文字列。編集後は必ず JSON パースを通して確認する。
- **SiteId をスクリプトに直書きしない。** `js/site_ids.json` に環境別で持たせ、`siteIds[window.__pleasanterEnv]` で引く（参照実装: `holiday_setting.js`）。

## CSS

- `css/custom_common.css` / `css/custom_cherry.css` は**自動生成物（直接編集禁止）**。`css/common/*.css` を編集したら `python tools/build_css_common.py` を実行する。
- 色は `css/definition.css` で定義し、各 CSS は変数参照か `color-mix()` / `oklch(from ...)` で導出する。原色（`#fff` / `#000` 等）は使わない（影・オーバーレイの `rgba()` は可）。
- ステータス色は `css/status振り分け.md` の対応表に従う。
- セレクタは Pleasanter 標準 DOM に当たるため、グローバルセレクタは必ずスコープを絞る。

## コーディング規約

- コメントは日本語。ファイル先頭に `// ===` 囲みで「何を・なぜ・どの DOM を根拠に」を書く。Pleasanter 内部仕様（DOM 構造、Ajax URL、`data-*`）への依存は根拠と実機確認の有無を明記し、未検証の前提は `⚠️` を付ける。
- jQuery 前提。**必ず IIFE + `"use strict"` で包む。** スクリプトは pjax 遷移のたびに再評価され得るため、トップレベルの `const`/`let`/関数宣言は `SyntaxError: already been declared` でファイル全体を停止させる。
- `escapeHtml` のような汎用名をグローバルに置かない（`js/common/utils.js` の `window.escapeHtml` を使う）。ユーザー入力由来の文字列を HTML に差し込む箇所は必ず通す。
- **pjax 対応が必須。** `$(document).on("pjax:complete", ...)` か `MutationObserver`（debounce 付き）で再適用し、多重登録は `window.once(name, fn)` で防ぐ。
- MutationObserver 内で DOM を書き換えるときは `disconnect()` → 描画 → `observe()` の順。
- 外部データの取得失敗は `console.warn("[ファイル名] ...", e)` を出す。
- スクリプトの挿入に `$.getScript` を使わない（毎回キャッシュを外れる）。`<script>` 要素を `async = false` で挿入する。
- コミットメッセージは `feat:` / `fix:` / `docs:` / `refactor:` / `perf:` / `chore:` + 日本語要約。

## font/

`font/NotoSansJP-Regular_LightVer.ttf` は `font/NotoSansJP-Regular_Original/build_font.py` で生成する。出力は TTF 固定（詳細は `docs/tools.md`）。

## 解析・検索の除外対象

`node_modules/`, `bin/`, `obj/`, `dist/`, `.git/`, `.claude-cache/`, 非テキストファイル, `*.min.*`, ロックファイル,
`Claude Code スキル導入ガイド.md`, `skill-pack-cheatsheet.*`

## 調査前に確認する記録

- 構成: `.claude-cache/repo-map.md`
- エラー調査の前: `.claude-artifacts/INCIDENT_LOG.md`（あれば）
- セキュリティ確認の前: `.claude-artifacts/VULNERABILITY_LOG.md`（あれば）
- E2E テストを書く前: `tests/generated/`（あれば。同じ機能は既存を更新する）
