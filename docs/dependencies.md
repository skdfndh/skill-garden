# 运行依赖

[运行依赖清单](../skills/runtime-dependencies.json) 按入口列出可能调用的同级技能。清单只用于发现依赖，不会安装软件，也不代表需要启用全部专长。未列出的技能可能仍有平台和工具要求，以各包说明为准。

- 界面任务先读 [UI 专长目录](../skills/ui-design/references/specialists.md)。旧名称 `emil-frontend` 单向进入 `ui-design`，不允许反向转接。
- 开发和文档任务按[开发条件](../skills/development-workflow/references/specialists.md)和[文档条件](../skills/document-workflow/references/specialists.md)选择当前分支。写作入口按文本格式选择润色专长。
- 磁盘清理优先读取审计报告，先检查预览的完整清单。Windows 脚本和技能管理的 Python 脚本各有独立运行要求。

入口引用的相邻路径按安装后的技能目录解析。仅在清单声明且链接精确指向同级技能的 `SKILL.md` 时，验证器允许外部专长缺席。请自行核实外部组件的许可证、版本与调用要求。缺少必需组件时停止相关分支，保留本地处理和显式授权限制。
