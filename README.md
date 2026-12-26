# Skill Garden

![License](https://img.shields.io/badge/license-MIT-blue.svg)

这里收录可单独安装的 Agent 技能。先从下表选择任务，阅读对应的使用说明，再按[安装步骤](#怎么用)复制所需目录。

需要在 Windows 上管理多个 Agent 的技能版本和目录联接时，可使用 [Skill Shelf](https://github.com/skdfndh/better-skill-manager)。

## 收录的 Skills

| Skill | 用途 |
| --- | --- |
| [`project-context-maintainer`](skills/project-context-maintainer/README.md) | 创建并维护面向 AI 的 `AGENTS.md` 项目上下文与工作约定。 |
| [`disk-audit`](skills/disk-audit/README.md) | 只读扫描 Windows 磁盘，区分系统、软件、个人数据与可复核清理候选。 |
| [`disk-clean`](skills/disk-clean/README.md) | 配合 disk-audit，在受控试运行与确认前提下安全清理高置信度临时文件与缓存。 |
| [`repo-privacy-hardening`](skills/repo-privacy-hardening/README.md) | 扫描项目中的密钥、个人信息与内网信息，清理后将项目改造为可公开的 GitHub 仓库。 |
| [`skill-optimizer`](skills/skill-optimizer/README.md) | 审查并改写已有 Agent Skill，优化触发范围、指令质量、边界与信息结构。 |

## 如何阅读技能目录

| 文件 | 读者 | 内容 |
| --- | --- | --- |
| `README.md` | **人** | 这个技能是干什么的、我该不该用、怎么装 |
| `SKILL.md` | **AI Agent** | 收到任务后该怎么一步步执行 |

安装前请核对所需平台、依赖和操作范围。磁盘类技能先运行只读审计，逐项核对候选清单。

## 怎么用

以仓库隐私检查为例，克隆后按实际使用的 Agent 选择目标目录。若已有同名技能，先比较内容和本地改动。

```bash
git clone https://github.com/skdfndh/skill-garden.git
```

然后复制你需要的技能到对应目录（按你使用的 Agent 选一个）：

```bash
# Claude Code
cp -r skill-garden/skills/repo-privacy-hardening ~/.claude/skills/

# Codex
cp -r skill-garden/skills/repo-privacy-hardening ~/.codex/skills/

# DSH
cp -r skill-garden/skills/repo-privacy-hardening ~/.agents/skills/
```

Windows PowerShell：

```powershell
# Codex
Copy-Item -Recurse skill-garden\skills\repo-privacy-hardening "$env:USERPROFILE\.codex\skills\"

# DSH
Copy-Item -Recurse skill-garden\skills\repo-privacy-hardening "$env:USERPROFILE\.agents\skills\"
```

放好之后，Agent 会在下一次会话开始时自动发现它，你只要用自然语言描述任务即可，例如"帮我把这个项目脱敏后传到 GitHub"。

`repo-privacy-hardening` 自带安装脚本，也可以直接用它完成上述复制：

```powershell
.\skills\repo-privacy-hardening\scripts\install.ps1          # 干跑，先看会做什么
.\skills\repo-privacy-hardening\scripts\install.ps1 -Apply   # 真正执行
```

## 验证磁盘技能

在仓库根目录运行现有的 PowerShell 回归脚本。测试使用临时样例，覆盖审计分类、HTML 报告和清理试运行的路径边界。

\`\`\`powershell
.\skills\disk-audit\scripts\Test-DiskAuditReport.ps1
.\skills\disk-clean\scripts\Test-DiskCleanSafety.ps1
\`\`\`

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

[MIT](LICENSE) © 2026 kddsk
