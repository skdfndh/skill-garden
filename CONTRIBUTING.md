# 维护技能

1. 从最新默认分支建立独立分支。在 [技能目录](skills/README.md) 查重，优先改进现有技能。提交内容只含有权分发的通用材料，保留第三方声明。
2. 每个包保留 `README.md` 和 `SKILL.md`，新增目录时更新索引，变更跨包引用时同步[依赖清单](skills/runtime-dependencies.json)。遵守 [协作规则](AGENTS.md)。
3. 在仓库根目录，用 Python 3.11 和 Windows PowerShell 运行以下检查。评分与使用记录使用合成样例，磁盘脚本仅操作测试样例。

```powershell
python -m pip install -r requirements-dev.txt
python -X utf8 -B -m unittest discover -s tests -v
.\skills\disk-audit\scripts\Test-DiskAuditReport.ps1
.\skills\disk-clean\scripts\Test-DiskCleanSafety.ps1
```

4. 运行相关技能的正常场景、邻近负例和缺依赖场景。说明验证范围与未测限制。禁止提交真实使用记录、私有清单、个人工作区和访问凭据。更新管理器集成基线时单独核对固定版本与兼容测试。
