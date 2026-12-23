#!/usr/bin/env python3
"""从当前生效的公开内容构建四份离线协议，并核验待交付 HAP 的实际内容。"""
import argparse
import hashlib
import html
import http.client
import json
import os
import re
import sys
import tempfile
import uuid
import zipfile
from pathlib import Path
from urllib.parse import quote, urlsplit

ROOT = Path(__file__).resolve().parents[2]
KINDS = ("privacy", "agreement", "sdk_list", "collect_list")
FIELDS = ("type", "version", "min_version", "article_id", "article_version", "text_sha256")
RESOURCE = "legal_pages_v1.json"
MAX_BYTES = 4 * 1024 * 1024


class Invalid(ValueError):
    pass


def check(test, reason):
    if not test:
        raise Invalid(reason)


def number(value):
    return type(value) is int and 1 <= value <= 2147483647


def digest(text):
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def text(value, limit):
    check(isinstance(value, str) and value.strip() and len(value) <= limit
          and not re.search(r"[\x00-\x08\x0b\x0c\x0e-\x1f]", value), "正文或标题为空、过长或格式不支持")
    return value


def render(node, depth=0):
    """与客户端支持的 TipTap 节点对齐。链接仅保留文本，未知内容使整个导出失败。"""
    check(isinstance(node, dict) and depth <= 20, "正文层级或节点格式错误")
    kind = node.get("type")
    check((kind == "doc") == (depth == 0), "正文根节点错误")
    if kind == "text":
        check("content" not in node and isinstance(node.get("marks", []), list), "文本节点错误")
        out = node.get("text")
        check(isinstance(out, str) and out != "", "空文本节点")
        for mark in node.get("marks", []):
            check(isinstance(mark, dict) and mark.get("type") in ("bold", "italic", "link"), "有未支持的样式")
            if mark["type"] == "link":
                check(isinstance(mark.get("attrs"), dict), "链接格式错误")
                out += " (" + text(mark["attrs"].get("href"), 4096) + ")"
        return out
    check("text" not in node, "未知正文片段")
    if kind in ("hardBreak", "horizontalRule"):
        check("content" not in node, "分隔符错误")
        return "\n" if kind == "hardBreak" else "\n——\n"
    check(kind in ("doc", "heading", "paragraph", "listItem", "orderedList", "bulletList", "blockquote"),
          "正文含不支持的内容，不能省略")
    content = node.get("content", [] if kind == "paragraph" else None)
    check(isinstance(content, list), "正文列表错误")
    start = 1
    if kind == "orderedList" and "attrs" in node:
        check(isinstance(node["attrs"], dict), "列表属性错误")
        start = node["attrs"].get("start", 1)
        check(number(start), "列表序号错误")
    result = []
    for idx, child in enumerate(content, start):
        if kind in ("orderedList", "bulletList"):
            check(isinstance(child, dict) and child.get("type") == "listItem", "列表中有未知节点")
            result.append(f"{idx}. " if kind == "orderedList" else "• ")
        result.append(render(child, depth + 1))
    if kind in ("paragraph", "heading", "blockquote"):
        result.append("\n")
    return "".join(result)


def page(kind, meta, article):
    check(isinstance(meta, dict) and meta.get("type") == kind, f"{kind} 未发布或类型不符")
    check(all(number(meta.get(k)) for k in ("version", "min_version", "article_version"))
          and meta["min_version"] <= meta["version"], f"{kind} 版本错误")
    check(kind not in KINDS[2:] or meta["min_version"] == meta["version"], f"{kind} 清单最低版本错误")
    check(isinstance(article, dict) and article.get("category") == "agreement"
          and number(article.get("version")) and article["version"] == meta["article_version"]
          and article.get("article_id") == text(meta.get("article_id"), 64), f"{kind} 对应文章不符")
    raw = text(article.get("body"), 200000)
    check(digest(raw) == meta.get("text_sha256"), f"{kind} 原始正文摘要不一致")
    title = text(article.get("title"), 200)
    copy = text(render(json.loads(raw)).strip(), 400000)
    markup = ('<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'
              '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'">'
              '<meta name="viewport" content="width=device-width, initial-scale=1">'
              '<style>:root{color-scheme:light dark}body{margin:1.25rem;font:1rem/1.75 sans-serif;'
              'overflow-wrap:anywhere}main{white-space:pre-wrap}header{font-weight:bold}</style></head>'
              f'<body><header>{html.escape(title)} · v{meta["version"]}</header>'
              f'<main>{html.escape(copy)}</main></body></html>')
    return {**{k: meta[k] for k in FIELDS}, "title": title, "html": markup, "html_sha256": digest(markup)}


