[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$JsonReportPath,
    [string]$HtmlOutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $JsonReportPath)) {
    throw "未找到 JSON 报告文件: $JsonReportPath"
}

$rawJson = Get-Content -LiteralPath $JsonReportPath -Raw -Encoding UTF8
$report = $rawJson | ConvertFrom-Json

if ([string]::IsNullOrWhiteSpace($HtmlOutputPath)) {
    $parent = [System.IO.Path]::GetDirectoryName($JsonReportPath)
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($JsonReportPath)
    $HtmlOutputPath = [System.IO.Path]::Combine($parent, "$baseName.html")
}

function Format-Bytes {
    param([Int64]$Bytes)
    if ($Bytes -ge 1TB) { return '{0:N2} TB' -f ($Bytes / 1TB) }
    if ($Bytes -ge 1GB) { return '{0:N2} GB' -f ($Bytes / 1GB) }
    if ($Bytes -ge 1MB) { return '{0:N2} MB' -f ($Bytes / 1MB) }
    if ($Bytes -ge 1KB) { return '{0:N2} KB' -f ($Bytes / 1KB) }
    return "$Bytes B"
}

$scannedBytes = [Int64]$report.scan.scannedBytes
$scannedFiles = [Int64]$report.scan.scannedFiles

# Calculate categories
$quickWinCategories = @('temporary', 'recycle-bin', 'browser-cache', 'crash-dump')
$devCacheCategories = @('developer-cache-review', 'developer-cache', 'dev-cache')
$repositoryCategories = @('repository-data-review')
$systemCategories = @('system-protected', 'system-cleanup-review')
$softwareCategories = @('software-managed', 'software-data-review', 'user-app-data-review')

$quickWinsBytes = [Int64]0
$devCacheBytes = [Int64]0
$systemBytes = [Int64]0
$softwareBytes = [Int64]0
$reviewBytes = [Int64]0
$repositoryBytes = [Int64]0
$summarySizeByCategory = @{}

if ($report.summary) {
    foreach ($cat in $report.summary) {
        $cName = [string]$cat.category
        $cSize = [Int64]$cat.sizeBytes
        $summarySizeByCategory[$cName] = $cSize
        if ($quickWinCategories -contains $cName) {
            $quickWinsBytes += $cSize
        } elseif ($devCacheCategories -contains $cName) {
            $devCacheBytes += $cSize
        } elseif ($repositoryCategories -contains $cName) {
            $repositoryBytes += $cSize
            $reviewBytes += $cSize
        } elseif ($systemCategories -contains $cName) {
            $systemBytes += $cSize
        } elseif ($softwareCategories -contains $cName) {
            $softwareBytes += $cSize
        } else {
            $reviewBytes += $cSize
        }
    }
}

function Format-ChartNumber {
    param([double]$Value)
    return $Value.ToString('0.##', [System.Globalization.CultureInfo]::InvariantCulture)
}

$chartItems = @(
    [PSCustomObject]@{ Label = '高置信度候选'; Bytes = $quickWinsBytes; Color = '#10b981' },
    [PSCustomObject]@{ Label = '开发者复核'; Bytes = $devCacheBytes; Color = '#a855f7' },
    [PSCustomObject]@{ Label = '软件与应用'; Bytes = $softwareBytes; Color = '#f59e0b' },
    [PSCustomObject]@{ Label = '系统保护'; Bytes = $systemBytes; Color = '#f43f5e' },
    [PSCustomObject]@{ Label = '其他待复核'; Bytes = $reviewBytes; Color = '#64748b' }
)
$chartTotal = [double]($chartItems | Measure-Object -Property Bytes -Sum).Sum
if ($chartTotal -le 0) {
    $chartTotal = 1
}
$chartSegments = [System.Text.StringBuilder]::new()
$chartLegend = [System.Text.StringBuilder]::new()
$chartOffset = 25.0
foreach ($chartItem in $chartItems) {
    $percentage = ([double]$chartItem.Bytes / $chartTotal) * 100
    if ($percentage -gt 0) {
        $dash = Format-ChartNumber -Value $percentage
        $gap = Format-ChartNumber -Value (100 - $percentage)
        $offset = Format-ChartNumber -Value (-$chartOffset)
        $chartSegments.AppendFormat('<circle cx="50" cy="50" r="42" fill="none" stroke="{0}" stroke-width="12" pathLength="100" stroke-dasharray="{1} {2}" stroke-dashoffset="{3}" transform="rotate(-90 50 50)" />', $chartItem.Color, $dash, $gap, $offset) | Out-Null
        $chartOffset += $percentage
    }
    $chartLegend.AppendFormat('<div class="legend-item"><span class="legend-dot" style="background:{0}"></span><span>{1}</span><strong>{2}</strong></div>', $chartItem.Color, [System.Web.HttpUtility]::HtmlEncode($chartItem.Label), (Format-Bytes -Bytes ([Int64]$chartItem.Bytes))) | Out-Null
}

