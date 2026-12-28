# graph.json の整合チェック。問題があれば内容を出して終了コード 1 を返す。
# 確認: 辺の端点の存在、ノードID の重複、辺の type、counts の一致、cycles の閉路、godNodes の実在、推定数の整合。
# 使い方: powershell -NoProfile -ExecutionPolicy Bypass -File tools\structure\structure-validate.ps1 [-Path <graph.json または一時ファイル>]
#         -RepoMap <repo-map.md> を付けると、graph.json は見ずに repo-map.md のパスの実在だけを確認する。
#         対象は `…` で囲んだ / を含むパスと、/ と拡張子を持つ語。プロジェクト直下からの相対パスとして確かめる。
param([string]$Path = '.claude-artifacts/reports/graph.json', [string]$RepoMap = '')
$ErrorActionPreference = 'Stop'

if ($RepoMap) {
    if (-not (Test-Path -LiteralPath $RepoMap)) { Write-Output "NG: $RepoMap が無い"; exit 1 }
    $md = Get-Content -LiteralPath $RepoMap -Raw -Encoding UTF8
    $found = @([regex]::Matches($md, '`([^`\r\n]+)`') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match '/' })
    # 囲まれていない語は、説明文の「A/B」を拾わないよう ASCII だけで拡張子を持つものに限る
    $found += @([regex]::Matches(($md -replace '`[^`\r\n]*`', ' '), '(?<![\w./:~\\-])(?:[A-Za-z0-9_.@\[\]-]+/)+[A-Za-z0-9_@\[\]-][A-Za-z0-9_.@\[\]-]*\.[A-Za-z0-9]+') | ForEach-Object { $_.Value })
    # URL・コマンド・ワイルドカード・置き換え記号（<name> など）・プロジェクト外のパスは除く
    $paths = @($found | ForEach-Object { ($_ -replace ':\d+(-\d+)?$', '') -replace '\\', '/' } |
        Where-Object { $_ -notmatch '[\s*?<>{}|$…]|://|^[/~]|^[A-Za-z]:' } | Sort-Object -Unique)
    $missing = @($paths | Where-Object { -not (Test-Path -LiteralPath $_) })
    if ($missing.Count -gt 0) { $missing | Select-Object -First 30 | ForEach-Object { Write-Output "NG: repo-map のパスが無い: $_" }; Write-Output "NG 合計: $($missing.Count)件"; exit 1 }
    Write-Output "OK: repo-map paths=$($paths.Count)"
    exit 0
}

if (-not (Test-Path -LiteralPath $Path)) { Write-Output "NG: $Path が無い"; exit 1 }
try { $g = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Write-Output "NG: JSON として読めない"; exit 1 }

$errs = New-Object System.Collections.Generic.List[string]
$ids = @{}
foreach ($n in $g.nodes) {
    if ($ids.ContainsKey($n.id)) { $errs.Add("ノードID重複: $($n.id)") } else { $ids[$n.id] = $n }
    if ($n.type -notin 'file', 'function', 'class', 'type') { $errs.Add("不正な type: $($n.id) ($($n.type))") }
}
$allowed = 'imports', 'documented_by', 'defines', 'invokes'
foreach ($e in $g.edges) {
    if (-not $ids.ContainsKey($e.from)) { $errs.Add("辺の from が無い: $($e.from)") }
    if (-not $ids.ContainsKey($e.to)) { $errs.Add("辺の to が無い: $($e.to)") }
    if ($e.type -notin $allowed) { $errs.Add("不正な辺 type: $($e.type)") }
}
$o = $g.overview
if ($o.counts.nodes -ne @($g.nodes).Count) { $errs.Add("counts.nodes 不一致: $($o.counts.nodes) / 実数 $(@($g.nodes).Count)") }
if ($o.counts.edges -ne @($g.edges).Count) { $errs.Add("counts.edges 不一致: $($o.counts.edges) / 実数 $(@($g.edges).Count)") }
if ($o.counts.cycles -ne @($o.cycles).Count) { $errs.Add("counts.cycles 不一致") }
if ($o.counts.godNodes -ne @($o.godNodes).Count) { $errs.Add("counts.godNodes 不一致") }
foreach ($c in $o.cycles) {
    $c = @($c)
    if ($c.Count -lt 3 -or $c[0] -ne $c[-1]) { $errs.Add("cycles が閉路でない: $($c -join ' -> ')") }
    foreach ($id in $c) { if (-not $ids.ContainsKey($id)) { $errs.Add("cycles に存在しないID: $id") } }
}
foreach ($gn in $o.godNodes) { if (-not $ids.ContainsKey($gn.id)) { $errs.Add("godNodes に存在しないID: $($gn.id)") } }
# 推定ノード数（任意項目）は全ノード数を超えない
if ($null -ne $o.counts.estimated -and $o.counts.estimated -gt @($g.nodes).Count) { $errs.Add("counts.estimated が全ノード数を超えている") }

if ($errs.Count -gt 0) { $errs | Select-Object -First 30 | ForEach-Object { Write-Output "NG: $_" }; Write-Output "NG 合計: $($errs.Count)件"; exit 1 }
# 解決漏れは NG にせず警告する（依存の辺と cycles が欠けている可能性がある）
if ($o.counts.unresolved -gt 0) {
    Write-Output "WARN: 解決できない import が $($o.counts.unresolved)件"
    $o.unresolved | Select-Object -First 10 | ForEach-Object { Write-Output "WARN:   $_" }
}
Write-Output "OK: nodes=$(@($g.nodes).Count) edges=$(@($g.edges).Count)"
