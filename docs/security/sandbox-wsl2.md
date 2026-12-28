# OS サンドボックス（WSL2・任意）

人間向け。Claude は読まない。WSL2 でサンドボックスを使う開発者が、手順を確認するときに読む。

- **ネイティブ Windows は非対応**（公式明記）。WSL2 でのみ有効。
- 組み込みの Read / Edit / Write はサンドボックスの対象外。`permissions.deny` と必ず併用する。
- `denyRead` はサンドボックス内の Bash にだけ効く。

## 1. WSL2 移行時の手順

1. `bubblewrap` と `socat` を入れる。
2. `/sandbox` で設定パネルを開くか、設定ファイルで `sandbox.enabled: true` にする。
3. `allowUnsandboxedCommands: false`、`failIfUnavailable: true` にする。
4. `denyRead` と `permissions.deny` で機密パスを閉じる（下記 1-1）。
5. `sandbox.network` の許可ドメインを最小化する（下記 1-2）。

### 1-1. Windows 側の機密パスの遮断

WSL2 からは Windows 側の `/mnt/c/Users/**` が見える。次の機密パスは `denyRead` と `permissions.deny` の両方で遮断する。

- `/mnt/c/Users/*/.ssh/**`
- `/mnt/c/Users/*/.aws/**`
- `/mnt/c/Users/*/.azure/**`
- ブラウザのプロファイル（Chrome / Edge の `User Data` 配下。Cookie・保存パスワードを含む）
- 資格情報マネージャー関連（`AppData` 配下の認証情報ストア）

`denyRead` は Bash にだけ効く。Read ツールには `permissions.deny`（例: `Read(/mnt/c/Users/*/.ssh/**)`）で別途かける。

### 1-2. `sandbox.network` の許可ドメイン

- 許可ドメインは必要最小限にする。
- **注意**: 汎用クラウド（ストレージ・ファイル共有等）や Git ホスティングを丸ごと許可すると、書き込みができる経路が外部への持ち出し経路になる。丸ごと許可は避け、必要なパス・リポジトリ単位で判断する（丸ごと許可の要否は未確定。組織で決める）。
- Windows ホスト側のサービスへの到達を確認項目にする。`allowLocalBinding` の設定値と、ホスト側で待ち受けているサービス（開発サーバー・DB 等）への到達可否を確認する。到達を許すと、ホスト側の資源に届く経路になるため、必要な場合だけ有効にする。

## 2. 権限の遮断（`.claude/settings*.json` の保護）

`.claude/settings*.json` の書き換えを防ぐ。

- 案 A（採用・反映済み）: `permissions.deny` に `Edit(**/.claude/settings*.json)` を入れた（`Edit` の指定はファイルを書き換えるツール全体に効く）。個人設定で完結するため、自分で外せる。単独では強制力がない。
- 案 B（未決定）: 組織の managed-settings で固定する。強制力がある。配布方法・対象端末は組織側で決める。

## 3. 制約

- Docker 非互換。
- Windows ツール（`.bat`、Chrome headless 等）が使いにくくなる。
- Read / Edit / WebFetch / MCP / フックはサンドボックスの対象外。`permissions` と併用する。

## 4. 現環境（ネイティブ Windows）の運用基準

サンドボックスが使えないため、次で守る。

- 自動承認モード（`--dangerously-skip-permissions` 等）は使わない。外部データを扱うタスクでは特に使わない。
- 次を deny で禁止する。
  - `.env*`（`.env.example` は除く）の読取
  - `~/.aws/**`・`~/.ssh/**` の読取と編集
  - `.claude/settings*.json` の編集
  - 注: プロジェクトの `settings.json` が持つのは `.env` 系の Read と `.claude/settings*.json` の Edit。`~/.aws/**`・`~/.ssh/**`（Read / Edit / `cat` などのコマンド）は、ホームの `~/.claude/settings.json` に入っている（変更時は `security-profile.md` を参照）。
- 権限モードは既定（確認あり）のままにする。
