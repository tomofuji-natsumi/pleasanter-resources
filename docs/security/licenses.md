# アプリ内のライセンス表示（系統 B）

対象範囲と、もとになる SBOM（系統 A）の生成は `dependencies.md` に従う。

配信・実行されるものだけを系統 A の SBOM から抽出する。devDependencies 由来でも最終バンドルに含まれるものは対象に含める。型定義（`@types/*`）・Linter・フォーマッタ・テストツールは含めない。生成物は静的 JSON。

| 項目 | 内容 |
|---|---|
| `name` | パッケージ名 |
| `version` | 確定版 |
| `license` | SPDX 識別子の**生値**。`MIT OR Apache-2.0` や `UNKNOWN` は丸めない（法務確認のため） |
| `copyright` | 著作権表示。`LICENSE` 本文から抜けた場合の保険 |
| `licenseText` | ライセンス全文。MIT・BSD 系は同梱が必須 |
| `noticeText` | `NOTICE` ファイルの本文。Apache-2.0 等で存在する場合は落とさない |
| `repositoryUrl` | 配布元・リポジトリ URL |

**手動追記枠**: CDN 読み込み、フォント、アイコン、コピペしたスニペットは SBOM に出ない。手動で追記する項目として別に持つ。

出力先と同梱方法（ビルド時生成か commit か）はプロジェクトごとに決める。テンプレートの既定はビルド時生成。