function New-SkillCard {
    param(
        [string]$CardId,
        [string]$Title,
        [string]$BadgeClass,
        [string]$BadgeText,
        [string]$Description,
        [string]$Command,
        [string]$Prompt
    )

    $commandBlock = ''
    if (-not [string]::IsNullOrWhiteSpace($Command)) {
        $encodedCommand = [System.Web.HttpUtility]::HtmlEncode($Command)
        $commandBlock = '<div class="code-box">{0}</div><div class="btn-group"><button class="btn btn-primary" type="button" data-copy="{0}" data-message="已复制 PowerShell 试运行指令。">📋 复制命令</button>' -f $encodedCommand
    } else {
        $commandBlock = '<div class="btn-group">'
    }

    $encodedPrompt = [System.Web.HttpUtility]::HtmlEncode($Prompt)
    return @"
      <article class="skill-card" data-skill-card="$([System.Web.HttpUtility]::HtmlEncode($CardId))">
        <div class="skill-card-header">
          <span class="skill-card-title">$([System.Web.HttpUtility]::HtmlEncode($Title))</span>
          <span class="badge $BadgeClass">$([System.Web.HttpUtility]::HtmlEncode($BadgeText))</span>
        </div>
        <div class="skill-card-desc">$([System.Web.HttpUtility]::HtmlEncode($Description))</div>
        $commandBlock
          <button class="btn" type="button" data-copy="$encodedPrompt" data-message="已复制 Agent 提示词。">💬 复制 Agent Prompt</button>
        </div>
      </article>
"@
}

$skillCards = [System.Text.StringBuilder]::new()
$observedQuickWinCategories = @($quickWinCategories | Where-Object { $summarySizeByCategory.ContainsKey($_) -and ([Int64]$summarySizeByCategory[$_] -gt 0) })
if ($observedQuickWinCategories.Count -gt 0) {
    $fileCleanCategories = @($observedQuickWinCategories | Where-Object { $_ -ne 'recycle-bin' })
    $cleanCommand = ''
    $description = '检测到 ' + (Format-Bytes -Bytes $quickWinsBytes) + ' 的高置信度候选；所有后续动作均需用户单独确认。'
    if ($fileCleanCategories.Count -gt 0) {
        $categoriesLiteral = '@(' + (($fileCleanCategories | ForEach-Object { "'$_'" }) -join ', ') + ')'
        $quotedReportPath = "'" + $JsonReportPath.Replace("'", "''") + "'"
        $cleanCommand = '& ".\skills\disk-clean\scripts\Invoke-DiskClean.ps1" -AuditReportPath ' + $quotedReportPath + ' -Categories ' + $categoriesLiteral + ' -DryRun'
        $description += ' 复制的命令仅生成文件清单，不会删除文件。'
    }
    if ($observedQuickWinCategories -contains 'recycle-bin') {
        $description += ' 回收站不按单文件预演；仅在用户单独确认后，使用 recycle-bin 与 -EmptyRecycleBin 处理。'
    }
    $prompt = '请调用 $disk-clean，读取最新 disk-audit 报告，仅对 ' + ($fileCleanCategories -join '、') + ' 执行 -DryRun，并列出候选项供我确认。'
    if ($observedQuickWinCategories -contains 'recycle-bin') {
        $prompt += ' 回收站请单独说明其不可逐文件预演，并等待我的明确确认。'
    }
    $skillCards.Append((New-SkillCard -CardId 'disk-clean' -Title '🧹 disk-clean：高置信度候选试运行' -BadgeClass 'badge-success' -BadgeText '受控试运行' -Description $description -Command $cleanCommand -Prompt $prompt)) | Out-Null
}

