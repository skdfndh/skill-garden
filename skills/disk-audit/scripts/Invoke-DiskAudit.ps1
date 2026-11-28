[CmdletBinding()]
param(
    [string[]]$Path = @($env:SystemDrive),
    [ValidateSet('Summary', 'LargeFiles', 'AllFiles')]
    [string]$DetailMode = 'LargeFiles',
    [ValidateRange(1, 16)]
    [int]$MaxDepth = 4,
    [ValidateRange(1, 1048576)]
    [int]$MinFileSizeMB = 100,
    [ValidateRange(1, 1000000)]
    [int]$MaxFileRecords = 50000,
    [ValidateRange(1, 36500)]
    [int]$StaleDays = 90,
    [ValidateSet('Json', 'Html', 'All')]
    [string]$Format = 'All',
    [string]$OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-Classification {
    param(
        [string]$Category,
        [string]$Value,
        [string]$Action,
        [string]$Priority,
        [string]$Confidence,
        [string]$Reason
    )

    [PSCustomObject]@{
        category = $Category
        value = $Value
        action = $Action
        priority = $Priority
        confidence = $Confidence
        reason = $Reason
    }
}

function Test-PathWithin {
    param(
        [string]$Candidate,
        [string]$Prefix
    )

    if ([string]::IsNullOrWhiteSpace($Prefix)) {
        return $false
    }

    $normalizedPrefix = $Prefix.TrimEnd('\\')
    if ($normalizedPrefix -match '^[A-Za-z]:$') {
        $normalizedPrefix = $normalizedPrefix + '\\'
    }

    if ($Candidate.Equals($normalizedPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }

    $separatorPrefix = $normalizedPrefix
    if (-not $separatorPrefix.EndsWith('\\')) {
        $separatorPrefix = $separatorPrefix + '\\'
    }

    return $Candidate.StartsWith($separatorPrefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Add-ScanError {
    param(
        [string]$FailedPath,
        [string]$Message
    )

    $script:SkippedCount++
    if ($script:ScanErrors.Count -lt 200) {
        $script:ScanErrors.Add([PSCustomObject]@{
            path = $FailedPath
            message = $Message
        }) | Out-Null
    }
}

function Get-OptionalPropertyValue {
    param(
        [object]$Object,
        [string]$Name
    )

    $property = $Object.PSObject.Properties[$Name]
    if ($null -eq $property) {
        return $null
    }

    return $property.Value
}

function Get-InstalledApplications {
    $locations = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $applications = [System.Collections.Generic.List[object]]::new()

    foreach ($location in $locations) {
        try {
            $entries = Get-ItemProperty -Path $location -ErrorAction SilentlyContinue
            foreach ($entry in $entries) {
                $displayName = Get-OptionalPropertyValue -Object $entry -Name 'DisplayName'
                if ([string]::IsNullOrWhiteSpace($displayName)) {
                    continue
                }

                $version = Get-OptionalPropertyValue -Object $entry -Name 'DisplayVersion'
                $publisher = Get-OptionalPropertyValue -Object $entry -Name 'Publisher'
                $installLocation = Get-OptionalPropertyValue -Object $entry -Name 'InstallLocation'
                $identity = '{0}|{1}|{2}' -f $displayName, $version, $publisher
                if ($seen.Add($identity)) {
                    $applications.Add([PSCustomObject]@{
                        name = $displayName
                        version = $version
                        publisher = $publisher
                        installLocation = $installLocation
                    }) | Out-Null
                }
            }
        }
        catch {
            Add-ScanError -FailedPath $location -Message $_.Exception.Message
        }
    }

    return @($applications | Sort-Object -Property name)
}

function Resolve-Classification {
    param(
        [string]$TargetPath,
        [datetime]$LastWriteUtc
    )

    $leafName = [System.IO.Path]::GetFileName($TargetPath)
    $extension = [System.IO.Path]::GetExtension($TargetPath).ToLowerInvariant()
    $normalized = $TargetPath.ToLowerInvariant()
    $ageDays = ([datetime]::UtcNow - $LastWriteUtc).TotalDays
    $isRootCriticalFile = $false
    if (($script:CriticalRootFiles -contains $leafName.ToLowerInvariant()) -and (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.SystemDrive)) {
        $parent = [System.IO.Path]::GetDirectoryName($TargetPath)
        $isRootCriticalFile = $parent.TrimEnd('\\').Equals($script:AuditPaths.SystemDrive.TrimEnd('\\'), [System.StringComparison]::OrdinalIgnoreCase)
    }

    if ($isRootCriticalFile) {
        return New-Classification -Category 'system-protected' -Value 'system-essential' -Action 'do-not-delete-directly' -Priority 'none' -Confidence 'high' -Reason 'known system file at volume root'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.Windows) {
        $windowsTemp = Join-Path $script:AuditPaths.Windows 'Temp'
        $updateDownload = Join-Path $script:AuditPaths.Windows 'SoftwareDistribution\Download'
        if ((Test-PathWithin -Candidate $TargetPath -Prefix $windowsTemp) -or (Test-PathWithin -Candidate $TargetPath -Prefix $updateDownload)) {
            return New-Classification -Category 'system-cleanup-review' -Value 'rebuildable-system-data' -Action 'use-windows-storage-cleanup' -Priority 'high' -Confidence 'high' -Reason 'known Windows cleanup location'
        }

        return New-Classification -Category 'system-protected' -Value 'system-essential' -Action 'do-not-delete-directly' -Priority 'none' -Confidence 'high' -Reason 'path under Windows directory'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.RecycleBin) {
        return New-Classification -Category 'recycle-bin' -Value 'recoverable-user-data' -Action 'empty-through-recycle-bin-ui' -Priority 'high' -Confidence 'high' -Reason 'path under recycle bin'
    }

    if ((Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.UserTemp) -or (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.LocalTemp)) {
        return New-Classification -Category 'temporary' -Value 'rebuildable-user-data' -Action 'review-then-clean' -Priority 'high' -Confidence 'high' -Reason 'path under user temporary directory'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.CrashDumps) {
        return New-Classification -Category 'crash-dump' -Value 'diagnostic-data' -Action 'review-then-clean' -Priority 'high' -Confidence 'high' -Reason 'path under crash dump directory'
    }

    $isBrowserProfile = ($normalized.Contains('\\google\\chrome\\user data\\') -or $normalized.Contains('\\microsoft\\edge\\user data\\') -or $normalized.Contains('\\mozilla\\firefox\\profiles\\'))
    $isCachePath = ($normalized.Contains('\\cache\\') -or $normalized.Contains('\\code cache\\') -or $normalized.Contains('\\gpucache\\') -or $normalized.Contains('\\cache2\\'))
    if ($isBrowserProfile -and $isCachePath) {
        return New-Classification -Category 'browser-cache' -Value 'rebuildable-user-data' -Action 'clean-through-browser-settings' -Priority 'high' -Confidence 'high' -Reason 'known browser cache location'
    }

    $isRepositoryData = $normalized -match '(^|\\)\.git(\\|$)'
    if ($isRepositoryData) {
        return New-Classification -Category 'repository-data-review' -Value 'source-history-and-repository-data' -Action 'review-repository-before-archive-or-maintenance' -Priority 'none' -Confidence 'high' -Reason 'path under a Git repository metadata directory'
    }

    $developerCacheRoots = @(
        (Join-Path $userProfile '.nuget\packages'),
        (Join-Path $userProfile '.npm'),
        (Join-Path $localAppData 'npm-cache'),
        (Join-Path $localAppData 'pip\Cache'),
        (Join-Path $userProfile '.cache\pip'),
        (Join-Path $userProfile '.gradle\caches')
    )
    $isNodeModules = $normalized -match '(^|\\)node_modules(\\|$)'
    $isDeveloperCache = $isNodeModules
    foreach ($cacheRoot in $developerCacheRoots) {
        if (Test-PathWithin -Candidate $TargetPath -Prefix $cacheRoot) {
            $isDeveloperCache = $true
            break
        }
    }
    if ($isDeveloperCache) {
        $reason = if ($isNodeModules) { 'dependency tree under node_modules; verify the project is unused before rebuilding' } else { 'known developer package cache; verify active tool use before clearing' }
        return New-Classification -Category 'developer-cache-review' -Value 'rebuildable-developer-cache-or-dependency' -Action 'review-project-before-removing' -Priority 'medium' -Confidence 'high' -Reason $reason
    }

    if ((Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.ProgramFiles) -or (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.ProgramFilesX86)) {
        return New-Classification -Category 'software-managed' -Value 'application-binary-or-data' -Action 'uninstall-through-app-manager' -Priority 'none' -Confidence 'high' -Reason 'path under Program Files'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.ProgramData) {
        return New-Classification -Category 'software-data-review' -Value 'shared-application-data' -Action 'verify-app-status-before-cleaning' -Priority 'none' -Confidence 'high' -Reason 'path under ProgramData'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.LocalAppData) {
        return New-Classification -Category 'user-app-data-review' -Value 'user-application-data' -Action 'clean-through-owning-app-or-review' -Priority 'none' -Confidence 'high' -Reason 'path under LocalAppData'
    }

    if (Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.RoamingAppData) {
        return New-Classification -Category 'user-app-data-review' -Value 'roaming-application-data' -Action 'clean-through-owning-app-or-review' -Priority 'none' -Confidence 'high' -Reason 'path under RoamingAppData'
    }

    $installerExtensions = @('.exe', '.msi', '.msix', '.msixbundle', '.zip', '.7z', '.rar', '.iso', '.cab')
    if ((Test-PathWithin -Candidate $TargetPath -Prefix $script:AuditPaths.Downloads) -and ($installerExtensions -contains $extension) -and ($ageDays -ge $script:StaleDays)) {
        return New-Classification -Category 'download-installer-review' -Value 'replaceable-download' -Action 'confirm-installed-or-unneeded-then-recycle' -Priority 'medium' -Confidence 'medium' -Reason 'old installer or archive under Downloads'
    }

    $personalFolders = @($script:AuditPaths.Desktop, $script:AuditPaths.Documents, $script:AuditPaths.Pictures, $script:AuditPaths.Music, $script:AuditPaths.Videos, $script:AuditPaths.OneDrive)
    foreach ($personalFolder in $personalFolders) {
        if (Test-PathWithin -Candidate $TargetPath -Prefix $personalFolder) {
            return New-Classification -Category 'personal-data' -Value 'user-owned-content' -Action 'manual-review-and-backup-first' -Priority 'none' -Confidence 'high' -Reason 'path under known personal data folder'
        }
    }

    $staleExtensions = @('.tmp', '.dmp', '.log', '.etl', '.bak', '.old')
    if (($staleExtensions -contains $extension) -and ($ageDays -ge $script:StaleDays)) {
        return New-Classification -Category 'stale-file-review' -Value 'possibly-rebuildable-data' -Action 'manual-review-then-recycle' -Priority 'medium' -Confidence 'medium' -Reason 'old file with cleanup-associated extension'
    }

    return New-Classification -Category 'unknown-review' -Value 'unknown' -Action 'manual-review' -Priority 'none' -Confidence 'low' -Reason 'no conservative rule matched'
}

function Get-AggregateFolder {
    param(
        [string]$FilePath,
        [string]$RootPath,
        [int]$Depth
    )

    $rootPrefix = $RootPath.TrimEnd('\\')
    if ($rootPrefix -match '^[A-Za-z]:$') {
        $rootPrefix = $rootPrefix + '\\'
    }
    else {
        $rootPrefix = $rootPrefix + '\\'
    }

    $relativePath = $FilePath.Substring($rootPrefix.Length)
    $relativeDirectory = Split-Path -Path $relativePath -Parent
    if ([string]::IsNullOrWhiteSpace($relativeDirectory)) {
        return $RootPath
    }

    $parts = @($relativeDirectory -split '\\' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $partCount = [Math]::Min($parts.Count, $Depth)
    $folderParts = @($parts[0..($partCount - 1)])
    $basePath = $RootPath.TrimEnd('\\')
    if ($basePath -match '^[A-Za-z]:$') {
        $basePath = $basePath + '\\'
    }

    return Join-Path $basePath ($folderParts -join '\\')
}

function Get-FilePathStream {
    param([string]$RootPath)

    $pending = [System.Collections.Generic.Stack[string]]::new()
    $pending.Push($RootPath)

    while ($pending.Count -gt 0) {
        $current = $pending.Pop()
        try {
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($current)) {
                try {
                    $attributes = [System.IO.File]::GetAttributes($entry)
                    if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                        continue
                    }

                    if (($attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
                        $pending.Push($entry)
                    }
                    else {
                        Write-Output $entry
                    }
                }
                catch {
                    Add-ScanError -FailedPath $entry -Message $_.Exception.Message
                }
            }
        }
        catch {
            Add-ScanError -FailedPath $current -Message $_.Exception.Message
        }
    }
}

$systemDrive = [Environment]::GetEnvironmentVariable('SystemDrive')
if ([string]::IsNullOrWhiteSpace($systemDrive)) {
    $systemDrive = [System.IO.Path]::GetPathRoot($env:windir)
}
$systemDrive = $systemDrive.TrimEnd('\\')
$userProfile = [Environment]::GetFolderPath([Environment+SpecialFolder]::UserProfile)
$localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
$roamingAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::ApplicationData)
$tempPath = [System.IO.Path]::GetTempPath().TrimEnd('\\')

$script:AuditPaths = [PSCustomObject]@{
    SystemDrive = $systemDrive
    Windows = $env:windir
    ProgramFiles = $env:ProgramFiles
    ProgramFilesX86 = ${env:ProgramFiles(x86)}
    ProgramData = $env:ProgramData
    RecycleBin = Join-Path $systemDrive '$Recycle.Bin'
    UserTemp = $tempPath
    LocalTemp = Join-Path $localAppData 'Temp'
    CrashDumps = Join-Path $localAppData 'CrashDumps'
    LocalAppData = $localAppData
    RoamingAppData = $roamingAppData
    Downloads = Join-Path $userProfile 'Downloads'
    Desktop = Join-Path $userProfile 'Desktop'
    Documents = Join-Path $userProfile 'Documents'
    Pictures = Join-Path $userProfile 'Pictures'
    Music = Join-Path $userProfile 'Music'
    Videos = Join-Path $userProfile 'Videos'
    OneDrive = Join-Path $userProfile 'OneDrive'
}
$script:CriticalRootFiles = @('bootmgr', 'bootnxt', 'pagefile.sys', 'swapfile.sys', 'hiberfil.sys')
$script:StaleDays = $StaleDays
$script:ScanErrors = [System.Collections.Generic.List[object]]::new()
$script:SkippedCount = 0
$script:FileRecordsTruncated = $false

$resolvedRoots = [System.Collections.Generic.List[string]]::new()
$rootSet = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($requestedPath in $Path) {
    try {
        $item = Get-Item -LiteralPath $requestedPath -Force -ErrorAction Stop
        if (-not $item.PSIsContainer) {
            throw 'Scan targets must be directories or volume roots.'
        }

        if ($rootSet.Add($item.FullName)) {
            $resolvedRoots.Add($item.FullName) | Out-Null
        }
    }
    catch {
        Add-ScanError -FailedPath $requestedPath -Message $_.Exception.Message
    }
}

if ($resolvedRoots.Count -eq 0) {
    throw 'No valid scan target was available.'
}

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $reportDirectory = Join-Path (Join-Path $userProfile 'Documents') 'DiskAudit'
    $OutputPath = Join-Path $reportDirectory ('disk-audit-' + $timestamp + '.json')
}

$OutputPath = [System.IO.Path]::GetFullPath($OutputPath)
if (Test-Path -LiteralPath $OutputPath) {
    throw 'The output report already exists. Choose a new OutputPath.'
}

$outputDirectory = [System.IO.Path]::GetDirectoryName($OutputPath)
if (-not (Test-Path -LiteralPath $outputDirectory)) {
    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

$folderMap = @{}
$fileRecords = [System.Collections.Generic.List[object]]::new()
$scannedFiles = [Int64]0
$scannedBytes = [Int64]0
$largeFileThreshold = [Int64]$MinFileSizeMB * 1MB

foreach ($rootPath in $resolvedRoots) {
    foreach ($filePath in Get-FilePathStream -RootPath $rootPath) {
        try {
            $fileInfo = [System.IO.FileInfo]::new($filePath)
            $sizeBytes = [Int64]$fileInfo.Length
            $lastWriteUtc = $fileInfo.LastWriteTimeUtc
            $classification = Resolve-Classification -TargetPath $filePath -LastWriteUtc $lastWriteUtc
            $aggregateFolder = Get-AggregateFolder -FilePath $filePath -RootPath $rootPath -Depth $MaxDepth
            $folderKey = $aggregateFolder + '|' + $classification.category

            if (-not $folderMap.ContainsKey($folderKey)) {
                $folderMap[$folderKey] = [PSCustomObject]@{
                    path = $aggregateFolder
                    category = $classification.category
                    value = $classification.value
                    action = $classification.action
                    priority = $classification.priority
                    confidence = $classification.confidence
                    reason = $classification.reason
                    sizeBytes = [Int64]0
                    fileCount = [Int64]0
                }
            }

            $folderMap[$folderKey].sizeBytes = [Int64]($folderMap[$folderKey].sizeBytes + $sizeBytes)
            $folderMap[$folderKey].fileCount = [Int64]($folderMap[$folderKey].fileCount + 1)
            $scannedFiles++
            $scannedBytes = [Int64]($scannedBytes + $sizeBytes)

            $shouldRecord = ($DetailMode -eq 'AllFiles') -or (($DetailMode -eq 'LargeFiles') -and ($sizeBytes -ge $largeFileThreshold))
            if ($shouldRecord) {
                if ($fileRecords.Count -lt $MaxFileRecords) {
                    $fileRecords.Add([PSCustomObject]@{
                        path = $filePath
                        sizeBytes = $sizeBytes
                        lastWriteUtc = $lastWriteUtc.ToString('o')
                        category = $classification.category
                        value = $classification.value
                        action = $classification.action
                        priority = $classification.priority
                        confidence = $classification.confidence
                        reason = $classification.reason
                    }) | Out-Null
                }
                else {
                    $script:FileRecordsTruncated = $true
                }
            }
        }
        catch {
            Add-ScanError -FailedPath $filePath -Message $_.Exception.Message
        }
    }
}

$folders = @($folderMap.Values | Sort-Object -Property @{ Expression = 'sizeBytes'; Descending = $true }, path)
$categorySummary = @(
    $folders | Group-Object -Property category | ForEach-Object {
        $groupSize = [Int64]0
        $groupFiles = [Int64]0
        foreach ($entry in $_.Group) {
            $groupSize = [Int64]($groupSize + $entry.sizeBytes)
            $groupFiles = [Int64]($groupFiles + $entry.fileCount)
        }

        [PSCustomObject]@{
            category = $_.Name
            sizeBytes = $groupSize
            fileCount = $groupFiles
        }
    } | Sort-Object -Property @{ Expression = 'sizeBytes'; Descending = $true }
)

$report = [PSCustomObject]@{
    schemaVersion = '1.0'
    generatedAtUtc = [datetime]::UtcNow.ToString('o')
    scan = [PSCustomObject]@{
        roots = @($resolvedRoots)
        detailMode = $DetailMode
        maxDepth = $MaxDepth
        minFileSizeMB = $MinFileSizeMB
        scannedFiles = $scannedFiles
        scannedBytes = $scannedBytes
        skippedEntries = $script:SkippedCount
        filesTruncated = $script:FileRecordsTruncated
        metadataOnly = $true
    }
    summary = $categorySummary
    folders = $folders
    files = @($fileRecords | Sort-Object -Property @{ Expression = 'sizeBytes'; Descending = $true }, path)
    installedApplications = @(Get-InstalledApplications)
    errors = @($script:ScanErrors)
}

$json = $report | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($OutputPath, $json, [System.Text.UTF8Encoding]::new($false))

$htmlPath = $null
if ($Format -in @('Html', 'All')) {
    $exporterScript = Join-Path $PSScriptRoot 'Export-DiskAuditHtml.ps1'
    if (Test-Path -LiteralPath $exporterScript) {
        $htmlResult = & $exporterScript -JsonReportPath $OutputPath
        $htmlPath = $htmlResult.HtmlPath
    }
}

[PSCustomObject]@{
    reportPath = $OutputPath
    htmlReportPath = $htmlPath
    scannedFiles = $scannedFiles
    scannedBytes = $scannedBytes
    folderRecords = $folders.Count
    fileRecords = $fileRecords.Count
    filesTruncated = $script:FileRecordsTruncated
    skippedEntries = $script:SkippedCount
}
