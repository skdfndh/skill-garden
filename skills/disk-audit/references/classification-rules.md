# 分类规则

扫描器仅使用路径、扩展名、修改时间和 Windows 已知目录，不读取文件内容。规则采取保守策略：无法可靠识别的项目会保留为待复核，而不是标为垃圾。

| 分类代码 | 含义 | 推荐动作 |
| --- | --- | --- |
| `system-protected` | Windows、引导、分页或休眠等系统位置 | 禁止直接删除 |
| `system-cleanup-review` | Windows 临时位置或更新下载缓存 | 使用“设置 > 系统 > 存储”或“磁盘清理” |
| `software-managed` | `Program Files` 等已安装软件位置 | 使用“设置 > 应用 > 已安装的应用”或卸载器 |
| `software-data-review` | `ProgramData` 中的共享软件数据 | 先确认软件状态，禁止按目录直接删除 |
| `user-app-data-review` | 用户 `AppData` 中的软件数据 | 在软件内清理，或确认软件已卸载后复核 |
| `temporary` | 用户临时文件夹 | 高优先级候选；关闭相关程序后复核 |
| `browser-cache` | 浏览器缓存目录 | 高优先级候选；优先从浏览器设置清理 |
| `crash-dump` | 崩溃转储 | 高优先级候选；排障需要时先保留 |
| `recycle-bin` | 回收站内容 | 用户确认后在回收站中清空 |
| `developer-cache-review` | `node_modules`、NuGet、npm、pip 或 Gradle 的依赖与缓存 | 确认工程和工具未使用后，通过所属工具或人工复核 |
| `repository-data-review` | Git 仓库的 `.git` 元数据与提交历史 | 先审查敏感信息与归档需求，再决定维护或迁移 |
| `download-installer-review` | 下载目录中的旧安装包或归档 | 确认已安装或不再需要后移入回收站 |
| `personal-data` | 文档、照片、视频、桌面或云盘等个人数据 | 不自动清理；先备份并人工确认 |
| `stale-file-review` | 旧临时文件、转储、日志或备份扩展名 | 中等置信度候选；先确认用途 |
| `unknown-review` | 规则无法可靠判断的文件 | 人工确认，不能视为垃圾 |

## 风险原则

- `high` 置信度只表示路径规则很确定，不代表已经获得删除授权。
- 程序目录中的文件即使看似旧，也可能被修复、更新、共享组件或驱动依赖；先卸载，再检查残留。
- `developer-cache-review` 代表路径可识别，不代表工程已废弃；它不属于 `disk-clean` 的自动清理范围。
- `.git` 保存可追溯的项目历史，绝不能按“缓存”处理。
- `System Volume Information`、EFI、恢复分区、`pagefile.sys`、`swapfile.sys`、`hiberfil.sys` 和 Windows 核心目录不应手动清理。
- 扫描不跟随符号链接、联接点或其他重解析点，以避免循环和跨卷统计。
