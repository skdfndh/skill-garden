# Skill Garden

![License](https://img.shields.io/badge/license-MIT-blue.svg)

Skill Garden 维护可独立安装的 Agent 技能。按任务查找入口，选择需要的包，保留同级依赖。Windows 上可以用 [Skill Shelf](https://github.com/skdfndh/better-skill-manager) 管理多个宿主的安装位置和版本。

[全部技能](skills/README.md) · [安装与验证](docs/installation.md) · [运行依赖](docs/dependencies.md) · [旧版迁移](docs/migration.md) · [贡献指南](CONTRIBUTING.md)

## 选择入口

| 任务 | 推荐入口 |
| --- | --- |
| 界面、开发、文档和写作 | [UI 设计](skills/ui-design/README.md) · [开发流程](skills/development-workflow/README.md) · [文档处理](skills/document-workflow/README.md) · [写作润色](skills/writing-workflow/README.md) |
| 评价使用效果或改进单个技能 | [技能评价](skills/skill-curator/README.md) · [技能优化](skills/skill-optimizer/README.md) |
| 交接与仓库维护 | [对话交接](skills/conversation-handoff/README.md) · [项目约定](skills/project-context-maintainer/README.md) · [公开前审查](skills/repo-privacy-hardening/README.md) |
| 核查 Windows 磁盘空间 | [只读审计](skills/disk-audit/README.md) · [清理预览](skills/disk-clean/README.md) |
| 沿用旧 UI 名称 | [emil-frontend](skills/emil-frontend/README.md) |

## 如何阅读技能目录

| 文件 | 读者 | 内容 |
| --- | --- | --- |
| `README.md` | **人** | 这个技能是干什么的、我该不该用、怎么装 |
| `SKILL.md` | **AI Agent** | 收到任务后该怎么一步步执行 |

安装前请核对所需平台、依赖和操作范围。磁盘类技能先运行只读审计，逐项核对候选清单。

## 怎么用

打开[安装说明](docs/installation.md)，按宿主选择技能目录。迁移期间请确认检出的版本已包含所需包。维护与测试命令见[贡献指南](CONTRIBUTING.md)。

## 目录结构

```
skill-garden/
└── skills/
    └── <skill-name>/
        ├── README.md         # 面向人类：这个技能做什么、怎么用
        ├── SKILL.md          # 必需，面向 Agent：YAML frontmatter + 工作流说明
        ├── scripts/          # 可选，确定性任务的可执行代码
        ├── references/       # 可选，按需加载的详细资料
        └── assets/           # 可选，模板与素材
```

`SKILL.md` 的 frontmatter 至少要有 `name` 与 `description`，目录名需与 `name` 一致。`description` 决定技能何时被触发——写清"能做什么"和"什么时候该用"，不要写得太泛，否则会在不相关的任务上被误触发。

## 自己写一个

本仓库的约定见 [`AGENTS.md`](./AGENTS.md)。核心是两条：

1. **只写能改变 Agent 决策的具体规则**。重复通用编程常识或平台已有政策，只会占用上下文而不产生价值。
2. **渐进披露**。核心规则放 `SKILL.md`（保持在 500 行以内），细节拆到 `references/` 按需读取。

## 许可

[MIT](LICENSE) © 2026 kddsk 与 Skill Shelf contributors
