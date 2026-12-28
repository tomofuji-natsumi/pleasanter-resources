# セキュリティ文書の目次

どの文書を、いつ読むかの案内。該当するものだけ読む。

| ファイル | 読むタイミング | 担当 | Claude が読むか |
|---|---|---|---|
| [security-profile.md](security-profile.md) | 開発を始める時、最初に必ず読む（要点・脅威モデル・秘密情報・外部送信） | 開発者 | 読む |
| [setup-checklist.md](setup-checklist.md) | 端末の準備、プロジェクトの立ち上げ時（端末チェック・会話履歴・`.gitignore`） | 開発者 | 読む |
| [dependencies.md](dependencies.md) | 依存ライブラリの追加・更新、脆弱性が公表された時（SBOM・VEX） | 開発者 | 読む |
| [licenses.md](licenses.md) | アプリ内のライセンス表示を作る・更新する時 | 開発者 | 読む |
| [sandbox-wsl2.md](sandbox-wsl2.md) | WSL2 でサンドボックスを使う時だけ（ネイティブ Windows では読まない） | 開発者 | 読まない |

迷ったら `security-profile.md` から始める。
