<!-- Agent 的执行指令在 SKILL.md；本文件面向人类读者 -->

# disk-audit

> 在 Windows 上做一次**只读**磁盘审计：定位空间占用，并把系统关键文件、软件文件、个人数据和清理候选明确分开。

## 它解决什么问题

磁盘清理工具往往只告诉你“哪里很大”，却没有告诉你“能不能删”和“该用什么方式删”。这个 Skill 以本地元数据扫描为基础，输出带理由的 JSON 报告：

- 系统关键位置：不建议直接删除；
- 软件管理位置：应从 Windows“已安装的应用”或原卸载器处理；
- 临时文件、浏览器缓存、崩溃转储、回收站：高置信的清理候选；
- 下载包、旧日志、备份和未知大文件：列为人工复核项；
- 文档、照片、代码和云盘数据：默认视为个人数据，绝不自动清理。

它不会删除文件、清空回收站、执行卸载程序或修改注册表。

## 使用场景

- “C 盘快满了，哪些地方最值得先处理？”
- “这个大文件夹是系统文件、软件文件还是残留？”
- “帮我做一份清理计划，但先不要删任何东西。”

不适用于自动清理或替代备份。文件内容是否真正重要无法由路径规则可靠判断。

## 使用方式

将本目录复制到 Agent 的技能搜索路径后，直接描述需求，或显式调用 `$disk-audit`。

扫描 C 盘的示例：

```powershell
& ".\skills\disk-audit\scripts\Invoke-DiskAudit.ps1" -Path "C:\"
```

默认只保留大文件的单文件明细。要细查一个小目录：

```powershell
& ".\skills\disk-audit\scripts\Invoke-DiskAudit.ps1" -Path "C:\Users\你的用户名\Downloads" -DetailMode AllFiles
```

报告默认保存在 `Documents\DiskAudit`。扫描器不读取文件内容；文件名和路径仅写入本机 JSON 报告。

## 输出内容与双模态呈现

扫描完成后，在 `Documents\DiskAudit` 自动生成双模态成果：
1. **结构化 JSON 报告 (`*.json`)**：包含扫描元数据、按分类统计、目录树聚合与大文件清单。
2. **独立交互式 HTML 仪表盘 (`*.html`)**：零网络依赖的单文件现代暗色看板，内置真实统计生成的 SVG 空间构成图、实时搜索、分类筛选和离线复制降级功能。下游 Skill 卡片只在报告检测到对应分类时出现。

Agent 对话中默认依据 [报告模板规范](references/report-template.md) 输出只含当前报告证据的 Markdown 决策报告。分类代码说明见 [分类规则](references/classification-rules.md)，下游技能协同机制见 [多技能协同规范](references/skill-integrations.md)。

当报告出现 `filesTruncated: true`，表示明细数量超出保护上限，不能将该文件明细视为完整清单。

## 目录结构

```text
disk-audit/
├── README.md
├── SKILL.md
├── agents/openai.yaml
├── references/
│   ├── classification-rules.md
│   ├── report-template.md
│   └── skill-integrations.md
└── scripts/
    ├── Export-DiskAuditHtml.ps1
    └── Invoke-DiskAudit.ps1
```

## 许可

[MIT](../../LICENSE) © 2026 kddsk。本仓库所有技能采用同一许可。
