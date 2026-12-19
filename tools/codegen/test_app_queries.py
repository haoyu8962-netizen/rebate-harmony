#!/usr/bin/env python3
"""FU-HM-PDD-INSTALLED：apps.json → 鸿蒙安装检测查询项的生成器单测（只用标准库）。

被测：tools/codegen/gen.py 的 harmony_query_schemes / module_query_schemes / gen_app_queries / patch_module_query_schemes。
测试把 gen.ROOT / gen.SNAPSHOT 指到临时目录，放最小 apps.json 与当前仓库 entry/src/main/module.json5 的副本：
  - 当前锁定快照（三家都是 candidate）：AppQueries 为空表，module.json5 逐字不变（行为零变化）；
  - status verified 且鸿蒙 query_schemes 非空才收录；candidate 有值也不收；
  - module.json5 只增删 module.querySchemes 一个键，重复生成逐字相同；
  - 非法 status / scheme（带 ://）/ 超过 API 20 上限 50 项即失败。

用法：python3 tools/codegen/test_app_queries.py
"""

import copy
import json
import os
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen  # noqa: E402

REAL_ROOT = gen.ROOT
REAL_SNAPSHOT = gen.SNAPSHOT


def app(status, harmony):
    return {"name": "x", "platform": "x", "status": status, "trade_only": True, "source": "test",
            "ios": {"query_schemes": []}, "android": {"packages": []}, "harmony": {"query_schemes": harmony}}


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="couli-appq-")
        os.makedirs(os.path.join(self.tmp, "contracts", "snapshot", "contracts"))
        os.makedirs(os.path.join(self.tmp, "entry", "src", "main"))
        with open(os.path.join(REAL_ROOT, gen.ENTRY_MODULE_JSON5), encoding="utf-8", newline="") as f:
            self.module_text = f.read()
        self.write_module(self.module_text)
        with open(os.path.join(REAL_SNAPSHOT, "contracts", "apps.json"), encoding="utf-8") as f:
            self.real_apps = json.load(f)
        gen.ROOT = self.tmp
        gen.SNAPSHOT = os.path.join(self.tmp, "contracts", "snapshot")

    def tearDown(self):
        gen.ROOT = REAL_ROOT
        gen.SNAPSHOT = REAL_SNAPSHOT
        shutil.rmtree(self.tmp, ignore_errors=True)

    def write_apps(self, apps):
        data = copy.deepcopy(self.real_apps)
        data["apps"] = apps
        with open(os.path.join(self.tmp, "contracts", "snapshot", "contracts", "apps.json"), "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False)

    def write_module(self, text):
        with open(os.path.join(self.tmp, gen.ENTRY_MODULE_JSON5), "w", encoding="utf-8", newline="") as f:
            f.write(text)

    def run_gen(self):
        entries = gen.harmony_query_schemes()
        return entries, gen.gen_app_queries(entries), gen.patch_module_query_schemes(gen.module_query_schemes(entries))


class LockedSnapshot(Fixture):
    def test_current_lock_is_empty_and_module_unchanged(self):
        self.write_apps(self.real_apps["apps"])
        entries, src, module = self.run_gen()
        self.assertEqual(entries, [])
        self.assertIn("HARMONY_SCHEMES: Record<string, string[]> = {};", src)
        self.assertEqual(module, self.module_text)
        self.assertNotIn("querySchemes", module)


class Verified(Fixture):
    def test_verified_pdd_is_generated_and_declared(self):
        self.write_apps({"taobao": app("candidate", ["tbopen"]), "pdd": app("verified", ["pinduoduo"])})
        entries, src, module = self.run_gen()
        self.assertEqual(entries, [("pdd", ["pinduoduo"])])
        self.assertIn("'pdd': ['pinduoduo']", src)
        self.assertNotIn("tbopen", src)
        declared = json.loads(module)["module"]
        self.assertEqual(declared["querySchemes"], ["pinduoduo"])
        # 其余内容不动：去掉 querySchemes 后与原文件解析结果相同
        original = json.loads(self.module_text)["module"]
        del declared["querySchemes"]
        self.assertEqual(declared, original)

    def test_regenerate_is_idempotent_and_removal_restores(self):
        self.write_apps({"pdd": app("verified", ["pinduoduo"]), "jd": app("verified", ["openapp.jdmobile", "pinduoduo"])})
        _, _, module = self.run_gen()
        self.write_module(module)
        _, _, again = self.run_gen()
        self.assertEqual(again, module)
        self.assertEqual(json.loads(again)["module"]["querySchemes"], ["pinduoduo", "openapp.jdmobile"])
        self.write_apps({"pdd": app("candidate", ["pinduoduo"])})
        _, _, removed = self.run_gen()
        self.assertEqual(removed, self.module_text)

    def test_candidate_with_values_is_not_generated(self):
        self.write_apps({"pdd": app("candidate", ["pinduoduo"])})
        entries, _, module = self.run_gen()
        self.assertEqual(entries, [])
        self.assertEqual(module, self.module_text)


class Rejects(Fixture):
    def assert_fails(self, apps):
        self.write_apps(apps)
        with self.assertRaises(gen.GenError):
            self.run_gen()

    def test_unknown_status(self):
        self.assert_fails({"pdd": app("confirmed", ["pinduoduo"])})

    def test_scheme_with_separator(self):
        self.assert_fails({"pdd": app("candidate", ["pinduoduo://"])})

    def test_over_api20_limit(self):
        self.assert_fails({"pdd": app("verified", ["s%d" % i for i in range(gen.QUERY_SCHEMES_MAX + 1)])})


if __name__ == "__main__":
    unittest.main(verbosity=2)
