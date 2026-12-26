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

$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('disk-audit-regression-' + [guid]::NewGuid().ToString('N'))
$scriptDirectory = Split-Path -Parent $PSCommandPath
$auditScript = Join-Path $scriptDirectory 'Invoke-DiskAudit.ps1'
$exportScript = Join-Path $scriptDirectory 'Export-DiskAuditHtml.ps1'
$reportPath = Join-Path $testRoot 'report.json'

try {
    $nodeCacheFile = Join-Path $testRoot 'sample-project\node_modules\dependency\cache.bin'
    $gitDataFile = Join-Path $testRoot 'sample-project\.git\objects\pack\history.pack'
    foreach ($fixturePath in @($nodeCacheFile, $gitDataFile)) {
        $fixtureDirectory = Split-Path -Parent $fixturePath
        [System.IO.Directory]::CreateDirectory($fixtureDirectory) | Out-Null
        [System.IO.File]::WriteAllBytes($fixturePath, (0..1023 | ForEach-Object { 7 }))
    }

    $result = & $auditScript -Path @($testRoot, (Join-Path $testRoot 'sample-project')) -DetailMode AllFiles -MaxFileRecords 100 -Format Html -OutputPath $reportPath
    $report = Get-Content -LiteralPath $result.reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $html = Get-Content -LiteralPath $result.htmlReportPath -Raw -Encoding UTF8
    Assert-Condition ($report.scan.scannedFiles -eq 2) '嵌套目录不得重复计数。'
    Assert-Condition ($report.folders.path -contains (Join-Path $testRoot 'sample-project\node_modules\dependency')) '聚合路径必须保留首字符和正常分隔符。'
    $nodeRecord = @($report.files | Where-Object { $_.path -eq $nodeCacheFile }) | Select-Object -First 1
    $gitRecord = @($report.files | Where-Object { $_.path -eq $gitDataFile }) | Select-Object -First 1

    Assert-Condition -Condition ($nodeRecord.category -eq 'developer-cache-review') -Message 'node_modules 必须被标记为开发者缓存复核项。'
    Assert-Condition -Condition ($nodeRecord.action -eq 'review-project-before-removing') -Message 'node_modules 不得被标记为可直接清理。'
    Assert-Condition -Condition ($gitRecord.category -eq 'repository-data-review') -Message '.git 必须与可再生成缓存分开，作为仓库数据复核项。'
    Assert-Condition -Condition ($html -match '<svg[^>]+id="spaceChart"') -Message 'HTML 报告必须包含实际 SVG 空间占比图。'
    Assert-Condition -Condition ($html -notmatch 'data-skill-card="disk-clean"') -Message '不存在高置信度清理项时，不应显示 disk-clean 卡片。'
    Assert-Condition -Condition ($html -match 'data-skill-card="repo-privacy-hardening"') -Message '发现仓库数据时，应显示 repo-privacy-hardening 卡片。'
    Assert-Condition -Condition ($html -notmatch '__[A-Z_]+__') -Message 'HTML 报告不得保留未替换占位符。'

    $tempFile = Join-Path $testRoot 'sample.tmp'
    [IO.File]::WriteAllText($tempFile, 'test')
    $check = & $auditScript -Path $testRoot -DetailMode AllFiles -Format Json -OutputPath (Join-Path $testRoot 'paths.json')
    $paths = Get-Content -LiteralPath $check.reportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $tempRecord = $paths.files | Where-Object { $_.path -eq $tempFile }
    Assert-Condition ($tempRecord.category -eq 'temporary') '用户临时目录必须正确识别。'

    $quotedReportPath = Join-Path $testRoot ('report' + "'" + '$' + '(unsafe).json')
    $htmlOutputPath = Join-Path $testRoot 'quoted-report.html'
    $maliciousReport = [PSCustomObject]@{
        generatedAtUtc = [datetime]::UtcNow.ToString('o')
        scan = [PSCustomObject]@{
            roots = @($testRoot)
            detailMode = 'AllFiles'
            scannedBytes = 1
            scannedFiles = 1
        }
        summary = @([PSCustomObject]@{ category = 'temporary'; sizeBytes = 1; fileCount = 1 })
        folders = @([PSCustomObject]@{
            path = $testRoot
            category = 'temporary'
            sizeBytes = 1
            fileCount = '<img src=x onerror=alert(1)>'
            confidence = 'high'
            reason = 'test escaped folder count'
        })
        files = @()
    }
    [System.IO.File]::WriteAllText($quotedReportPath, ($maliciousReport | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
    $escapedHtml = & $exportScript -JsonReportPath $quotedReportPath -HtmlOutputPath $htmlOutputPath
    $escapedContent = Get-Content -LiteralPath $escapedHtml.HtmlPath -Raw -Encoding UTF8

    Assert-Condition -Condition ($escapedContent -notmatch '<img src=x onerror=alert\(1\)>') -Message '来自报告的 folder.fileCount 必须被安全编码。'
    Assert-Condition -Condition ($escapedContent -notmatch 'onerror=alert\(1\)') -Message '来自报告的 folder.fileCount 不得被原样嵌入页面。'
    Assert-Condition -Condition ($escapedContent -match '-AuditReportPath &#39;') -Message 'HTML 中复制的报告路径必须使用 PowerShell 单引号字面量。'
    Assert-Condition -Condition ($escapedContent -notmatch '-AuditReportPath &quot;') -Message 'HTML 中复制的报告路径不得使用可插值的双引号。'

    [PSCustomObject]@{
        Passed = $true
        ReportPath = $result.reportPath
        HtmlReportPath = $result.htmlReportPath
    }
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
}
