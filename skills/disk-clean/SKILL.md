---
name: disk-clean
description: "在 Windows 上核对磁盘审计报告，预览临时文件、崩溃转储和浏览器缓存，按确认清单移入回收站。清空回收站须单独确认。"
---

# 磁盘治理与清理 (Disk Clean)

在执行任何删除操作前，必须先有 `disk-audit` 的审计报告或明确受限的目标范围。清理始终以安全可逆和人工授权为第一准则。

## 铁律与安全红线

- **严禁擅自执行破坏性删除**：默认仅生成预览。先用 `-DryRun` 展示候选路径、数量、体积与拒绝项；用户单独明确授权后，才可用 `-Execute` 执行。`-DryRun` 与 `-Execute` 互斥。
- **绝对保护禁区**：
  - `system-protected` 分类下的任何文件（如 `Windows`、`WinSxS`、`pagefile.sys`、`hiberfil.sys`、引导分区、系统还原点）。
  - `personal-data` 分类下的任何文件（如 `Desktop`、`Documents`、`Pictures`、云盘同步盘、代码仓库源文件）。
- **软件管理优先**：属于 `software-managed` 的应用目录，禁止直接通过文件系统删除，必须引导用户使用系统卸载器（`ms-settings:appsfeatures`）。

## 清理支持范围

仅允许对以下高置信度类别执行自动化清理：
1. `temporary`：当前用户的 `%TEMP%` 或 `AppData\Local\Temp` 中超过 24 小时未修改的真实文件。
2. `recycle-bin`：单独确认后通过 `-EmptyRecycleBin` 清空；它不按报告逐文件删除，也不能预估回收空间。
3. `browser-cache`：已关闭浏览器的已识别缓存目录；被锁定文件会保留并记录。
4. `crash-dump`：崩溃转储文件（`*.dmp`）。

`developer-cache-review` 和 `repository-data-review` 仅供人工判断，不接受为自动化清理类别；即使用户希望处理，也应先确认工程和工具状态，并使用相应的包管理器、容器工具或归档流程。

## 执行流程

### 步骤 1：试运行与清单预演 (Dry-Run)

优先读取 `disk-audit` 生成的 JSON 报告：

```powershell
& "<本技能目录>\scripts\Invoke-DiskClean.ps1" -AuditReportPath "<报告路径.json>" -Categories @("temporary", "recycle-bin", "crash-dump") -DryRun
```

若没有审计报告，可对当前用户临时目录执行预览：

```powershell
& "<本技能目录>\scripts\Invoke-DiskClean.ps1" -Target QuickWins -DryRun
```

### 步骤 2：向用户汇报待清理清单

向用户展示结构化汇总：
- 拟清理类别与具体路径
- 文件总数与预估释放空间
- 是否存在可能被锁定的活跃文件
- 使用完整的 `Candidates` 逐项核对。`SampleCandidates` 最多显示 20 项。沿用用户对具体目标的明确确认，部分确认时只使用包含获准项目的报告。

### 步骤 3：获得授权后执行

执行前按同一报告和类别再次试运行，核对完整清单与确认范围。清单有变化时重新确认。只将确认的文件移入回收站，遇到回收失败立即停止，报告失败项。执行时显式追加 `-Execute` 参数执行：

```powershell
& "<本技能目录>\scripts\Invoke-DiskClean.ps1" -AuditReportPath "<报告路径.json>" -Categories @("temporary", "crash-dump") -Execute
```

若用户单独确认清空回收站，才可在命令中使用 `-Categories @("recycle-bin") -EmptyRecycleBin -Execute`。逐项核对回收站记录和原路径，报告移入的逻辑大小和失败项目。实际释放空间以操作前后卷空闲容量为准。
