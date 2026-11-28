<!-- Agent 的执行指令在 SKILL.md；本文件面向人类读者 -->

# disk-clean

> 配合 `disk-audit` 使用的 **Windows 安全磁盘清理治理工具**。支持试运行 (Dry-Run)、空间预估、高置信度分类清理，严禁静默删除与越权删除。

## 特性与安全保障

- **Dry-Run 优先**：默认以只读预览运行，统计拟删除条目与体积，不执行实际删除。
- **与 disk-audit 受控协同**：读取报告后会重新校验类别、真实文件状态、允许根目录和临时文件年龄，不信任报告中的路径或大小字段。
- **系统与个人数据硬隔离**：黑名单拦截 `Windows`、`Program Files`、`Desktop`、`Documents` 等保护区；允许类别还需通过更窄的真实路径白名单。
- **跳过活跃与加锁文件**：清理过程遇到占用文件自动跳过并记录异常，保证系统稳定性。

## 使用示例

### 1. 配合审计报告进行试运行预演

```powershell
& ".\skills\disk-clean\scripts\Invoke-DiskClean.ps1" -AuditReportPath "$env:USERPROFILE\Documents\DiskAudit\disk-audit-latest.json" -DryRun
```

### 2. 确认无误后执行高置信度清理

```powershell
& ".\skills\disk-clean\scripts\Invoke-DiskClean.ps1" -AuditReportPath "$env:USERPROFILE\Documents\DiskAudit\disk-audit-latest.json" -Categories @("temporary", "crash-dump") -Execute
```

`-Execute` 是实际删除的显式安全开关；省略它（即使也省略 `-DryRun`）仍只会返回预览。`-DryRun` 与 `-Execute` 不能同时使用。开发者缓存和 Git 仓库数据不在自动化清理支持范围内；回收站需在明确确认后另行附加 `-Categories @("recycle-bin") -EmptyRecycleBin -Execute`。

## 目录结构

```text
disk-clean/
├── README.md
├── SKILL.md
├── agents/openai.yaml
└── scripts/Invoke-DiskClean.ps1
```

## 许可

[MIT](../../LICENSE) © 2026 kddsk。
