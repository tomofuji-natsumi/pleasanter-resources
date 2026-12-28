# CSS の構成と色のルール

## ファイル構成

- `css/definition.css`: `:root` のデザイントークン（oklch / color-mix ベース）。色はここだけで定義し、各 CSS は変数参照のみにします。
- `css/definition_cherry.css`: `--primary` が違う別テーマ。`custom_cherry.css` が自分で `@import` します（`custom_common.css` は import せず、テンプレートの `<link>` に任せます）。
- `css/custom_common.css` / `css/custom_cherry.css`: **自動生成物。直接編集しないでください。**
- `css/common/*.css`: 生成元。`@import` の段数を増やさないよう `custom_common.css` に束ねます。
- `css/sites/*.css`: 画面種別ごとの CSS。マニフェストの `Css` カテゴリから読みます。
- `css/custom_folders.css`: フォルダ画面用。`manifest_folder.json` の `Css.All` から読みます。
- `css/status振り分け.md`: ステータス値（100〜900 番台）と `--status-*` 変数の対応表。ステータス色を変えるときは必ずこの表に従います。

## 再生成のコマンド

`css/common/*.css` を編集したら、必ず次を実行します。

```powershell
python tools/build_css_common.py
```

## 色のルール

- 原色（`#fff` / `#ffffff` / `#000` / `#000000`）は使いません。少しずらした値（例: `--text-on-primary: #F9FAFB`）を使います。
- `rgba(0,0,0,X)` と `rgba(255,255,255,X)` は影や半透明の重ねに限り使ってよいです。
- 新しい色が必要になったら、次の順で検討します。
  1. `css/definition.css` の既存トークン（`var(--...)`）を使う
  2. 既存トークンから `color-mix()` / `oklch(from ...)` で導出する
  3. それでも足りなければ `definition.css` にトークンを定義し、各 CSS からは変数参照のみにする

## スコープの注意

セレクタは Pleasanter 標準の DOM に当たるため影響範囲が広くなります。グローバルなセレクタは必ずスコープを絞ってください（commit d945a68 の再発防止）。
