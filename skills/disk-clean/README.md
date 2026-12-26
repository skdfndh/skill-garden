<!-- Agent 的执行指令在 SKILL.md；本文件面向人类读者 -->

# disk-clean

> 配合 `disk-audit` 使用的 **Windows 安全磁盘清理治理工具**。支持试运行 (Dry-Run)、空间预估、高置信度分类清理，严禁静默删除与越权删除。

## 特性与安全保障

- **Dry-Run 优先**：默认以只读预览运行，统计拟删除条目与体积，不执行实际删除。
- **与 disk-audit 受控协同**：读取报告后会重新校验类别、真实文件状态、允许根目录和临时文件年龄，不信任报告中的路径或大小字段。
- **系统与个人数据硬隔离**：黑名单拦截 `Windows`、`Program Files`、`Desktop`、`Documents` 等保护区；允许类别还需通过更窄的真实路径白名单。
- **移入回收站**。执行前复核完整的 `Candidates` 清单和类别。回收失败时停止并返回错误，已移入文件的逻辑大小计入 `RecycledBytes`。

## 使用示例

### 1. 配合审计报告进行试运行预演

```powershell
& ".\skills\disk-clean\scripts\Invoke-DiskClean.ps1" -AuditReportPath "$env:USERPROFILE\Documents\DiskAudit\disk-audit-latest.json" -DryRun
```

### 2. 逐项确认同一报告的全部候选后移入回收站

```powershell
& ".\skills\disk-clean\scripts\Invoke-DiskClean.ps1" -AuditReportPath "$env:USERPROFILE\Documents\DiskAudit\disk-audit-latest.json" -Categories @("temporary", "crash-dump") -Execute
```

`-Execute` 是实际操作的显式开关；省略它（即使也省略 `-DryRun`）仍只会返回预览。`-DryRun` 与 `-Execute` 不能同时使用。开发者缓存和 Git 仓库数据不在自动化清理支持范围内；回收站需在明确确认后另行附加 `-Categories @("recycle-bin") -EmptyRecycleBin -Execute`。

## 目录结构

```text
disk-clean/
├── README.md
├── SKILL.md
├── agents/openai.yaml
└── scripts/
    ├── Invoke-DiskClean.ps1
    └── Test-DiskCleanSafety.ps1
```

## 许可

[MIT](../../LICENSE) © 2026 kddsk。
