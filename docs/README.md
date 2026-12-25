# Pleasanter カスタマイズ資産 ドキュメント

このリポジトリ（Pleasanter のカスタマイズ資産置き場）の人間向け解説です。
AI への指示書は [../CLAUDE.md](../CLAUDE.md) にあります。

## 読む順番

1. [architecture.md](architecture.md) … JS/CSS がどう読み込まれるか（全体像）
2. [site-setup.md](site-setup.md) … Pleasanter 側のテンプレートと環境設定
3. [css-guide.md](css-guide.md) … 色・デザイントークン・CSS の生成
4. [tools.md](tools.md) … 検証スクリプトの使い方

## 基本の考え方

- ビルドもテストもない。CDN から配信される素材を置いている。
- `git push` した時点で本番に反映される。
- 動作確認は Pleasanter の実機でしかできない。ローカルでは構文チェックまで。
