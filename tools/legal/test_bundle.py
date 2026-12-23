import copy
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

import bundle


def fixture():
    source = {"/v1/config": {"legal": {}}, "/v1/agreements": {}}
    for kind in bundle.KINDS:
        ident = "article-" + kind
        body = json.dumps({"type": "doc", "content": [
            {"type": "heading", "content": [{"type": "text", "text": "<script>fake()</script>"}]},
            {"type": "orderedList", "attrs": {"start": 2}, "content": [
                {"type": "listItem", "content": [{"type": "paragraph", "content": [
                    {"type": "text", "text": "A & B #内容", "marks": [
                        {"type": "link", "attrs": {"href": "https://docs.example/x"}}]}]}]}]}]}, ensure_ascii=False)
        meta = {"type": kind, "version": 3, "article_id": ident, "min_version": 3, "article_version": 5,
                "text_sha256": bundle.digest(body)}
        source["/v1/agreements/" + kind] = meta
        source[f"/v1/articles/{ident}?version=5"] = {"article_id": ident, "version": 5, "title": kind,
                                                    "category": "agreement", "body": body}
        if kind in bundle.KINDS[:2]:
            source["/v1/agreements"][kind] = copy.copy(meta)
            source["/v1/config"]["legal"][kind] = {"version": 3}
    return source


class BundleTest(unittest.TestCase):
    def setUp(self):
        self.source = fixture()

    def collect(self):
        return bundle.collect(self.source.get, "staging")

    def test_offline_four_pages_and_escape(self):
        data = self.collect()
        self.assertEqual(data, self.collect())
        result = json.loads(data)
        self.assertEqual(result["env"], "staging")
        self.assertEqual([p["type"] for p in result["pages"]], list(bundle.KINDS))
        for page in result["pages"]:
            self.assertEqual(page["html_sha256"], bundle.digest(page["html"]))
            self.assertNotIn("<script>", page["html"])
            self.assertIn("&lt;script&gt;", page["html"])
            self.assertIn("2. A &amp; B #内容 (https://docs.example/x)", page["html"])
            self.assertNotIn("<a ", page["html"])

    def test_each_missing_publication_blocks_all(self):
        for kind in bundle.KINDS:
            self.source = fixture()
            del self.source["/v1/agreements/" + kind]
            self.assertRaises(bundle.Invalid, self.collect)
        self.source = fixture()
        self.source["/v1/agreements"]["privacy"] = None
        self.assertRaises(bundle.Invalid, self.collect)

    def test_unsupported_body_never_truncated(self):
        for kind in ("image", "script", "audio", "html"):
            self.assertRaises(bundle.Invalid, bundle.render, {"type": "doc", "content": [{"type": kind}]})

    def test_hash_article_and_version_checks_fail_closed(self):
        for name, value in (("body", "{}"), ("version", 4), ("article_id", "new"), ("category", "help")):
            self.source = fixture()
            self.source["/v1/articles/article-privacy?version=5"][name] = value
            self.assertRaises(bundle.Invalid, self.collect)

    def test_config_skew_missing_zero_boolean_and_list_minimum(self):
        for version in (4, 0, None, "3", True):
            self.source["/v1/config"]["legal"]["privacy"]["version"] = version
            self.assertRaises(bundle.Invalid, self.collect)
        self.source = fixture()
        self.source["/v1/agreements/sdk_list"]["min_version"] = 2
        self.assertRaises(bundle.Invalid, self.collect)

    def test_publish_changed_during_export(self):
        reads = []

        def fetch(path):
            if path == "/v1/agreements/privacy":
                if reads:
                    return {**self.source[path], "version": 4}
                reads.append(path)
            return self.source[path]

        self.assertRaises(bundle.Invalid, bundle.collect, fetch, "staging")

    def test_check_must_match_actual_hap_and_environment(self):
        with tempfile.TemporaryDirectory() as directory:
            temp = Path(directory)
            target = temp / "out" / bundle.RESOURCE
            data = self.collect()
            bundle.export(data, target)
            with zipfile.ZipFile(temp / "ok.hap", "w") as archive:
                archive.write(target, "resources/rawfile/" + bundle.RESOURCE)
            actual = bundle.read_hap(temp / "ok.hap")
            bundle.verify(data, actual)
            self.assertRaises(bundle.Invalid, bundle.verify, bundle.collect(self.source.get, "prod"), actual)
            self.assertRaises(bundle.Invalid, bundle.verify, data, actual.replace(b"privacy", b"replaced"))
            with zipfile.ZipFile(temp / "bad.hap", "w") as archive:
                archive.write(target, "other/" + bundle.RESOURCE)
            self.assertRaises(bundle.Invalid, bundle.read_hap, temp / "bad.hap")

    def test_no_partial_export_on_failure(self):
        with tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / bundle.RESOURCE
            bundle.export(self.collect(), target)
            before = target.read_bytes()
            self.source["/v1/agreements/collect_list"] = None
            with self.assertRaises(bundle.Invalid):
                bundle.export(self.collect(), target)
            self.assertEqual(target.read_bytes(), before)


if __name__ == "__main__":
    unittest.main()
