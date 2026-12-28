# 構造可視化（structure-pipeline）用: 変更ファイルの判定とスナップショット更新を行う。
# 判定は内容ハッシュで行い、更新日時だけが変わったファイルは変更に数えない。
# 使い方: powershell -NoProfile -ExecutionPolicy Bypass -File tools\structure\structure-snapshot.ps1 [-Write] [-Full] [-Exclude <正規表現>]
#   既定は判定のみ（JSON を標準出力）。-Write で .claude-cache/file-snapshot.json を更新する。
#   -Exclude は追加の除外（相対パスに対する正規表現。例: '^eval/|secret'）。一致したファイルは開かない。
#   -Accept <structure-graph.mjs が残した一覧> は、走査し直さずにその一覧をスナップショットにする。
#   -Write で保存され、次回から省略しても同じ除外を使う。解除は -Exclude '' を付けて実行する。
# 出力: { changed: bool, structural: bool, added: 件数, removed: 件数, modified: 件数, dirs: {フォルダ: 変更件数}, touchedOnly: 件数, total: 件数 }
#   dirs は変更の多い順に30件まで（残りの数は dirsOmitted）。初回（snapshot = none）と -Write では dirs を出さない。
#   -Full を付けると added / removed / modified を全件の一覧で出す。
param(
    [switch]$Write,
    [switch]$Full,
    [string]$SnapshotPath = '.claude-cache/file-snapshot.json',
    [string]$Exclude = '',
    [string]$Accept = ''
)
$ErrorActionPreference = 'Stop'
if ($Accept) {
    if (-not (Test-Path -LiteralPath $Accept)) { Write-Output "NG: $Accept が無い"; exit 1 }
    $count = @((Get-Content -LiteralPath $Accept -Raw -Encoding UTF8 | ConvertFrom-Json).files.PSObject.Properties).Count
    $dir = Split-Path -Parent $SnapshotPath
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    Move-Item -LiteralPath $Accept -Destination $SnapshotPath -Force
    [ordered]@{ accepted = $true; total = $count } | ConvertTo-Json
    exit 0
}
# git の出力（UTF-8）を正しく読む。指定しないと日本語ファイル名が化けて対象から落ちる
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

# 読まない・対象外のパス（.claude/docs/excluded-paths.md と CLAUDE.md の読取ルールに合わせる）
$excludeDir = '(^|/)(node_modules|dist|coverage|bin|obj|\.git|\.svn|\.claude-cache|\.claude-artifacts|\.claude/worktrees)/'
$excludeFile = '(\.min\.|\.bundle\.(js|mjs|cjs|css)$|\.chunk\.(js|css)$|\.map$|package-lock\.json$|yarn\.lock$|pnpm-lock\.yaml$|\.lock$|(^|/)\.env|secret[^/]*\.(json|ya?ml|toml|xml|txt|env|ini|config|properties)$|(^|/)secrets?(/|$)|(^|/)credentials(\.(json|ya?ml))?$|(^|/)\.git-credentials$|(^|/)id_(rsa|dsa|ecdsa|ed25519)$|\.(pem|key|pfx|p12|crt|cer)$|\.(png|jpe?g|gif|ico|bmp|webp|svg|woff2?|ttf|eot|otf|zip|dll|exe|pdb|bin|pdf)$)'
# ビルド構成ファイル（変更されたら構造影響ありとみなす）
$buildFile = '(\.sln$|\.csproj$|Directory\.Build\.(props|targets)$|(^|/)package\.json$|nuxt\.config\.\w+$|vite\.config\.\w+$|tsconfig[^/]*\.json$)'