def collect(fetch, env):
    current = fetch("/v1/agreements")
    check(isinstance(current, dict), "缺少现行协议")
    config = fetch("/v1/config")
    check(isinstance(config, dict) and isinstance(config.get("legal"), dict), "缺少现行配置")
    missing = [k for k in KINDS[:2] if current.get(k) is None]
    check(not missing, "未发布 " + "、".join(missing))
    pages = []
    for kind in KINDS:
        meta = fetch("/v1/agreements/" + kind)
        check(isinstance(meta, dict) and meta.get("type") == kind, f"{kind} 未发布")
        if kind in KINDS[:2]:
            item = current[kind]
            live = config["legal"].get(kind)
            check(isinstance(item, dict) and all(item.get(k) == meta.get(k) for k in FIELDS)
                  and isinstance(live, dict) and number(live.get("version")) and live["version"] == meta.get("version")
                  and live.get("min_version", meta.get("min_version")) == meta.get("min_version"), f"{kind} 配置或发布指针不一致")
        ident = text(meta.get("article_id"), 64)
        check(re.fullmatch(r"[a-zA-Z0-9_-]+", ident) and number(meta.get("article_version")), f"{kind} 文章定位错误")
        doc = fetch("/v1/articles/" + quote(ident, safe="") + "?version=" + str(meta["article_version"]))
        pages.append(page(kind, meta, doc))
    # 只在全部校验成功后才可替换旧包。再次取指针，避免跨发布时刻拼包。
    for item in pages:
        again = fetch("/v1/agreements/" + item["type"])
        check(isinstance(again, dict) and all(item[k] == again.get(k) for k in FIELDS), "导出期间版本变化，请重新导出")
    result = {"schema": 1, "env": env, "pages": pages}
    data = (json.dumps(result, ensure_ascii=False, separators=(",", ":"), sort_keys=True) + "\n").encode("utf-8")
    check(len(data) <= MAX_BYTES, "离线资源过大")
    return data


def origin(env):
    source = ROOT / "common/core/src"
    if env == "staging":
        path = source / "staging/ets/config/EnvironmentCatalog.ets"
        marker = "map.set(AppEnvironment.STAGING,"
    else:
        path = source / "main/ets/config/AppEnvironment.ets"
        marker = "export const PROD_ENDPOINTS:"
    decl = path.read_text().partition(marker)[2].partition(";")[0]
    match = re.search(r"new EnvironmentEndpoints\('([^']+)'", decl)
    check(match, "无当前环境 API 地址")
    url = urlsplit(match[1])
    check(url.scheme == "https" and url.hostname and url.hostname == url.netloc and not url.path
          and not url.query and not url.fragment and not url.hostname.endswith(".invalid"), "正式 API 域名尚未配置或不符合要求")
    return url.hostname


def client(env):
    host = origin(env)
    app = (ROOT / "AppScope/app.json5").read_text()
    version = re.search(r'"versionName"\s*:\s*"([0-9.]+)"', app)
    build = re.search(r'"versionCode"\s*:\s*(\d+)', app)
    check(version and build, "缺少构建版本")
    headers = {"X-App-Id": "couli", "X-Platform": "harmony", "X-App-Version": version[1],
               "X-Build": build[1], "X-Channel": "agc", "Accept": "application/json"}

    def fetch(path):
        conn = http.client.HTTPSConnection(host, timeout=15)
        try:
            conn.request("GET", path, headers={**headers, "X-Trace-Id": str(uuid.uuid4())})
            response = conn.getresponse()
            check(response.status == 200, f"{path.split('?')[0]} 无可用内容（HTTP {response.status}）")
            payload = response.read(MAX_BYTES + 1)
            check(len(payload) <= MAX_BYTES, "接口响应过大")
            result = json.loads(payload)
            check(isinstance(result, dict) and type(result.get("code")) is int and result["code"] == 0,
                  f"{path.split('?')[0]} 返回错误")
            return result.get("data")
        finally:
            conn.close()

    return fetch


def export(data, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as tmp:
        temp = Path(tmp.name)
        try:
            tmp.write(data)
            tmp.flush()
            os.fsync(tmp.fileno())
            os.replace(temp, dest)
        finally:
            temp.unlink(missing_ok=True)


def read_hap(path):
    with zipfile.ZipFile(path) as archive:
        files = [f for f in archive.infolist() if f.filename == "resources/rawfile/" + RESOURCE]
        check(len(files) == 1 and files[0].file_size <= MAX_BYTES, "HAP 没有唯一、大小合规的协议副本")
        return archive.read(files[0])


def verify(expected, actual):
    check(actual == expected, "协议缺失、版本、正文或环境与线上不一致，阻断交付")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("export", "check"))
    parser.add_argument("--env", required=True, choices=("prod", "staging"))
    parser.add_argument("--hap", type=Path, help="核对实际 HAP，不能用工作区文件替代")
    args = parser.parse_args(argv)
    if bool(args.hap) != (args.action == "check"):
        parser.error("check 必须提供 --hap，export 不接受 --hap")
    variant = "staging" if args.env == "staging" else "main"
    target = ROOT / "entry/src" / variant / "resources/rawfile" / RESOURCE
    try:
        data = collect(client(args.env), args.env)
        if args.action == "export":
            export(data, target)
        else:
            verify(data, read_hap(args.hap))
    except (OSError, ValueError, zipfile.BadZipFile, http.client.HTTPException, RuntimeError, RecursionError) as exc:
        print(f"BLOCKED {args.env} {args.action} — {exc}", file=sys.stderr)
        return 1
    print(f"PASS {args.env} {args.action} — 四份现行协议、文章版本及正文摘要均匹配")
    return 0


if __name__ == "__main__":
    sys.exit(main())
