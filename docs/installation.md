# 安装与验证

从[技能目录](../skills/README.md)选择需要的包，先看包内 README 和脚本。合入默认分支前，请在本次迁移 PR 的文件页选择对应提交，或检出 `feat/unify-skill-sources`。克隆默认分支得到的目录可能较旧。

## 使用管理器

在 [Skill Shelf](https://github.com/skdfndh/better-skill-manager) 中预览 Git 仓库或本地包，确认来源、分支与相对路径 `skills/<名称>`，再选择要接入的宿主。预览遇到同名冲突时先比较本地版本。已经通过统一库接入的目录联接请保留原位，避免在宿主目录重复复制。

## 手动安装

下面的例子在仓库根目录执行，目标是 Codex 的用户技能目录。其他宿主按其约定更换目标。目录已存在或是失效联接时先停止核对。

```powershell
$root = Join-Path $HOME '.codex\skills'
$null = New-Item -ItemType Directory -Force -Path $root -ErrorAction Stop
if (Get-ChildItem -LiteralPath $root -Force | Where-Object Name -eq 'conversation-handoff') {
    throw '目标已存在，请先核对来源。'
}
Copy-Item -LiteralPath '.\skills\conversation-handoff' -Destination $root -Recurse -ErrorAction Stop
```

打开新会话，明确点名刚装的技能并执行包内 README 的示例。核对实际入口、依赖和结果。目录可见只证明安装位置可读取。第三方专长需另行审查，见[依赖说明](dependencies.md)。
