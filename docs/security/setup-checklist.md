# 端末・環境の確認（立ち上げ時）

端末の準備と、プロジェクトの立ち上げ時に確認する。日常の要点は `security-profile.md`。

## 端末チェックリスト（必須）

- Claude Code は v2.1.295 以降を使う。古い版では hook の `onFailure: "block"` が効かず、hook が起動できないと操作が通る。
- [ ] ディスク暗号化が有効（Windows: BitLocker。管理者権限で `manage-bde -status`。Mac: FileVault）。
- [ ] 画面ロックが自動で掛かる。
- [ ] 漏洩が疑われるときは、Claude からログアウト・再ログインしてトークンを入れ替える。
- [ ] OS・ランタイムの更新が適用済み（Windows Update で確認。.NET Framework 等は `dependencies.md` の「実行基盤の確認」に従う）。

注: ディスク暗号化は紛失・盗難への対策。ログイン中のマルウェアやプロンプトインジェクションには効かない。

## OS サンドボックス（任意）
WSL2 で使う場合は人間が `sandbox-wsl2.md` を確認する（Claude は読まない）。

## 会話履歴・データ設定
- 会話履歴（`~/.claude/projects`）に、読み込んだファイルの内容（個人情報を含む）が残る。`settings.json` の `cleanupPeriodDays` で保持期間を確認・短縮する。
- テレメトリ・データ共有の設定を確認する。

## `.gitignore`
実物（プロジェクト直下の `.gitignore`）を正本とする。新規プロジェクトの立ち上げ時は、次が除外されているかを確認する。
- 秘密情報ファイル: `.env*`（`.env.example` は除く）、鍵ファイル `*.pem` / `*.key`。
- AI エージェントの一時出力・レポート: `.claude-cache/` と `.claude-artifacts/` の `reports/`・`test-report/`・`backup/`・`session-cleanup-logs/`・`plans/`、台帳の `INCIDENT_LOG.md`・`VULNERABILITY_LOG.md`。すでに追跡しているファイルは除外されないので、`git ls-files` で確認する。`dependencies.md` でコミットしないとしている出力は、この除外に含まれているか確認する。
