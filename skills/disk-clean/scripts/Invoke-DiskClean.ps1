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
    [System.IO.Path]::Combine($env:USERPROFILE, 'Pictures'),
    [System.IO.Path]::Combine($env:USERPROFILE, 'Music'),
    [System.IO.Path]::Combine($env:USERPROFILE, 'Videos'),
    $env:OneDrive
)
$localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$tempRoots = @(
    [System.IO.Path]::GetTempPath(),
    [System.IO.Path]::Combine($localAppData, 'Temp')
)
$crashDumpRoot = [System.IO.Path]::Combine($localAppData, 'CrashDumps')
$cutoffDate = (Get-Date).AddDays(-$OlderThanDays)
$seenPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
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

    # 祖先联接可能偏离已确认目录，开发依赖和版本历史只供人工复核。
    if ($item.FullName -match '(^|\\)(\.git|node_modules)(\\|$)' -or $item.FullName.StartsWith('\\')) {
        return $false
    }
    $parent = $item.Directory
    while ($null -ne $parent) {
        if (($parent.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
            return $false
        }
        $parent = $parent.Parent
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
            return $item.Extension -eq '.dmp' -and (Test-PathWithin -Candidate $item.FullName -Prefix $crashDumpRoot)
        }
        'browser-cache' {
            if (-not (Test-PathWithin -Candidate $item.FullName -Prefix $localAppData)) {
                return $false
            }
            $relative = $item.FullName.Substring($localAppData.Length).TrimStart('\')
            return $relative -match '^(Google\\Chrome\\User Data|Microsoft\\Edge\\User Data|Mozilla\\Firefox\\Profiles)\\[^\\]+\\(Cache|Code Cache|GPUCache|cache2)\\'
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
    if ($category -eq 'recycle-bin' -or $path -notmatch '^[A-Za-z]:[\\/]') {
        return
    }

    try {
        if (-not (Test-IsAllowedCategoryPath -Path $path -Category $category)) {
            Add-RejectedCandidate -Path $path -Category $category -Reason '路径不在该类别的允许根目录内、不是可删除文件，或临时文件尚未达到年龄阈值。'
            return
        }

        $item = Get-Item -LiteralPath $path -Force -ErrorAction Stop
        if (-not $seenPaths.Add($item.FullName)) { return }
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

if ($EmptyRecycleBin -and $Categories.Count -ne 1) {
    throw '清空回收站必须单独执行，不能与移入回收站混用。'
}
if ($Execute -and -not $AuditReportPath -and -not $EmptyRecycleBin) {
    throw '快速扫描仅提供预览，执行前须提供逐项确认的报告。'
}
if ($AuditReportPath) {
    if (-not (Test-Path -LiteralPath $AuditReportPath -PathType Leaf)) {
        throw "未找到审计报告: $AuditReportPath"
    }

    $json = Get-Content -LiteralPath $AuditReportPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($json.files) {
        foreach ($file in $json.files) {
            if ($Categories -contains $file.category) {
                Add-AuditCandidate -Record $file
            }
        }
    }
} elseif ($Categories -contains 'temporary') {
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
        CandidateBytes = $totalBytes
        EstimatedReclaimBytes = 0
        EstimatedReclaimMB = 0
        CandidateCount = $candidates.Count
        RejectedCandidateCount = $rejectedCandidates.Count
        RejectedCandidates = $rejectedCandidates.ToArray()
        Categories = @($Categories)
        RecycleBinRequested = $recycleBinRequested
        Notice = '候选字节数为逻辑大小。移入回收站后仍占用磁盘空间，清空回收站需单独确认。'
        Candidates = $candidates.ToArray()
        SampleCandidates = @($candidates | Select-Object -First 20)
    }
    return
}

$cleanedBytes = [Int64]0
$cleanedCount = 0
$failedCount = 0
$errors = [System.Collections.Generic.List[object]]::new()

if ($candidates.Count -gt 0) {
    Add-Type -AssemblyName Microsoft.VisualBasic
}
foreach ($item in $candidates) {
    try {
        if (-not (Test-IsAllowedCategoryPath -Path $item.Path -Category $item.Category)) {
            throw '候选路径或文件属性已改变，已停止。'
        }
        if ([System.IO.DriveInfo]::new([IO.Path]::GetPathRoot($item.Path)).DriveType -ne [IO.DriveType]::Fixed) {
            throw '只支持本机固定磁盘上的回收操作。'
        }
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(
            $item.Path, [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
            [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
            [Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)
        $cleanedBytes += $item.SizeBytes
        $cleanedCount++
    }
    catch {
        $failedCount++
        if ($errors.Count -lt 100) {
            $errors.Add([PSCustomObject]@{
                Path = $item.Path
                Error = $_.Exception.Message
            }) | Out-Null
        }
        break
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
    RecycledBytes = $cleanedBytes
    CleanedBytes = $cleanedBytes
    CleanedMB = [Math]::Round($cleanedBytes / 1MB, 2)
    CleanedCount = $cleanedCount
    RejectedCandidateCount = $rejectedCandidates.Count
    RecycleBinEmptied = $recycleBinEmptied
    SkippedOrLockedCount = $failedCount
    Errors = $errors.ToArray()
}