<# 対象ファイルの相対パス一覧を返す（git があれば追跡＋未追跡、なければ再帰列挙）。 #>
function Get-TargetFiles {
    $paths = @()
    $inGit = $false
    try { & git rev-parse --is-inside-work-tree 2>$null | Out-Null; $inGit = ($LASTEXITCODE -eq 0) } catch { }
    if ($inGit) {
        $paths = @(& git -c core.quotepath=off ls-files) + @(& git -c core.quotepath=off ls-files --others --exclude-standard)
    } else {
        $root = (Get-Location).Path.TrimEnd('\')
        $paths = Get-ChildItem -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($root.Length + 1).Replace('\', '/') }
    }
    $paths | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) -and ($_ -notmatch $excludeDir) -and ($_ -notmatch $excludeFile) -and (-not $Exclude -or $_ -notmatch $Exclude) } | Sort-Object -Unique
}

# 旧スナップショットを読む（無い・壊れている場合は空として扱う）
$old = @{}
if (Test-Path -LiteralPath $SnapshotPath) {
    try {
        $j = Get-Content -LiteralPath $SnapshotPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($p in $j.files.PSObject.Properties) { $old[$p.Name] = $p.Value }
        if (-not $PSBoundParameters.ContainsKey('Exclude') -and $j.exclude) { $Exclude = [string]$j.exclude }
    } catch { $old = @{} }
}

$new = [ordered]@{}
$added = @(); $modified = @(); $touchedOnly = 0
foreach ($f in (Get-TargetFiles)) {
    $fi = Get-Item -LiteralPath $f
    $mtime = $fi.LastWriteTimeUtc.ToString('o')
    $prev = $old[$f]
    if ($prev -and $prev.size -eq $fi.Length -and $prev.mtime -eq $mtime) {
        $hash = $prev.hash                       # 日時・サイズが同じなら再計算しない
    } else {
        $hash = (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash
        if ($prev -and $prev.hash -eq $hash) { $touchedOnly++ }   # 内容は同じで日時だけ変化
        elseif ($prev) { $modified += $f }
    }
    if (-not $prev) { $added += $f }
    $new[$f] = [ordered]@{ size = $fi.Length; mtime = $mtime; hash = $hash }
}
$removed = @($old.Keys | Where-Object { -not $new.Contains($_) } | Sort-Object)

$structural = ($added.Count -gt 0) -or ($removed.Count -gt 0) -or (@($modified | Where-Object { $_ -match $buildFile }).Count -gt 0)
$result = [ordered]@{
    changed = (($added.Count + $removed.Count + $modified.Count) -gt 0)
    structural = $structural
    added = $added; removed = $removed; modified = $modified
    touchedOnly = $touchedOnly; total = $new.Count
    snapshot = if ($old.Count -eq 0) { 'none' } else { 'ok' }
    exclude = $Exclude
}
# 既定は件数とフォルダ別の集計だけにする（全件の一覧は出力が切れて判定結果が読めなくなる）
if (-not $Full) {
    if (-not $Write -and $old.Count -gt 0) {
        $groups = @(@($added) + @($removed) + @($modified) |
            Group-Object { $d = Split-Path -Parent $_; if ($d) { $d.Replace('\', '/') } else { '(root)' } } |
            Sort-Object @{ Expression = 'Count'; Descending = $true }, Name)
        $dirs = [ordered]@{}
        foreach ($g in ($groups | Select-Object -First 30)) { $dirs[$g.Name] = $g.Count }
        $result['dirs'] = $dirs
        if ($groups.Count -gt 30) { $result['dirsOmitted'] = $groups.Count - 30 }
    }
    foreach ($k in 'added', 'removed', 'modified') { $result[$k] = @($result[$k]).Count }
}
$result | ConvertTo-Json -Depth 4

if ($Write) {
    $dir = Split-Path -Parent $SnapshotPath
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    $tmp = "$SnapshotPath.tmp"
    [ordered]@{ generated_at = (Get-Date).ToString('yyyy-MM-dd HH:mm'); exclude = $Exclude; files = $new } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $SnapshotPath -Force   # 一時ファイル経由で置換（途中失敗で壊さない）
}
