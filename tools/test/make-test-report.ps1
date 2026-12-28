# make-test-report.ps1
# run-tests.bat から呼ばれ、テスト結果（TRX / JUnit XML）とカバレッジから、次を作る。
#   test-result.xlsx（Excel が無ければ CSV）/ summary.txt / coverage\index.html（C# は reportgenerator がある場合）
# 使い方: powershell -NoProfile -ExecutionPolicy Bypass -File tools\test\make-test-report.ps1 -OutDir <dir> -Stack csharp|vue|js -Mode unit -ExitCode 0
# 実行はプロジェクトのルートで行う（run-tests.bat が保証する）。
param(
    [Parameter(Mandatory = $true)][string]$OutDir,
    [ValidateSet('csharp', 'vue', 'js')][string]$Stack = 'csharp',
    [string]$Mode = 'unit',
    [int]$ExitCode = 0
)

$ErrorActionPreference = 'Stop'
$CoverageGuide = 70          # カバレッジの目安（%）。必達ではない
$MaxFailuresInSummary = 50
$MaxFailuresOnConsole = 5   # コンソール（会話に載る）に出す件数。全体は summary.txt
$DefaultCategory = '通常(Unit)'

$Root = (Get-Location).Path
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path
$Raw = Join-Path $OutDir 'raw'
$Utf8Bom = New-Object System.Text.UTF8Encoding($true)

# ---------------------------------------------------------------
# 結果の行: Project, Folder, File, Name, Category, Result, Message
# ---------------------------------------------------------------
$Rows = New-Object System.Collections.Generic.List[object]

function Get-ResultLabel([string]$outcome) {
    switch -Regex ($outcome) {
        '^(Passed|passed)$' { return '成功' }
        '^(NotExecuted|Inconclusive|NotRunnable|Skipped|skipped|Pending)$' { return 'スキップ' }
        default { return '失敗' }
    }
}

# 秘密らしき値をマスクする（run-filtered.bat と同じ規則）。失敗メッセージ・ログ抜粋に掛ける
function Protect-Secrets([string]$text) {
    if (-not $text) { return $text }
    $t = $text -replace 'AKIA[0-9A-Z]{16}', '****'
    $t = $t -replace 'gh[pousr]_[A-Za-z0-9]{36,}', '****'
    $t = $t -replace 'xox[baprs]-[A-Za-z0-9-]{10,}', '****'
    $t = $t -replace '(?i)(bearer\s+)[\w.~+/=-]{8,}', '$1****'
    $t = $t -replace '(?i)((password|passwd|pwd|secret|token|api[_-]?key)[\w-]*[''\x22]?\s*[:=]\s*[''\x22]?)(?!bearer)[^\s''\x22;,&]{6,}', '$1****'
    return $t
}

function Add-Row($project, $folder, $file, $name, $category, $result, $message) {
    $message = Protect-Secrets $message
    if ($message -and $message.Length -gt 1000) { $message = $message.Substring(0, 1000) + '...' }
    $Rows.Add([pscustomobject]@{
            Project = $project; Folder = $folder; File = $file; Name = $name
            Category = $category; Result = $result; Message = $message
        })
}

# ---------------------------------------------------------------
# C#: テストプロジェクトのソースから、クラス → ファイル / Trait(Category) を引く
# ---------------------------------------------------------------
$SourceIndex = @{}   # asm -> @{ ProjectDir; Classes = @{ ShortClass -> @{Folder;File;Traits;Methods=@{}} } }

function Get-TestProjectDir([string]$asm) {
    $p = Join-Path $Root "source\$asm"
    if (Test-Path -LiteralPath $p) { return $p }
    $hit = Get-ChildItem -LiteralPath $Root -Directory -Recurse -Depth 3 -Filter $asm -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '\\(bin|obj|node_modules)\\' } | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return $null
}

function Get-TraitList([string]$line) {
    $list = @()
    foreach ($m in [regex]::Matches($line, 'Trait\s*\(\s*"Category"\s*,\s*"([^"]+)"')) { $list += $m.Groups[1].Value }
    return $list
}