if ($repositoryBytes -gt 0) {
    $description = '检测到 ' + (Format-Bytes -Bytes $repositoryBytes) + ' 的 Git 仓库数据；它包含提交历史，不属于可自动删除缓存。'
    $prompt = '请调用 $repo-privacy-hardening，对审计报告中标记为 repository-data-review 的仓库先做敏感信息与历史大文件审查，再决定归档或维护。'
    $skillCards.Append((New-SkillCard -CardId 'repo-privacy-hardening' -Title '🔒 repo-privacy-hardening：仓库维护前审查' -BadgeClass 'badge-purple' -BadgeText '先审查' -Description $description -Command '' -Prompt $prompt)) | Out-Null
}

$skillSection = ''
if ($skillCards.Length -gt 0) {
    $skillSection = '<section><h2 class="section-title">⚡ 按检测结果生成的协同建议</h2><div class="skill-cards-grid">' + $skillCards.ToString() + '</div></section>'
}

$htmlTemplate = @'
<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>磁盘空间深度审计与决策看板 - Disk Audit Report</title>
  <style>
    :root {
      --bg: #090d16;
      --card-bg: rgba(21, 28, 44, 0.75);
      --card-border: rgba(255, 255, 255, 0.08);
      --text: #f3f4f6;
      --text-muted: #94a3b8;
      --primary: #38bdf8;
      --success: #10b981;
      --warning: #f59e0b;
      --danger: #f43f5e;
      --purple: #a855f7;
      --accent-glow: rgba(56, 189, 248, 0.15);
    }
    * { box-sizing: border-box; margin: 0; padding: 0; }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
      background-color: var(--bg);
      background-image:
        radial-gradient(at 0% 0%, rgba(56, 189, 248, 0.12) 0px, transparent 50%),
        radial-gradient(at 100% 100%, rgba(168, 85, 247, 0.1) 0px, transparent 50%);
      color: var(--text);
      line-height: 1.6;
      padding: 32px 24px;
      min-height: 100vh;
    }
    .container { max-width: 1360px; margin: 0 auto; }

    /* Header */
    header {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 16px;
      padding: 24px 32px;
      margin-bottom: 24px;
      backdrop-filter: blur(12px);
      box-shadow: 0 8px 32px rgba(0,0,0,0.3);
      display: flex;
      justify-content: space-between;
      align-items: center;
      flex-wrap: wrap;
      gap: 16px;
    }
    .header-title h1 {
      font-size: 24px;
      font-weight: 700;
      display: flex;
      align-items: center;
      gap: 12px;
      color: #fff;
    }
    .header-title p {
      color: var(--text-muted);
      font-size: 14px;
      margin-top: 4px;
    }
    .badge {
      font-size: 12px;
      font-weight: 600;
      padding: 4px 10px;
      border-radius: 9999px;
      text-transform: uppercase;
      letter-spacing: 0.5px;
    }
    .badge-primary { background: rgba(56,189,248,0.2); color: var(--primary); border: 1px solid rgba(56,189,248,0.3); }
    .badge-success { background: rgba(16,185,129,0.2); color: var(--success); border: 1px solid rgba(16,185,129,0.3); }
    .badge-warning { background: rgba(245,158,11,0.2); color: var(--warning); border: 1px solid rgba(245,158,11,0.3); }
    .badge-danger { background: rgba(244,63,94,0.2); color: var(--danger); border: 1px solid rgba(244,63,94,0.3); }
    .badge-purple { background: rgba(168,85,247,0.2); color: var(--purple); border: 1px solid rgba(168,85,247,0.3); }

    /* KPI Grid */
    .kpi-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(210px, 1fr));
      gap: 16px;
      margin-bottom: 24px;
    }
    .kpi-card {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 14px;
      padding: 20px;
      backdrop-filter: blur(8px);
      transition: transform 0.2s ease, border-color 0.2s ease;
    }
    .kpi-card:hover {
      transform: translateY(-2px);
      border-color: rgba(255,255,255,0.2);
    }
    .kpi-label {
      font-size: 13px;
      color: var(--text-muted);
      font-weight: 500;
      display: flex;
      align-items: center;
      gap: 8px;
    }
    .kpi-value {
      font-size: 26px;
      font-weight: 700;
      margin-top: 8px;
      color: #fff;
    }
    .kpi-sub {
      font-size: 12px;
      color: var(--text-muted);
      margin-top: 4px;
    }
    .overview-grid {
      display: grid;
      grid-template-columns: minmax(280px, 0.8fr) minmax(0, 1.2fr);
      gap: 16px;
      margin-bottom: 24px;
    }
    .chart-card {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 14px;
      padding: 20px;
      backdrop-filter: blur(8px);
    }
    .chart-layout {
      display: flex;
      align-items: center;
      gap: 20px;
      flex-wrap: wrap;
    }
    .space-chart { width: 180px; height: 180px; flex: 0 0 180px; }
    .chart-center-label { fill: #fff; font-size: 7px; font-weight: 700; text-anchor: middle; }
    .chart-center-sub { fill: var(--text-muted); font-size: 4px; text-anchor: middle; }
    .chart-legend { flex: 1 1 190px; display: grid; gap: 8px; }
    .legend-item { display: flex; align-items: center; gap: 8px; font-size: 12px; color: var(--text-muted); }
    .legend-item strong { margin-left: auto; color: #fff; font-size: 12px; }
    .legend-dot { width: 9px; height: 9px; border-radius: 999px; flex: 0 0 auto; }

    /* Skills Grid */
    .section-title {
      font-size: 18px;
      font-weight: 600;
      margin: 28px 0 16px 0;
      display: flex;
      align-items: center;
      gap: 8px;
      color: #fff;
    }
    .skill-cards-grid {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(380px, 1fr));
      gap: 16px;
      margin-bottom: 28px;
    }
    .skill-card {
      background: rgba(30, 41, 67, 0.7);
      border: 1px solid rgba(168, 85, 247, 0.3);
      border-radius: 14px;
      padding: 20px;
      position: relative;
      overflow: hidden;
    }
    .skill-card::before {
      content: "";
      position: absolute;
      top: 0; left: 0; right: 0; height: 3px;
      background: linear-gradient(90deg, #a855f7, #38bdf8);
    }
    .skill-card-header {
      display: flex;
      justify-content: space-between;
      align-items: center;
      margin-bottom: 12px;
    }
    .skill-card-title {
      font-size: 15px;
      font-weight: 600;
      color: #fff;
    }
    .skill-card-desc {
      font-size: 13px;
      color: var(--text-muted);
      margin-bottom: 14px;
    }
    .code-box {
      background: rgba(0,0,0,0.4);
      border: 1px solid rgba(255,255,255,0.06);
      border-radius: 8px;
      padding: 10px 12px;
      font-family: Consolas, monospace;
      font-size: 12px;
      color: #38bdf8;
      word-break: break-all;
      margin-bottom: 12px;
    }
    .btn-group {
      display: flex;
      gap: 8px;
    }
    .btn {
      background: rgba(255,255,255,0.08);
      border: 1px solid rgba(255,255,255,0.15);
      color: #fff;
      padding: 6px 12px;
      border-radius: 6px;
      font-size: 12px;
      cursor: pointer;
      font-weight: 500;
      display: inline-flex;
      align-items: center;
      gap: 6px;
      transition: all 0.2s ease;
    }
    .btn:hover {
      background: rgba(255,255,255,0.18);
      border-color: rgba(255,255,255,0.3);
    }
    .btn-primary {
      background: rgba(56, 189, 248, 0.2);
      border-color: rgba(56, 189, 248, 0.4);
      color: var(--primary);
    }
    .btn-primary:hover {
      background: rgba(56, 189, 248, 0.35);
    }

    /* Tabs and Table Controls */
    .controls {
      display: flex;
      justify-content: space-between;
      align-items: center;
      flex-wrap: wrap;
      gap: 12px;
      margin-bottom: 16px;
    }
    .tab-nav {
      display: flex;
      gap: 8px;
      flex-wrap: wrap;
    }
    .tab-btn {
      background: rgba(255,255,255,0.05);
      border: 1px solid var(--card-border);
      color: var(--text-muted);
      padding: 8px 14px;
      border-radius: 8px;
      font-size: 13px;
      cursor: pointer;
      transition: all 0.2s ease;
    }
    .tab-btn.active, .tab-btn:hover {
      background: rgba(56, 189, 248, 0.15);
      color: #fff;
      border-color: rgba(56, 189, 248, 0.3);
    }
    .search-box {
      position: relative;
    }
    .search-box input {
      background: rgba(0, 0, 0, 0.3);
      border: 1px solid var(--card-border);
      border-radius: 8px;
      padding: 8px 14px;
      color: #fff;
      font-size: 13px;
      width: 240px;
      outline: none;
      transition: border-color 0.2s;
    }
    .search-box input:focus {
      border-color: var(--primary);
    }

    /* Table */
    .table-container {
      background: var(--card-bg);
      border: 1px solid var(--card-border);
      border-radius: 14px;
      overflow: hidden;
      backdrop-filter: blur(8px);
      box-shadow: 0 4px 20px rgba(0,0,0,0.2);
    }
    .table-scroll { overflow-x: auto; }
    table {
      width: 100%;
      min-width: 820px;
      border-collapse: collapse;
      text-align: left;
      font-size: 13px;
    }
    th {
      background: rgba(15, 23, 42, 0.6);
      padding: 12px 16px;
      color: var(--text-muted);
      font-weight: 600;
      border-bottom: 1px solid var(--card-border);
      white-space: nowrap;
    }
    td {
      padding: 12px 16px;
      border-bottom: 1px solid rgba(255,255,255,0.04);
      color: #e2e8f0;
      vertical-align: middle;
    }
    tr:hover td {
      background: rgba(255,255,255,0.02);
    }
    .path-col {
      font-family: Consolas, monospace;
      font-size: 12px;
      word-break: break-all;
      max-width: 480px;
    }
    .size-col {
      font-weight: 600;
      white-space: nowrap;
    }

    /* Toast Notification */
    #toast {
      position: fixed;
      bottom: 24px;
      right: 24px;
      background: #10b981;
      color: #fff;
      padding: 10px 18px;
      border-radius: 8px;
      font-size: 13px;
      font-weight: 600;
      box-shadow: 0 4px 16px rgba(0,0,0,0.4);
      opacity: 0;
      transform: translateY(20px);
      transition: all 0.3s ease;
      pointer-events: none;
      z-index: 9999;
    }
    #toast.show {
      opacity: 1;
      transform: translateY(0);
    }
    @media (max-width: 760px) {
      body { padding: 16px 12px; }
      header { padding: 20px; }
      .header-title h1 { font-size: 20px; }
      .overview-grid { grid-template-columns: 1fr; }
      .skill-cards-grid { grid-template-columns: 1fr; }
      .search-box, .search-box input { width: 100%; }
      .controls { align-items: stretch; }
      .tab-nav { overflow-x: auto; flex-wrap: nowrap; padding-bottom: 4px; }
      .tab-btn { white-space: nowrap; }
    }
  </style>
