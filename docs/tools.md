# 検証ツールの使い方

このリポジトリにはビルドもテストもありません。Node.js は前提にしていないので `node --check` は使いません。

## JS の構文チェック

```powershell
python tools/check_js_syntax.py
```

Python だけで動く簡易チェッカーです。文字列・コメント・正規表現リテラルを読み飛ばし、`{ } ( ) [ ]` の対応だけを見ます。本物のパーサではないため取りこぼしはありますが、括弧の閉じ忘れは検出できます。

## マニフェストのチェック

```powershell
python tools/check_manifest.py
```

`manifest_*.json` のカテゴリ名（`Js` / `Css` のキー）のタイポ、参照先ファイルの存在、重複記載を検出します。
タイポしても JSON としては正しいため、気づかれないままスクリプトが読み込まれません（過去に `Js.New` で発生）。JSON の編集後はこちらも実行してください。

## JSON の構文チェック

```powershell
python -c "import json,glob;[json.load(open(f,encoding='utf-8')) for f in glob.glob('js/*.json')];print('ok')"
```

## CSS の生成

```powershell
python tools/build_css_common.py
```

詳しくは [css-guide.md](css-guide.md) を参照してください。

## フォント（PDF 出力用）

```powershell
python font/NotoSansJP-Regular_Original/build_font.py
```

`pip install fonttools` が必要です。出力は TTF 固定です（woff2 は pdfme/fontkit 埋め込み時に Acrobat が警告を出すため）。文字を足すときは `build_font.py` の `EXTRA_CHARS` に追記し、`NotoSansJP-Regular_Charset.md` も更新してください。

## jsDelivr のキャッシュ削除

```powershell
python tools/purge_jsdelivr.py css/custom_common.css js/common/icon.js
```

push 後に即時反映させたいときに使います。`--branch` を省略すると `main` が対象です。

## 確認の範囲

ローカルで確認できるのは構文までです。実際の動作は Pleasanter の実機で確認してください。
