[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Condition {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('disk-clean-regression-' + [guid]::NewGuid().ToString('N'))
$reportPath = Join-Path $testRoot 'synthetic-audit.json'
$cleanScript = Join-Path (Split-Path -Parent $PSCommandPath) 'Invoke-DiskClean.ps1'
$safePath = Join-Path $testRoot 'safe-temporary-file.tmp'
$testCacheRoot = Join-Path $env:LOCALAPPDATA ('disk-clean-safety-' + [guid]::NewGuid().ToString('N'))
$unsafePath = Join-Path $testCacheRoot 'forged-temporary-file.tmp'
$crashDumpPath = Join-Path $env:LOCALAPPDATA ('CrashDumps\disk-clean-regression-' + [guid]::NewGuid().ToString('N') + '.dmp')
$directoryPath = Join-Path $testRoot 'not-a-file'
$windowsChild = Join-Path $env:SystemRoot 'Temp\disk-clean-regression.tmp'
$programFilesChild = Join-Path $env:ProgramFiles 'Example\disk-clean-regression.tmp'
$documentsChild = Join-Path $env:USERPROFILE 'Documents\disk-clean-regression.tmp'

try {
    [System.IO.Directory]::CreateDirectory($testRoot) | Out-Null
    [System.IO.Directory]::CreateDirectory($testCacheRoot) | Out-Null
    [System.IO.Directory]::CreateDirectory((Split-Path -Parent $crashDumpPath)) | Out-Null
    [System.IO.Directory]::CreateDirectory($directoryPath) | Out-Null
    [System.IO.File]::WriteAllBytes($safePath, (0..1023 | ForEach-Object { 1 }))
    [System.IO.File]::WriteAllBytes($unsafePath, (0..511 | ForEach-Object { 2 }))
    [System.IO.File]::WriteAllBytes($crashDumpPath, (0..255 | ForEach-Object { 3 }))
    [System.IO.File]::SetLastWriteTime($safePath, (Get-Date).AddDays(-2))
    $report = [PSCustomObject]@{
        files = @(
            [PSCustomObject]@{ path = $safePath; sizeBytes = 1024; category = 'temporary'; reason = 'test safe candidate' },
            [PSCustomObject]@{ path = $crashDumpPath; sizeBytes = 256; category = 'crash-dump'; reason = 'test safe crash dump' },
            [PSCustomObject]@{ path = $unsafePath; sizeBytes = 512; category = 'temporary'; reason = 'test forged outside temporary root' },
            [PSCustomObject]@{ path = $directoryPath; sizeBytes = 0; category = 'temporary'; reason = 'test directory disguised as file' },
            [PSCustomObject]@{ path = $windowsChild; sizeBytes = 2048; category = 'temporary'; reason = 'test protected Windows child' },
            [PSCustomObject]@{ path = $programFilesChild; sizeBytes = 4096; category = 'temporary'; reason = 'test protected Program Files child' },
            [PSCustomObject]@{ path = $documentsChild; sizeBytes = 8192; category = 'temporary'; reason = 'test protected Documents child' }
        )
    }
    [System.IO.File]::WriteAllText($reportPath, ($report | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

    $result = & $cleanScript -AuditReportPath $reportPath -Categories @('temporary', 'crash-dump') -DryRun
    $candidatePaths = @($result.SampleCandidates | ForEach-Object { $_.Path })

    Assert-Condition -Condition ($result.CandidateCount -eq 2) -Message '只有位于类别允许根目录内的真实文件才能进入清理候选。'
    Assert-Condition -Condition ($candidatePaths -contains $safePath) -Message '受保护范围外的候选应保留给 Dry-Run 预览。'
    Assert-Condition -Condition ($candidatePaths -contains $crashDumpPath) -Message '真实 CrashDumps 文件应保留给 Dry-Run 预览。'
    Assert-Condition -Condition ($candidatePaths -notcontains $unsafePath) -Message '伪造分类的普通路径不得进入清理候选。'
    Assert-Condition -Condition ($candidatePaths -notcontains $directoryPath) -Message '目录不得伪装为可删除文件。'
    Assert-Condition -Condition ($candidatePaths -notcontains $windowsChild) -Message 'Windows 子目录必须被拒绝。'
    Assert-Condition -Condition ($candidatePaths -notcontains $programFilesChild) -Message 'Program Files 子目录必须被拒绝。'
    Assert-Condition -Condition ($candidatePaths -notcontains $documentsChild) -Message 'Documents 子目录必须被拒绝。'

    Assert-Condition ($result.Candidates.Count -eq 2) '必须提供完整候选。'
    Assert-Condition ($result.CandidateBytes -eq 1280 -and $result.EstimatedReclaimBytes -eq 0) '回收文件大小不能当作已释放空间。'
    $binPreview = & $cleanScript -Categories @('recycle-bin') -DryRun
    Assert-Condition ($binPreview.CandidateCount -eq 0) '仅选回收站时不得附带临时文件。'
    $mixedRejected = $false
    try {
        & $cleanScript -Categories @('recycle-bin','temporary') -EmptyRecycleBin -DryRun | Out-Null
    }
    catch { $mixedRejected = $true }
    Assert-Condition $mixedRejected '清空回收站须独立执行。'

    $missingReportRejected = $false
    try {
        & $cleanScript -AuditReportPath (Join-Path $testRoot 'missing-report.json') -DryRun | Out-Null
    }
    catch {
        $missingReportRejected = $true
    }
    Assert-Condition -Condition $missingReportRejected -Message '指定但不存在的审计报告必须终止，而不能回退扫描系统临时目录。'

    $executePreview = & $cleanScript -AuditReportPath $reportPath -Categories @('browser-cache') -Execute
    Assert-Condition -Condition ($executePreview.Mode -eq 'Executed') -Message '真实清理模式必须要求显式的 -Execute 参数。'
    Assert-Condition -Condition ($executePreview.CleanedCount -eq 0) -Message '测试不应删除不存在的候选文件。'

    $dryRunExecuteRejected = $false
    try {
        & $cleanScript -AuditReportPath $reportPath -Categories @('browser-cache') -DryRun -Execute | Out-Null
    }
    catch {
        $dryRunExecuteRejected = $true
    }
    Assert-Condition -Condition $dryRunExecuteRejected -Message '-DryRun 与 -Execute 不得同时执行。'

    $invalidAgeRejected = $false
    try {
        & $cleanScript -AuditReportPath $reportPath -OlderThanDays 0 -DryRun | Out-Null
    }
    catch {
        $invalidAgeRejected = $true
    }
    Assert-Condition -Condition $invalidAgeRejected -Message '清理年龄阈值不得低于 1 天。'

    $missingAuditTargetRejected = $false
    try {
        & $cleanScript -Target AuditReport -DryRun | Out-Null
    }
    catch {
        $missingAuditTargetRejected = $true
    }
    Assert-Condition -Condition $missingAuditTargetRejected -Message 'AuditReport 目标必须提供审计报告。'

    $developerCategoryRejected = $false
    try {
        & $cleanScript -AuditReportPath $reportPath -Categories @('developer-cache-review') -DryRun | Out-Null
    }
    catch {
        $developerCategoryRejected = $true
    }
    Assert-Condition -Condition $developerCategoryRejected -Message '开发者缓存复核项不得成为 disk-clean 的自动化删除类别。'

    [PSCustomObject]@{ Passed = $true; CandidateCount = $result.CandidateCount }
}
finally {
    if (Test-Path -LiteralPath $testRoot) {
        $resolved = (Resolve-Path -LiteralPath $testRoot).ProviderPath
        if ((Split-Path -Parent $resolved) -ne ([IO.Path]::GetTempPath()).TrimEnd([char]92) -or
            ((Get-Item -LiteralPath $resolved -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw '临时测试目录位置异常。'
        }
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $testCacheRoot) {
        $resolved = (Resolve-Path -LiteralPath $testCacheRoot).ProviderPath
        if ((Split-Path -Parent $resolved) -ne ($env:LOCALAPPDATA).TrimEnd([char]92) -or
            ((Get-Item -LiteralPath $resolved -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw '临时测试目录位置异常。'
        }
        Remove-Item -LiteralPath $testCacheRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $crashDumpPath) {
        Remove-Item -LiteralPath $crashDumpPath -Force -ErrorAction SilentlyContinue
    }
}