</head>
<body>
  <div class="container">
    <header>
      <div class="header-title">
        <h1>💽 磁盘空间深度审计与决策看板</h1>
        <p>扫描根路径: <strong>__ROOTS__</strong> ｜ 模式: <strong>__DETAIL_MODE__</strong> ｜ 耗时: <strong>__TIMESTAMP__</strong></p>
      </div>
      <div>
        <span class="badge badge-success">只读合规安全扫描</span>
        <span class="badge badge-primary">建议随检测结果生成</span>
      </div>
    </header>

    <!-- KPI Grid -->
    <div class="kpi-grid">
      <div class="kpi-card">
        <div class="kpi-label"><span>📊</span> 已扫描总容量</div>
        <div class="kpi-value" style="color: var(--primary);">__TOTAL_SCANNED__</div>
        <div class="kpi-sub">共 __TOTAL_FILES__ 个文件</div>
      </div>
      <div class="kpi-card">
        <div class="kpi-label"><span>🟢</span> 高置信度清理候选</div>
        <div class="kpi-value" style="color: var(--success);">__QUICK_WINS__</div>
        <div class="kpi-sub">仍需试运行与单独确认</div>
      </div>
      <div class="kpi-card">
        <div class="kpi-label"><span>🟣</span> 开发者与构建缓存</div>
        <div class="kpi-value" style="color: var(--purple);">__DEV_CACHE__</div>
        <div class="kpi-sub">仅作工程与工具使用状态复核</div>
      </div>
      <div class="kpi-card">
        <div class="kpi-label"><span>🟡</span> 软件安装与应用数据</div>
        <div class="kpi-value" style="color: var(--warning);">__SOFTWARE__</div>
        <div class="kpi-sub">Program Files 与 AppData</div>
      </div>
      <div class="kpi-card">
        <div class="kpi-label"><span>🔴</span> 系统底层只读保护</div>
        <div class="kpi-value" style="color: var(--danger);">__SYSTEM_PROTECTED__</div>
        <div class="kpi-sub">WinSxS、页面文件、还原点</div>
      </div>
    </div>

    <section class="overview-grid">
      <div class="chart-card">
        <h2 class="section-title" style="margin-top: 0;">📈 空间构成</h2>
        <div class="chart-layout">
          <svg id="spaceChart" class="space-chart" viewBox="0 0 100 100" role="img" aria-label="按治理分类汇总的空间占比图">
            <circle cx="50" cy="50" r="42" fill="none" stroke="rgba(255,255,255,0.08)" stroke-width="12" />
            __CHART_SEGMENTS__
            <text x="50" y="48" class="chart-center-label">__TOTAL_SCANNED__</text>
            <text x="50" y="56" class="chart-center-sub">已扫描容量</text>
          </svg>
          <div class="chart-legend">__CHART_LEGEND__</div>
        </div>
      </div>
      <div class="chart-card">
        <h2 class="section-title" style="margin-top: 0;">🛡️ 读取边界</h2>
        <p class="kpi-sub">分类仅基于路径、扩展名和元数据，不读取文件内容。高置信度只表示路径规则可靠，删除前仍需经过下游技能试运行和单独确认。</p>
        <p class="kpi-sub" style="margin-top: 12px;">开发者缓存与 Git 仓库数据均默认要求人工复核；系统与软件目录不会被报告标记为可直接删除。</p>
      </div>
    </section>

    __SKILL_SECTION__

    <!-- Data Tables Navigation -->
    <div class="section-title">📋 磁盘占用与治理分类明细表</div>
    <div class="controls">
      <div class="tab-nav">
        <button class="tab-btn active" onclick="filterCategory('all', this)">全部项目 (__TOTAL_ROWS__)</button>
        <button class="tab-btn" onclick="filterCategory('quick-wins', this)">🟢 闪电释放</button>
        <button class="tab-btn" onclick="filterCategory('dev-cache', this)">🟣 开发者缓存</button>
        <button class="tab-btn" onclick="filterCategory('software', this)">🟡 软件与应用</button>
        <button class="tab-btn" onclick="filterCategory('system', this)">🔴 系统保护区</button>
        <button class="tab-btn" onclick="filterCategory('large-files', this)">📜 超大文件</button>
      </div>
      <div class="search-box">
        <input type="text" id="searchInput" placeholder="🔍 实时搜索路径或分类..." oninput="handleSearch()">
      </div>
    </div>

    <div class="table-container"><div class="table-scroll">
      <table id="dataTable">
        <thead>
          <tr>
            <th>分类</th>
            <th>路径 / 目标</th>
            <th>占用大小</th>
            <th>文件数</th>
            <th>置信度</th>
            <th>判定理由与建议操作</th>
          </tr>
        </thead>
        <tbody id="tableBody">
          __TABLE_ROWS__
        </tbody>
      </table>
    </div></div>
  </div>

  <div id="toast">已成功复制到剪贴板！</div>

  <script>
    let currentFilter = 'all';
    function copyText(text, msg) {
      if (navigator.clipboard && window.isSecureContext) {
        navigator.clipboard.writeText(text).then(() => showToast(msg || '已成功复制！')).catch(() => fallbackCopy(text, msg));
        return;
      }
      fallbackCopy(text, msg);
    }
    function fallbackCopy(text, msg) {
      const input = document.createElement('textarea');
      input.value = text;
      input.setAttribute('readonly', '');
      input.style.position = 'fixed';
      input.style.opacity = '0';
      document.body.appendChild(input);
      input.select();
      const copied = document.execCommand('copy');
      input.remove();
      showToast(copied ? (msg || '已成功复制！') : '浏览器拒绝复制，请手动复制命令。');
    }
    function showToast(msg) {
      const toast = document.getElementById('toast');
      toast.innerText = msg;
      toast.classList.add('show');
      setTimeout(() => toast.classList.remove('show'), 2000);
    }
    function filterCategory(cat, btn) {
      currentFilter = cat;
      document.querySelectorAll('.tab-btn').forEach(b => b.classList.remove('active'));
      if (btn) btn.classList.add('active');
      handleSearch();
    }
    function handleSearch() {
      const query = document.getElementById('searchInput').value.toLowerCase();
      const rows = document.querySelectorAll('#tableBody tr');
      rows.forEach(row => {
        const cat = row.getAttribute('data-cat') || '';
        const text = row.innerText.toLowerCase();
        let matchCat = (currentFilter === 'all') ||
          (currentFilter === 'quick-wins' && (cat === 'temporary' || cat === 'recycle-bin' || cat === 'browser-cache' || cat === 'crash-dump')) ||
          (currentFilter === 'dev-cache' && (cat.includes('developer') || cat.includes('dev'))) ||
          (currentFilter === 'software' && (cat.includes('software') || cat.includes('app-data'))) ||
          (currentFilter === 'system' && cat.includes('system')) ||
          (currentFilter === 'large-files' && row.getAttribute('data-is-file') === 'true');

        let matchQuery = !query || text.includes(query);
        row.style.display = (matchCat && matchQuery) ? '' : 'none';
      });
    }
    document.querySelectorAll('[data-copy]').forEach(button => {
      button.addEventListener('click', () => copyText(button.dataset.copy, button.dataset.message));
    });
  </script>