function Get-SourceIndex([string]$asm) {
    if ($SourceIndex.ContainsKey($asm)) { return $SourceIndex[$asm] }
    $index = @{ ProjectDir = $null; Classes = @{} }
    $dir = Get-TestProjectDir $asm
    if ($dir) {
        $index.ProjectDir = $dir
        $files = Get-ChildItem -LiteralPath $dir -Recurse -Filter '*.cs' -File |
            Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' }
        foreach ($f in $files) {
            $rel = $f.FullName.Substring($dir.Length).TrimStart('\')
            $folder = (Split-Path $rel -Parent) -replace '\\', '/'
            $pending = @()
            $currentClass = $null
            foreach ($line in (Get-Content -LiteralPath $f.FullName -Encoding UTF8)) {
                $t = $line.Trim()
                if ($t -match '^\[') {
                    $pending += Get-TraitList $t
                    continue
                }
                if ($t -match '^(?:public|internal|private|protected)?\s*(?:sealed\s+|static\s+|abstract\s+|partial\s+)*class\s+(\w+)') {
                    $currentClass = $Matches[1]
                    if (-not $index.Classes.ContainsKey($currentClass)) {
                        $index.Classes[$currentClass] = @{ Folder = $folder; File = $f.Name; Traits = @($pending); Methods = @{} }
                    }
                    $pending = @()
                    continue
                }
                if ($currentClass -and $t -match '^public\s+(?:async\s+)?(?:Task|ValueTask|void)\s+(\w+)\s*\(') {
                    $index.Classes[$currentClass].Methods[$Matches[1]] = @($pending)
                    $pending = @()
                    continue
                }
                if ($t -ne '' -and $t -notmatch '^(//|/\*|\*|\{|\})') { $pending = @() }
            }
        }
    }
    $SourceIndex[$asm] = $index
    return $index
}

# XML を DTD 禁止・外部実体の解決なしで読む（外部実体による読み込み時の参照を防ぐ）
function Read-XmlSafe([string]$path) {
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($path, $settings)
    try {
        $doc = New-Object System.Xml.XmlDocument
        $doc.XmlResolver = $null
        $doc.Load($reader)
        return , $doc
    }
    finally { $reader.Close() }
}

function Read-Trx([string]$path) {
    $xml = Read-XmlSafe $path
    $ns = New-Object System.Xml.XmlNamespaceManager($xml.NameTable)
    $ns.AddNamespace('t', 'http://microsoft.com/schemas/VisualStudio/TeamTest/2010')
    $defs = @{}
    foreach ($u in $xml.SelectNodes('//t:UnitTest', $ns)) {
        $tm = $u.SelectSingleNode('t:TestMethod', $ns)
        if (-not $tm) { continue }
        $defs[$u.GetAttribute('id')] = [pscustomobject]@{
            Class  = $tm.GetAttribute('className')
            Method = $tm.GetAttribute('name')
            Asm    = [System.IO.Path]::GetFileNameWithoutExtension($tm.GetAttribute('codeBase'))
        }
    }
    foreach ($r in $xml.SelectNodes('//t:UnitTestResult', $ns)) {
        $d = $defs[$r.GetAttribute('testId')]
        $asm = if ($d) { $d.Asm } else { 'unknown' }
        $full = if ($d) { $d.Class } else { '' }
        $short = ($full -split '[.+]')[-1]
        $name = $r.GetAttribute('testName')
        if ($full -and $name.StartsWith($full + '.')) { $name = $name.Substring($full.Length + 1) }
        $folder = ''; $file = ''; $cat = $DefaultCategory
        $index = Get-SourceIndex $asm
        if ($short -and $index.Classes.ContainsKey($short)) {
            $c = $index.Classes[$short]
            $folder = $c.Folder; $file = $c.File
            $traits = @($c.Traits)
            if ($d -and $c.Methods.ContainsKey($d.Method)) { $traits += $c.Methods[$d.Method] }
            $traits = @($traits | Where-Object { $_ } | Select-Object -Unique)
            if ($traits.Count -gt 0) { $cat = ($traits -join ',') }
        }
        $msgNode = $r.SelectSingleNode('t:Output/t:ErrorInfo/t:Message', $ns)
        $msg = if ($msgNode) { $msgNode.InnerText.Trim() } else { '' }
        Add-Row $asm $folder $file $name $cat (Get-ResultLabel $r.GetAttribute('outcome')) $msg
    }
}

# ---------------------------------------------------------------
# Vue / JS: JUnit XML（Vitest / Playwright）
# ---------------------------------------------------------------
function Read-JUnit([string]$path, [string]$category, [string]$project) {
    $xml = Read-XmlSafe $path
    foreach ($tc in $xml.SelectNodes('//testcase')) {
        $suite = $tc.ParentNode
        $file = ''
        if ($suite -and $suite.GetAttribute('name')) { $file = $suite.GetAttribute('name') }
        if (-not $file) { $file = $tc.GetAttribute('classname') }
        $file = ($file -split ' › ')[0] -replace '\\', '/'
        $name = $tc.GetAttribute('name')
        $result = '成功'; $msg = ''
        $fail = $tc.SelectSingleNode('failure|error')
        if ($fail) {
            $result = '失敗'
            $msg = $fail.GetAttribute('message')
            if (-not $msg) { $msg = $fail.InnerText }
            $msg = $msg.Trim()
        }
        elseif ($tc.SelectSingleNode('skipped')) { $result = 'スキップ' }
        # node:test は実ファイルを testcase の file 属性に、describe 名を testsuite に入れる。
        # また " を &quot; に二重エスケープするので戻す
        $srcFile = $tc.GetAttribute('file')
        if ($Stack -eq 'js' -and $srcFile) {
            $suites = @($tc.SelectNodes('ancestor::testsuite') | ForEach-Object { $_.GetAttribute('name') })
            $name = (($suites + $name) -join ' > ').Replace('&quot;', '"')
            $msg = $msg.Replace('&quot;', '"')
            if ($srcFile.StartsWith("$Root\", [System.StringComparison]::OrdinalIgnoreCase)) { $srcFile = $srcFile.Substring($Root.Length + 1) }
            $file = $srcFile -replace '\\', '/'
        }
        $folder = ''
        if ($file -match '/') { $folder = $file.Substring(0, $file.LastIndexOf('/')); $file = $file.Substring($file.LastIndexOf('/') + 1) }
        Add-Row $project $folder $file $name $category $result $msg
    }
}

# JUnit XML が無い JS 構成は、ログの集計行から件数を読む（node --test / Vitest）。
# 戻り値が $null なら件数不明（0 件とは区別する）
function Read-LogCount([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $c = @{ Total = 0; Passed = 0; Failed = 0; Skipped = 0 }
    $found = $false
    foreach ($raw in (Get-Content -LiteralPath $path -Encoding UTF8)) {
        $line = $raw -replace '\x1b\[[0-9;]*m', ''
        if ($line -match '^(?:#|ℹ) (tests|pass|fail|cancelled|skipped|todo) (\d+)\s*$') {
            $n = [int]$Matches[2]
            switch ($Matches[1]) {
                'tests' { $c.Total += $n; $found = $true }
                'pass' { $c.Passed += $n }
                'fail' { $c.Failed += $n }
                'cancelled' { $c.Failed += $n }
                default { $c.Skipped += $n }
            }
        }
        elseif ($line -match '^\s*Tests\s+(\d+ (?:passed|failed|skipped|todo|expected fail)\b.*)\((\d+)\)\s*$') {
            $body = $Matches[1]
            $c.Total += [int]$Matches[2]; $found = $true
            foreach ($m in [regex]::Matches($body, '(\d+) (passed|failed|skipped|todo|expected fail)')) {
                $n = [int]$m.Groups[1].Value
                switch ($m.Groups[2].Value) {
                    'failed' { $c.Failed += $n }
                    'skipped' { $c.Skipped += $n }
                    'todo' { $c.Skipped += $n }
                    default { $c.Passed += $n }
                }
            }
        }
        elseif ($line -match '^\s*(?:Tests\s+no tests\b|No test files found)') { $found = $true }
    }
    if ($found) { return $c }
    return $null
}

# ---------------------------------------------------------------
# 結果の読み込み
# ---------------------------------------------------------------
if (Test-Path -LiteralPath $Raw) {
    if ($Stack -eq 'csharp') {
        foreach ($f in Get-ChildItem -LiteralPath $Raw -Recurse -Filter '*.trx' -File) { Read-Trx $f.FullName }
    }
    else {
        $project = Split-Path $Root -Leaf
        foreach ($f in Get-ChildItem -LiteralPath $Raw -Filter '*.junit.xml' -File) {
            $cat = ($f.Name -replace '\.junit\.xml$', '')
            Read-JUnit $f.FullName $cat $project
        }
    }
}

# ---------------------------------------------------------------
# カバレッジ
# ---------------------------------------------------------------
$Cov = [ordered]@{ Line = $null; Branch = $null; Note = '' }

function Get-Pct($covered, $valid) { if ($valid -gt 0) { return [math]::Round(100.0 * $covered / $valid, 1) } return $null }

if ($Stack -eq 'csharp' -and (Test-Path -LiteralPath $Raw)) {
    $files = @(Get-ChildItem -LiteralPath $Raw -Recurse -Filter 'coverage.cobertura.xml' -File)
    if ($files.Count -gt 0) {
        # 複数のテストプロジェクトが同じ対象コードを計測するため、ファイル・行単位で合算して二重計上を防ぐ
        $lineHit = @{}; $branch = @{}
        foreach ($f in $files) {
            $x = Read-XmlSafe $f.FullName
            foreach ($cls in $x.SelectNodes('//class')) {
                $fn = $cls.GetAttribute('filename')
                foreach ($ln in $cls.SelectNodes('lines/line')) {
                    $key = "$fn|$($ln.GetAttribute('number'))"
                    $hit = ([long]$ln.GetAttribute('hits')) -gt 0
                    if (-not $lineHit.ContainsKey($key)) { $lineHit[$key] = $hit } elseif ($hit) { $lineHit[$key] = $true }
                    if ($ln.GetAttribute('branch') -eq 'True' -and $ln.GetAttribute('condition-coverage') -match '\((\d+)/(\d+)\)') {
                        $bcov = [int]$Matches[1]; $btot = [int]$Matches[2]
                        if (-not $branch.ContainsKey($key)) { $branch[$key] = @($bcov, $btot) }
                        else { $branch[$key] = @([Math]::Max($branch[$key][0], $bcov), [Math]::Max($branch[$key][1], $btot)) }
                    }
                }
            }
        }
        $lc = @($lineHit.Values | Where-Object { $_ }).Count; $lv = $lineHit.Count
        $bc = 0; $bv = 0
        foreach ($b in $branch.Values) { $bc += $b[0]; $bv += $b[1] }
        $Cov.Line = Get-Pct $lc $lv; $Cov.Branch = Get-Pct $bc $bv
        $rg = Get-Command reportgenerator -ErrorAction SilentlyContinue
        if ($rg) {
            try {
                & reportgenerator "-reports:$Raw\**\coverage.cobertura.xml" "-targetdir:$OutDir\coverage" '-reporttypes:Html' | Out-Null
            }
            catch { $Cov.Note = 'カバレッジ HTML の生成に失敗しました（reportgenerator）。' }
        }
        else { $Cov.Note = 'カバレッジ HTML は未生成（dotnet tool install -g dotnet-reportgenerator-globaltool で導入できます）。' }
    }
    else { $Cov.Note = 'カバレッジ結果が見つかりません（coverlet.collector と .runsettings を確認してください）。' }
}
elseif ($Stack -ne 'csharp') {
    $clover = Join-Path $OutDir 'coverage\clover.xml'
    if (Test-Path -LiteralPath $clover) {
        $x = Read-XmlSafe $clover
        $m = $x.SelectSingleNode('//project/metrics')
        if ($m) {
            $Cov.Line = Get-Pct ([int]$m.GetAttribute('coveredstatements')) ([int]$m.GetAttribute('statements'))
            $Cov.Branch = Get-Pct ([int]$m.GetAttribute('coveredconditionals')) ([int]$m.GetAttribute('conditionals'))
        }
    }
    elseif ($Mode -in @('unit', 'all')) { $Cov.Note = 'カバレッジ結果が見つかりません（Vue は @vitest/coverage-v8 または @vitest/coverage-istanbul が未導入の可能性があります）。' }
}

# ---------------------------------------------------------------
# 集計
# ---------------------------------------------------------------
$Total = $Rows.Count
$Passed = @($Rows | Where-Object { $_.Result -eq '成功' }).Count
$Failed = @($Rows | Where-Object { $_.Result -eq '失敗' }).Count
$Skipped = @($Rows | Where-Object { $_.Result -eq 'スキップ' }).Count
$Projects = @($Rows | Group-Object Project | ForEach-Object {
        [pscustomobject]@{
            Name = $_.Name; Total = $_.Count
            Passed = @($_.Group | Where-Object { $_.Result -eq '成功' }).Count
            Failed = @($_.Group | Where-Object { $_.Result -eq '失敗' }).Count
            Skipped = @($_.Group | Where-Object { $_.Result -eq 'スキップ' }).Count
        }
    })

function Format-Pct($v) { if ($null -eq $v) { return '取得できず' } return ('{0:0.0}%' -f $v) }
function Get-CoverageJudge($v) {
    if ($null -eq $v) { return '' }
    if ($v -ge $CoverageGuide) { return "目安 $CoverageGuide% 以上" }
    return "目安 $CoverageGuide% 未満（参考値。失敗扱いにはしません）"
}

$CountUnknown = $false
if ($Stack -eq 'js' -and $Rows.Count -eq 0) {
    $logCount = Read-LogCount (Join-Path $OutDir 'test-result.log')
    if ($null -eq $logCount) { $CountUnknown = $true }
    else { $Total = $logCount.Total; $Passed = $logCount.Passed; $Failed = $logCount.Failed; $Skipped = $logCount.Skipped }
}

$Started = Get-Date
$ResultLabel = if ($Failed -gt 0 -or $ExitCode -eq 1) { '失敗あり' }
elseif ($CountUnknown) { if ($ExitCode -eq 0) { '成功（件数不明）' } else { '失敗あり' } }
elseif ($Total -eq 0) { if ($Stack -eq 'js') { 'テスト0件（要確認）' } else { '結果なし' } }
else { '成功' }
# No test ran although the command succeeded: report exit code 3 (tests not installed)
$NoTests = ($Total -eq 0 -and -not $CountUnknown -and $ExitCode -eq 0)
if ($NoTests) { $ExitCode = 3 }
$Xlsx = Join-Path $OutDir 'test-result.xlsx'
$Produced = @()

# ---------------------------------------------------------------
# summary.txt
# ---------------------------------------------------------------
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("実行日時: $($Started.ToString('yyyy-MM-dd HH:mm:ss'))")
[void]$sb.AppendLine("スタック: $Stack / モード: $Mode / 終了コード: $ExitCode / 判定: $ResultLabel")
$CountLine = if ($CountUnknown) { '件数: 不明（ログに件数の行がありません）' } else { "件数: 合計 $Total / 成功 $Passed / 失敗 $Failed / スキップ $Skipped" }
[void]$sb.AppendLine($CountLine)
[void]$sb.AppendLine("カバレッジ: 行 $(Format-Pct $Cov.Line) / 分岐 $(Format-Pct $Cov.Branch) （$(Get-CoverageJudge $Cov.Line)）")
if ($Cov.Note) { [void]$sb.AppendLine("カバレッジの注記: $($Cov.Note)") }
if ($Projects.Count -gt 0) {
    [void]$sb.AppendLine('プロジェクト別:')
    foreach ($p in $Projects) { [void]$sb.AppendLine("- $($p.Name): 合計 $($p.Total) / 成功 $($p.Passed) / 失敗 $($p.Failed) / スキップ $($p.Skipped)") }
}
$FailedRows = @($Rows | Where-Object { $_.Result -eq '失敗' }).Count
if ($FailedRows -gt 0) {
    [void]$sb.AppendLine("失敗したテスト（全 $Failed 件。summary.txt は最大 $MaxFailuresInSummary 件）:")
    $n = 0
    foreach ($r in ($Rows | Where-Object { $_.Result -eq '失敗' })) {
        $n++; if ($n -gt $MaxFailuresInSummary) { break }
        $first = Protect-Secrets (($r.Message -split "`r?`n")[0])
        if ($first.Length -gt 200) { $first = $first.Substring(0, 200) + '...' }
        $where = (@($r.Folder, $r.File) | Where-Object { $_ }) -join '/'
        [void]$sb.AppendLine("- [$($r.Project)] $where :: $($r.Name) :: $first")
    }
}
if ($CountUnknown) { [void]$sb.AppendLine('件数を読み取れません（node --test / Vitest 以外の出力の可能性があります）。log で実行内容を確認してください。') }
elseif ($Total -eq 0) { [void]$sb.AppendLine('テストは 1 件も実行されていません。log を確認してください（テスト未作成・対象の指定誤り・環境エラーの可能性があります）。') }

# ---------------------------------------------------------------
# Excel（COM）/ CSV
# ---------------------------------------------------------------
$Header = @('No', 'フォルダ', 'ファイル', '名称', 'カテゴリ', '結果', '失敗メッセージ')

function Get-SheetName([string]$name, $used) {
    $n = ($name -replace '[\\/\?\*\[\]:]', '_')
    if ($n.Length -gt 31) { $n = $n.Substring(0, 31) }
    if (-not $n) { $n = 'Sheet' }
    $base = $n; $i = 2
    while ($used -contains $n.ToLower()) {
        $suffix = "_$i"
        $n = $base.Substring(0, [Math]::Min($base.Length, 31 - $suffix.Length)) + $suffix
        $i++
    }
    [void]$used.Add($n.ToLower())
    return $n
}

function Write-Table($ws, $header, $data) {
    $r = $data.Count + 1; $c = $header.Count
    $arr = New-Object 'object[,]' $r, $c
    for ($j = 0; $j -lt $c; $j++) { $arr[0, $j] = $header[$j] }
    for ($i = 0; $i -lt $data.Count; $i++) {
        for ($j = 0; $j -lt $c; $j++) { $arr[($i + 1), $j] = $data[$i][$j] }
    }
    $rng = $ws.Range($ws.Cells.Item(1, 1), $ws.Cells.Item($r, $c))
    $rng.NumberFormat = '@'
    $rng.Value2 = $arr
    $ws.Range($ws.Cells.Item(1, 1), $ws.Cells.Item(1, $c)).Font.Bold = $true
    $ws.Range($ws.Cells.Item(1, 1), $ws.Cells.Item(1, $c)).Interior.Color = 15921906   # RGB(242,242,242)
    return $r
}

function Export-Excel {
    $xl = New-Object -ComObject Excel.Application
    try {
        $xl.Visible = $false
        $xl.DisplayAlerts = $false
        $xl.SheetsInNewWorkbook = 1
        $wb = $xl.Workbooks.Add()
        $used = New-Object System.Collections.ArrayList

        # サマリ
        $ws = $wb.Worksheets.Item(1)
        $ws.Name = 'サマリ'
        [void]$used.Add('サマリ'.ToLower())
        $sum = @(
            , @('実行日時', $Started.ToString('yyyy-MM-dd HH:mm:ss'))
            , @('スタック', $Stack)
            , @('モード', $Mode)
            , @('判定', $ResultLabel)
            , @('合計', [string]$Total)
            , @('成功', [string]$Passed)
            , @('失敗', [string]$Failed)
            , @('スキップ', [string]$Skipped)
            , @('カバレッジ（行）', (Format-Pct $Cov.Line))
            , @('カバレッジ（分岐）', (Format-Pct $Cov.Branch))
            , @('カバレッジの目安', ("$CoverageGuide%（必達ではありません） " + (Get-CoverageJudge $Cov.Line)))
        )
        [void](Write-Table $ws @('項目', '値') $sum)
        $line = $sum.Count + 3
        $pdata = @($Projects | ForEach-Object { , @($_.Name, [string]$_.Total, [string]$_.Passed, [string]$_.Failed, [string]$_.Skipped) })
        if ($pdata.Count -gt 0) {
            $ptr = New-Object 'object[,]' ($pdata.Count + 1), 5
            $ph = @('プロジェクト', '合計', '成功', '失敗', 'スキップ')
            for ($j = 0; $j -lt 5; $j++) { $ptr[0, $j] = $ph[$j] }
            for ($i = 0; $i -lt $pdata.Count; $i++) { for ($j = 0; $j -lt 5; $j++) { $ptr[($i + 1), $j] = $pdata[$i][$j] } }
            $rng = $ws.Range($ws.Cells.Item($line, 1), $ws.Cells.Item($line + $pdata.Count, 5))
            $rng.NumberFormat = '@'
            $rng.Value2 = $ptr
            $ws.Range($ws.Cells.Item($line, 1), $ws.Cells.Item($line, 5)).Font.Bold = $true
            $ws.Range($ws.Cells.Item($line, 1), $ws.Cells.Item($line, 5)).Interior.Color = 15921906
        }
        $ws.Columns.Item(1).ColumnWidth = 28
        $ws.Columns.Item(2).ColumnWidth = 44
        $ws.Range('C:E').ColumnWidth = 10

        # プロジェクトごとのシート
        foreach ($g in ($Rows | Group-Object Project)) {
            $ws = $wb.Worksheets.Add([Type]::Missing, $wb.Worksheets.Item($wb.Worksheets.Count))
            $ws.Name = Get-SheetName $g.Name $used
            $data = @(); $no = 0
            foreach ($r in $g.Group) {
                $no++
                $data += , @([string]$no, $r.Folder, $r.File, $r.Name, $r.Category, $r.Result, $r.Message)
            }
            $last = Write-Table $ws $Header $data
            $ws.Columns.Item(1).ColumnWidth = 6
            $ws.Columns.Item(2).ColumnWidth = 24
            $ws.Columns.Item(3).ColumnWidth = 32
            $ws.Columns.Item(4).ColumnWidth = 60
            $ws.Columns.Item(5).ColumnWidth = 14
            $ws.Columns.Item(6).ColumnWidth = 9
            $ws.Columns.Item(7).ColumnWidth = 80
            $ws.Range($ws.Cells.Item(2, 7), $ws.Cells.Item($last, 7)).WrapText = $true
            $ws.Range($ws.Cells.Item(1, 1), $ws.Cells.Item($last, 7)).VerticalAlignment = -4160   # 上揃え
            $ws.Range($ws.Cells.Item(1, 1), $ws.Cells.Item($last, 7)).AutoFilter() | Out-Null
            for ($i = 0; $i -lt $data.Count; $i++) {
                if ($data[$i][5] -eq '失敗') { $ws.Cells.Item($i + 2, 6).Interior.Color = 13551615 }   # RGB(255,199,206)。文字「失敗」も併記
            }
            $ws.Activate()
            $xl.ActiveWindow.SplitColumn = 0
            $xl.ActiveWindow.SplitRow = 1
            $xl.ActiveWindow.FreezePanes = $true
        }
        $wb.Worksheets.Item(1).Activate()
        $wb.SaveAs($Xlsx, 51)
        $wb.Close($false)
    }
    finally {
        $xl.Quit()
        [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($xl)
    }
}

function ConvertTo-SafeCell($v) {
    if ($v -is [string] -and $v -match '^[=+\-@]') { return "'" + $v }
    return $v
}

function Export-Csv-Fallback {
    $sumLines = @('項目,値')
    $sumLines += "実行日時,$($Started.ToString('yyyy-MM-dd HH:mm:ss'))"
    $sumLines += "スタック,$Stack"
    $sumLines += "モード,$Mode"
    $sumLines += "判定,$ResultLabel"
    $sumLines += "合計,$Total"
    $sumLines += "成功,$Passed"
    $sumLines += "失敗,$Failed"
    $sumLines += "スキップ,$Skipped"
    $sumLines += "カバレッジ（行）,$(Format-Pct $Cov.Line)"
    $sumLines += "カバレッジ（分岐）,$(Format-Pct $Cov.Branch)"
    [System.IO.File]::WriteAllLines((Join-Path $OutDir 'test-result-summary.csv'), $sumLines, $Utf8Bom)
    $used = New-Object System.Collections.ArrayList
    foreach ($g in ($Rows | Group-Object Project)) {
        $no = 0
        $out = foreach ($r in $g.Group) {
            $no++
            [pscustomobject][ordered]@{
                'No' = $no; 'フォルダ' = (ConvertTo-SafeCell $r.Folder); 'ファイル' = (ConvertTo-SafeCell $r.File)
                '名称' = (ConvertTo-SafeCell $r.Name); 'カテゴリ' = $r.Category; '結果' = $r.Result
                '失敗メッセージ' = (ConvertTo-SafeCell $r.Message)
            }
        }
        $name = Get-SheetName $g.Name $used
        [System.IO.File]::WriteAllLines((Join-Path $OutDir "test-result-$name.csv"), @($out | ConvertTo-Csv -NoTypeInformation), $Utf8Bom)
    }
}

if ($Rows.Count -gt 0) {
    try {
        Export-Excel
        $Produced += 'test-result.xlsx'
    }
    catch {
        Write-Host "[make-test-report] Excel での出力に失敗したため CSV に切り替えます: $($_.Exception.Message)"
        Export-Csv-Fallback
        $Produced += 'test-result-*.csv（UTF-8 BOM 付き。Excel で開けます）'
    }
}

# 失敗テストの一覧が作れないとき（ビルドエラー・JS 構成）は、ログの error 行と末尾を出す
$log = Join-Path $OutDir 'test-result.log'
if ($ResultLabel -ne '成功' -and $ExitCode -ne 0 -and $FailedRows -eq 0 -and (Test-Path -LiteralPath $log)) {
    $all = @(Get-Content -LiteralPath $log -Encoding UTF8)
    $excerpt = @($all | Where-Object { $_ -match '(?i)\berror\b|\bfail(ed|ure)?\b|✗|×' } | Select-Object -First 20)
    [void]$sb.AppendLine('ログの error 行（最大 20 行）と末尾 15 行:')
    foreach ($l in ($excerpt + @('---') + @($all | Select-Object -Last 15))) {
        $v = Protect-Secrets ($l -replace '(?i)((password|passwd|pwd|secret|api[_-]?key|token)["'']?\s*[:=]\s*)\S+', '$1***')
        if ($v.Length -gt 200) { $v = $v.Substring(0, 200) + '...' }
        [void]$sb.AppendLine("  $v")
    }
}

[void]$sb.AppendLine('レポート:')
foreach ($p in $Produced) { [void]$sb.AppendLine("- $OutDir\$p") }
if (Test-Path -LiteralPath (Join-Path $OutDir 'coverage\index.html')) { [void]$sb.AppendLine("- $OutDir\coverage\index.html") }
[void]$sb.AppendLine("- $OutDir\test-result.log")
[System.IO.File]::WriteAllText((Join-Path $OutDir 'summary.txt'), $sb.ToString(), $Utf8Bom)

Write-Host ''
# 失敗の行は先頭の数件だけ出し、残りは summary.txt を参照させる
$shown = 0
foreach ($line in ($sb.ToString() -split "`r?`n")) {
    if ($line.StartsWith('- [')) {
        $shown++
        if ($shown -gt $MaxFailuresOnConsole) { continue }
    }
    Write-Host $line
}
Write-Host "詳細: $(Join-Path $OutDir 'summary.txt')"
if ($NoTests) { exit 3 }
