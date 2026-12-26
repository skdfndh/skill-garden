"""核查独立发布的技能、索引和按需加载的相邻依赖。"""

import json
import re
import unittest
from pathlib import Path
from urllib.parse import unquote


ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / "skills"
DEPS = json.loads((SKILLS / "runtime-dependencies.json").read_text(encoding="utf-8"))
PACKAGES = {p.name for p in SKILLS.iterdir() if p.is_dir()}


class EntryDependencyTests(unittest.TestCase):
    def test_catalog(self):
        index = (SKILLS / "README.md").read_text(encoding="utf-8")
        listed = re.findall(r"\]\(([\w-]+)/README\.md\)", index)
        self.assertCountEqual(listed, PACKAGES)
        self.assertTrue(PACKAGES)
        for name in PACKAGES:
            for filename in ("README.md", "SKILL.md"):
                self.assertTrue((SKILLS / name / filename).is_file(), (name, filename))

    def test_declared_dependencies(self):
        for name, deps in DEPS.items():
            self.assertIn(name, PACKAGES)
            self.assertIsInstance(deps, list)
            self.assertEqual(len(deps), len(set(deps)))
            self.assertNotIn(name, deps)
            for dep in deps:
                self.assertRegex(dep, r"^[a-z0-9]+(-[a-z0-9]+)*$")

    def test_document_links(self):
        docs = [ROOT / "README.md", ROOT / "CONTRIBUTING.md", *(ROOT / "docs").glob("*.md")]
        # 只允许技能正文引用同级技能。安装说明可以链接到仓库内的文档。
        for path in [*docs, *SKILLS.rglob("*.md")]:
            # 此模板的相对链接由使用模板的目标项目提供。
            if path == SKILLS / "repo-privacy-hardening/assets/README-template.md":
                continue
            package = path.relative_to(SKILLS).parts[0] if path.is_relative_to(SKILLS) else None
            runtime = package in PACKAGES and path != SKILLS / package / "README.md"
            text = re.sub(r"(?ms)^ *\x60\x60\x60.*?^ *\x60\x60\x60.*?$", "", path.read_text(encoding="utf-8-sig"))
            for link in re.findall(r"\]\(([^)\s]+)\)", text):
                if link.startswith(("https:", "http:", "mailto:", "#")):
                    continue
                target = (path.parent / unquote(link.split("#", 1)[0])).resolve()
                with self.subTest(file=path.relative_to(ROOT), link=link):
                    self.assertTrue(target.is_relative_to(SKILLS if runtime else ROOT))
                    if runtime and not target.is_relative_to(SKILLS / package):
                        parts = target.relative_to(SKILLS).parts
                        self.assertEqual(len(parts), 2)
                        self.assertEqual(parts[1], "SKILL.md")
                        self.assertIn(parts[0], DEPS.get(package, []))
                        if parts[0] not in PACKAGES:
                            continue
                    self.assertTrue(target.exists(), link)


if __name__ == "__main__":
    unittest.main()