</body>
</html>
'@

# Generate Table Rows from folders and files
$rowSb = [System.Text.StringBuilder]::new()
$rowCount = 0

# Folders
if ($report.folders) {
    foreach ($f in $report.folders) {
        $rowCount++
        $cat = [string]$f.category
        $sizeStr = Format-Bytes -Bytes ([Int64]$f.sizeBytes)
        $badgeClass = 'badge-primary'
        if ($quickWinCategories -contains $cat) { $badgeClass = 'badge-success' }
        elseif ($systemCategories -contains $cat) { $badgeClass = 'badge-danger' }
        elseif ($softwareCategories -contains $cat) { $badgeClass = 'badge-warning' }
        elseif ($devCacheCategories -contains $cat) { $badgeClass = 'badge-purple' }

        $folderFileCount = 0
        try {
            $folderFileCount = [Int64]$f.fileCount
        }
        catch {
            $folderFileCount = 0
        }

        $rowSb.AppendFormat(
            '<tr data-cat="{0}" data-is-file="false"><td><span class="badge {1}">{0}</span></td><td class="path-col">{2}</td><td class="size-col">{3}</td><td>{4}</td><td>{5}</td><td>{6}</td></tr>',
            [System.Web.HttpUtility]::HtmlEncode($cat),
            $badgeClass,
            [System.Web.HttpUtility]::HtmlEncode($f.path),
            $sizeStr,
            $folderFileCount,
            [System.Web.HttpUtility]::HtmlEncode($f.confidence),
            [System.Web.HttpUtility]::HtmlEncode($f.reason)
        ) | Out-Null
    }
}

