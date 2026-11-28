[CmdletBinding()]
param(
    [string]$AuditReportPath,
    [ValidateSet('temporary', 'recycle-bin', 'browser-cache', 'crash-dump')]
    [string[]]$Categories = @('temporary', 'crash-dump'),
    [ValidateSet('QuickWins', 'AuditReport')]
    [string]$Target = 'QuickWins',
    [ValidateRange(1, 36500)]
    [int]$OlderThanDays = 1,
    [switch]$DryRun,
    [switch]$Execute,
    [switch]$EmptyRecycleBin
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$BlockedPrefixes = @(
    $env:SystemRoot,
    [System.IO.Path]::Combine($env:SystemDrive, 'Program Files'),
    [System.IO.Path]::Combine($env:SystemDrive, 'Program Files (x86)'),
    [System.IO.Path]::Combine($env:SystemDrive, 'System Volume Information'),
    [System.IO.Path]::Combine($env:SystemDrive, '$Recycle.Bin'),
    [System.IO.Path]::Combine($env:USERPROFILE, 'Desktop'),
    [System.IO.Path]::Combine($env:USERPROFILE, 'Documents'),
    [System.IO.Path]::Combine($env:USERPROFILE, 'Pictures')
)
$localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$tempRoots = @(
    [System.IO.Path]::GetTempPath(),
    [System.IO.Path]::Combine($localAppData, 'Temp')
)
$crashDumpRoot = [System.IO.Path]::Combine($localAppData, 'CrashDumps')
$cutoffDate = (Get-Date).AddDays(-$OlderThanDays)
$candidates = [System.Collections.Generic.List[object]]::new()
$rejectedCandidates = [System.Collections.Generic.List[object]]::new()

function Test-PathWithin {
    param(
        [string]$Candidate,
        [string]$Prefix
    )

    if ([string]::IsNullOrWhiteSpace($Candidate) -or [string]::IsNullOrWhiteSpace($Prefix)) {
        return $false
    }

    $normalizedCandidate = [System.IO.Path]::GetFullPath($Candidate).TrimEnd('\')
    $normalizedPrefix = [System.IO.Path]::GetFullPath($Prefix).TrimEnd('\')
    if ($normalizedCandidate.Equals($normalizedPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    return $normalizedCandidate.StartsWith($normalizedPrefix + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-IsProtectedPath {
    param([string]$Path)

    foreach ($prefix in $BlockedPrefixes) {
        if (Test-PathWithin -Candidate $Path -Prefix $prefix) {
            return $true
        }
    }
    return $false
}

function Add-RejectedCandidate {
    param(
        [string]$Path,
        [string]$Category,
        [string]$Reason
    )

    if ($rejectedCandidates.Count -lt 20) {
        $rejectedCandidates.Add([PSCustomObject]@{
            Path = $Path
            Category = $Category
            Reason = $Reason
        }) | Out-Null
    }
}

function Test-IsAllowedCategoryPath {
    param(
        [string]$Path,
        [string]$Category
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $false
    }

    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
        return $false
    }

    if (Test-IsProtectedPath -Path $item.FullName) {
        return $false
    }

    switch ($Category) {
        'temporary' {
            foreach ($tempRoot in $tempRoots) {
                if (Test-PathWithin -Candidate $item.FullName -Prefix $tempRoot) {
                    return $item.LastWriteTime -lt $cutoffDate
                }
            }
            return $false
        }
        'crash-dump' {
            return Test-PathWithin -Candidate $item.FullName -Prefix $crashDumpRoot
        }
        'browser-cache' {
            $normalized = $item.FullName.ToLowerInvariant()
            $isBrowserProfile = ($normalized.Contains('\google\chrome\user data\') -or $normalized.Contains('\microsoft\edge\user data\') -or $normalized.Contains('\mozilla\firefox\profiles\'))
            $isCachePath = ($normalized.Contains('\cache\') -or $normalized.Contains('\code cache\') -or $normalized.Contains('\gpucache\') -or $normalized.Contains('\cache2\'))
            return $isBrowserProfile -and $isCachePath
        }
        default {
            return $false
        }
    }
}

function Add-AuditCandidate {
    param([object]$Record)

    $path = [string]$Record.path
    $category = [string]$Record.category
    if ($category -eq 'recycle-bin') {
        return
    }

    try {
        if (-not (Test-IsAllowedCategoryPath -Path $path -Category $category)) {
            Add-RejectedCandidate -Path $path -Category $category -Reason '路径不在该类别的允许根目录内、不是可删除文件，或临时文件尚未达到年龄阈值。'
            return
        }

        $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
        $candidates.Add([PSCustomObject]@{
            Path = $item.FullName
            SizeBytes = [Int64]$item.Length
            Category = $category
            Reason = [string]$Record.reason
            IsDirectory = $false
        }) | Out-Null
    }
    catch {
        Add-RejectedCandidate -Path $path -Category $category -Reason $_.Exception.Message
    }
}

if ($DryRun -and $Execute) {
    throw '-DryRun 与 -Execute 不能同时使用。'
}

if ($Target -eq 'AuditReport' -and [string]::IsNullOrWhiteSpace($AuditReportPath)) {
    throw 'Target AuditReport 必须提供 -AuditReportPath。'
}

if ($EmptyRecycleBin -and -not ($Categories -contains 'recycle-bin')) {
    throw '-EmptyRecycleBin 只能与 recycle-bin 类别一起使用。'
}

if ($AuditReportPath) {
    if (-not (Test-Path -LiteralPath $AuditReportPath -PathType Leaf)) {
        throw "未找到审计报告: $AuditReportPath"
    }

    $json = Get-Content -LiteralPath $AuditReportPath -Raw | ConvertFrom-Json
    if ($json.files) {
        foreach ($file in $json.files) {
            if ($Categories -contains $file.category) {
                Add-AuditCandidate -Record $file
            }
        }
    }
} else {
    $tempDir = [System.IO.Path]::GetTempPath().TrimEnd('\')
    if (Test-Path -LiteralPath $tempDir -PathType Container) {
        Get-ChildItem -LiteralPath $tempDir -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
            if (Test-IsAllowedCategoryPath -Path $_.FullName -Category 'temporary') {
                $candidates.Add([PSCustomObject]@{
                    Path = $_.FullName
                    SizeBytes = [Int64]$_.Length
                    Category = 'temporary'
                    Reason = '用户临时目录中的过期文件'
                    IsDirectory = $false
                }) | Out-Null
            }
        }
    }
}

$totalBytes = [Int64]0
foreach ($candidate in $candidates) {
    $totalBytes += $candidate.SizeBytes
}

$recycleBinRequested = $Categories -contains 'recycle-bin'
if (-not $Execute) {
    [PSCustomObject]@{
        Mode = 'DryRun'
        EstimatedReclaimBytes = $totalBytes
        EstimatedReclaimMB = [Math]::Round($totalBytes / 1MB, 2)
        CandidateCount = $candidates.Count
        RejectedCandidateCount = $rejectedCandidates.Count
        RejectedCandidates = @($rejectedCandidates)
        Categories = @($Categories)
        RecycleBinRequested = $recycleBinRequested
        Notice = '此为试运行预览模式，未执行实际删除。确认清理请在独立操作中显式添加 -Execute；回收站需同时添加 -EmptyRecycleBin。'
        SampleCandidates = @($candidates | Select-Object -First 20)
    }
    return
}

$cleanedBytes = [Int64]0
$cleanedCount = 0
$failedCount = 0
$errors = [System.Collections.Generic.List[object]]::new()

foreach ($item in $candidates) {
    try {
        if (Test-Path -LiteralPath $item.Path -PathType Leaf) {
            Remove-Item -LiteralPath $item.Path -Force -ErrorAction Stop
            $cleanedBytes += $item.SizeBytes
            $cleanedCount++
        }
    }
    catch {
        $failedCount++
        if ($errors.Count -lt 100) {
            $errors.Add([PSCustomObject]@{
                Path = $item.Path
                Error = $_.Exception.Message
            }) | Out-Null
        }
    }
}

$recycleBinEmptied = $false
if ($recycleBinRequested -and $EmptyRecycleBin) {
    try {
        Clear-RecycleBin -Force -ErrorAction Stop
        $recycleBinEmptied = $true
    }
    catch {
        $failedCount++
        if ($errors.Count -lt 100) {
            $errors.Add([PSCustomObject]@{
                Path = 'RecycleBin'
                Error = $_.Exception.Message
            }) | Out-Null
        }
    }
}

[PSCustomObject]@{
    Mode = 'Executed'
    CleanedBytes = $cleanedBytes
    CleanedMB = [Math]::Round($cleanedBytes / 1MB, 2)
    CleanedCount = $cleanedCount
    RejectedCandidateCount = $rejectedCandidates.Count
    RecycleBinEmptied = $recycleBinEmptied
    SkippedOrLockedCount = $failedCount
    Errors = @($errors)
}
