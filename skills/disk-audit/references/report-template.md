# 磁盘审计报告模板规范

本规范用于把 `disk-audit` 生成的 JSON 转换为 Markdown 决策报告。所有容量、路径、数量、分类和联动建议都必须来自当前报告；不得使用示例数字、臆测的软件名称或未在报告中出现的路径。

## 必须先核验的字段

- 报告路径、`scan.roots`、`detailMode`、`scannedFiles`、`scannedBytes`、`skippedEntries` 与 `filesTruncated`；
- `summary` 中每一个分类的 `sizeBytes` 和 `fileCount`；
- `folders` 与 `files` 中对应项的路径、理由、置信度和建议动作；
- `errors`。若不为空，需要说明未扫描范围以及结论局限。

`filesTruncated: true` 只表示文件明细截断；目录聚合仍可用于宏观统计，但不能据此声称已列出全部候选文件。

## 报告结构

### 1. 扫描范围与边界

使用以下格式，并填入报告中的实际值：

> 审计范围：`<scan.roots>` ｜ 模式：`<scan.detailMode>` ｜ 已扫描：`<scan.scannedFiles>` 个文件、`<scan.scannedBytes>` ｜ 跳过：`<scan.skippedEntries>` 项 ｜ 明细：`完整/已截断`

明确说明：本技能只读取元数据，不读取内容，也没有执行删除、卸载、回收站清空或注册表修改。

### 2. 价值与风险总览

按 `summary` 的真实大小分组并排序。使用以下判定，避免把“可替代”误写成“已获删除许可”：

| 报告分类 | 价值/风险表述 | 建议通道 |
| --- | --- | --- |
| `system-protected` | 系统核心，禁止手动删除 | 仅说明 Windows 官方设置或工具；不要生成执行命令 |
| `system-cleanup-review` | 系统可清理区域，仍需系统工具核验 | Windows 存储设置、磁盘清理或管理员批准的官方工具 |
| `software-managed` | 已安装软件资产，不能按目录删除 | Windows“已安装的应用”或原卸载器 |
| `software-data-review` / `user-app-data-review` | 软件数据，可能影响配置或用户内容 | 先通过软件自身的清理或迁移功能处理 |
| `temporary` / `browser-cache` / `crash-dump` | 高置信候选，但仍需试运行与用户确认 | 可建议 `$disk-clean -DryRun`；脚本会重新校验真实文件与允许路径 |
| `recycle-bin` | 待用户确认的回收站状态 | 不能作为普通文件预演；只能在单独确认后通过 `-EmptyRecycleBin -Execute` 处理 |
| `developer-cache-review` | 可再生成的工具缓存或依赖树，但可能属于活跃工程 | 确认项目和工具不再使用后，通过所属工具或人工清理 |
| `repository-data-review` | Git 提交历史与仓库元数据，不是缓存 | 先审查，再决定维护、归档或迁移 |
| `personal-data` | 用户内容，价值由用户决定 | 备份后人工确认；不生成清理命令 |
| `download-installer-review` / `stale-file-review` / `unknown-review` | 可能可处理，但证据不足 | 逐项确认，优先移入回收站而非永久删除 |

未在 `summary` 出现的分类不要展示为“本次发现”。大小为零的分类只在需要说明未发现时提及。

### 3. 优先级清单

只列出报告实际存在的项目，每项必须包含：路径、容量、分类、置信度、判定理由和报告中的 `action`。推荐按以下顺序：

1. 高置信候选：`temporary`、`browser-cache`、`crash-dump`、`recycle-bin`；
2. 需要软件或系统正规通道的项目；
3. 开发者缓存与仓库数据；
4. 超大文件与低置信度复核项。

对于 `folders`，清楚标注容量为目录聚合；对于 `files`，标注为单文件。不要把父目录的容量重复加到文件容量中。

### 4. 条件化 Skill 联动

- 仅当报告中存在 `temporary`、`browser-cache`、`crash-dump` 或 `recycle-bin` 时，才推荐 `$disk-clean`。普通文件预演命令必须带 `-DryRun`，并只包含实际出现的前三类；`recycle-bin` 只能另行说明其确认步骤。不能把扫描报告直接当作删除授权。
- 仅当报告中存在 `repository-data-review` 时，才推荐 `$repo-privacy-hardening`，并说明 Git 数据必须先审查。
- 仅当报告能证明某个工程包含可识别的工程标记，且用户明确计划归档或删除时，才推荐 `$project-context-maintainer`。

不要为缺少证据的 Skill 生成卡片、命令或容量估算。

### 5. 结尾的确认项

列出需要用户选择的、可逆且范围明确的下一步，例如：

- “是否对报告中的 `<实际分类>` 先执行 `disk-clean -DryRun`？”
- “是否要先通过卸载器处理 `<实际软件目录>`？”
- “是否要逐项查看 `<实际大文件或下载包>` 并决定移入回收站？”

不要要求用户确认不存在于报告中的项目，也不要在该阶段执行删除。