# Top Files
if ($report.files) {
    foreach ($fl in ($report.files | Select-Object -First 100)) {
        $rowCount++
        $cat = [string]$fl.category
        $sizeStr = Format-Bytes -Bytes ([Int64]$fl.sizeBytes)
        $badgeClass = 'badge-primary'
        if ($quickWinCategories -contains $cat) { $badgeClass = 'badge-success' }
        elseif ($systemCategories -contains $cat) { $badgeClass = 'badge-danger' }
        elseif ($softwareCategories -contains $cat) { $badgeClass = 'badge-warning' }
        elseif ($devCacheCategories -contains $cat) { $badgeClass = 'badge-purple' }

        $rowSb.AppendFormat(
            '<tr data-cat="{0}" data-is-file="true"><td><span class="badge {1}">文件: {0}</span></td><td class="path-col">{2}</td><td class="size-col">{3}</td><td>1</td><td>{4}</td><td>{5}</td></tr>',
            [System.Web.HttpUtility]::HtmlEncode($cat),
            $badgeClass,
            [System.Web.HttpUtility]::HtmlEncode($fl.path),
            $sizeStr,
            [System.Web.HttpUtility]::HtmlEncode($fl.confidence),
            [System.Web.HttpUtility]::HtmlEncode($fl.reason)
        ) | Out-Null
    }
}

# 填充页面中的受控占位符
$htmlContent = $htmlTemplate `
    -replace '__ROOTS__', [System.Web.HttpUtility]::HtmlEncode(($report.scan.roots -join ', ')) `
    -replace '__DETAIL_MODE__', [System.Web.HttpUtility]::HtmlEncode($report.scan.detailMode) `
    -replace '__TIMESTAMP__', [System.Web.HttpUtility]::HtmlEncode($report.generatedAtUtc) `
    -replace '__TOTAL_SCANNED__', (Format-Bytes -Bytes $scannedBytes) `
    -replace '__TOTAL_FILES__', ('{0:N0}' -f $scannedFiles) `
    -replace '__QUICK_WINS__', (Format-Bytes -Bytes $quickWinsBytes) `
    -replace '__DEV_CACHE__', (Format-Bytes -Bytes $devCacheBytes) `
    -replace '__SOFTWARE__', (Format-Bytes -Bytes $softwareBytes) `
    -replace '__SYSTEM_PROTECTED__', (Format-Bytes -Bytes $systemBytes) `
    -replace '__CHART_SEGMENTS__', $chartSegments.ToString() `
    -replace '__CHART_LEGEND__', $chartLegend.ToString() `
    -replace '__SKILL_SECTION__', $skillSection `
    -replace '__TOTAL_ROWS__', $rowCount `
    -replace '__TABLE_ROWS__', $rowSb.ToString()

[System.IO.File]::WriteAllText($HtmlOutputPath, $htmlContent, [System.Text.UTF8Encoding]::new($false))

[PSCustomObject]@{
    HtmlPath = $HtmlOutputPath
    GeneratedRows = $rowCount
    SizeBytes = (Get-Item -LiteralPath $HtmlOutputPath).Length
}
