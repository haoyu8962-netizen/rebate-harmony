#!/usr/bin/env python3
"""契约快照 → ArkTS 生成物（只用 Python 3 标准库）。

用法：
    python3 tools/codegen/gen.py           # 重新生成
    python3 tools/codegen/gen.py --check   # 在临时目录生成后逐字比较，有漂移退出 1 并列出文件

只读 contracts/snapshot/（由 tools/contracts/sync.sh 按 contract.lock 产出）。生成：
    common/generated/src/main/ets/*.ets                       枚举、错误码、路由、桥、文案、令牌
    common/generated/src/main/resources/rawfile/texts.default.json   文案原样副本（以后运行时热替换用）
    common/generated/src/staging/ets/DebugRoutes.ets          debug_only 路由（只进 Debug / Staging）
    common/generated/src/{staging,release}/ets/DebugOnly.ets  按 target 二选一，由 Index.ets 经 'generated/ets/DebugOnly' 导出
    common/generated/src/test/ContractSnapshotData.ets        一致性测试用的快照全文（只在 test 目录）
    gen_theme.py 的 5 个产物（TOKENS-PIPE：designsystem base / dark color.json、entry base / dark color.json、
    theme/CouliThemeTokens.ets）——与 DesignTokens 同一份锁定快照 design/design-tokens.json，同一次生成、同一次 --check
    common/generated/Index.ets                                模块统一导出
    common/designsystem/src/test/FormatVectorsData.ets        specs/format-vectors.json 全文（DS-01，格式向量单测用）
    common/designsystem/src/test/CtaKeyVectorsData.ets        specs/cta-key-vectors.json 全文（FU-X-CTA-KEY-DRIFT，三端共用购买按钮
                                                              cta 文案键向量；--check 守与 iOS 原件逐字节相同）
    common/core/src/test/RealnameVectorsData.ets              specs/realname-submit-vectors.json 全文（FU-HM-REALNAME-API，三端共用实名提交向量；
                                                              --check 守与 iOS 原件逐字节相同）
    common/core/src/test/RouterVectorsData.ets                specs/router-vectors.json 全文（APP-02a，Router 向量单测用）
    common/core/src/test/TestDebugRoutes.ets                  debug_only 路由表的测试副本（APP-02a，core 单测注册调试路由用）
    common/core/src/test/PrivacyGateVectorsData.ets           specs/privacy-gate-vectors.json 全文（APP-02b，隐私闸门向量单测用）
    common/generated/src/main/ets/AppStores.ets               商店对照表 specs/app-stores.yaml（APP-02c；值为 null 的商店视为本机打不开）
    common/generated/src/staging/ets/AppVersionCheckExample.ets
                                                              openapi GET /v1/app-versions/check 的 200 响应示例 data（APP-02c 调试假数据，
                                                              只进 Debug / Staging，release-scan 查它的 MARKER）
    common/core/src/test/UpdateGateVectorsData.ets            specs/update-vectors.json 全文（APP-02c，UpdateGate 向量单测用）
    common/generated/src/main/ets/AppQueries.ets              contracts/apps.json 里 status 为 verified 的目标的鸿蒙 query_schemes
                                                              （FU-HM-PDD-INSTALLED：安装检测 canOpenLink 的查询表；candidate 不收）
    entry/src/main/module.json5 的 module.querySchemes        同一份 scheme 并集（只改这一个键，清单为空时不出现；文件其余内容不归生成器）
    common/generated/src/main/ets/ApiOperations.ets           openapi 操作登记表（APP-03a：operationId → method、路径、x-auth、
                                                              x-signed、x-idempotent、x-sensitive-operation、x-step-up、x-error-codes、x-session-scopes、
                                                              x-min-version-gate、x-implementation）
    common/core/src/test/NetworkVectorsData.ets               specs/network-vectors.json 全文（APP-03a，网络向量单测用）
    common/core/src/test/RequestSignVectorsData.ets           契约快照 specs/request-sign.vectors.json 全文（APP-03a，签名向量单测用）
    common/generated/src/main/ets/ClientEvents.ets            specs/events.yaml → 事件构造函数 ClientEvents 与枚举字段类型（APP-03b，
                                                              03 §4.7：业务代码只能调用生成函数）。字段名命中 FORBIDDEN_EVENT_FIELD
                                                              （推广 URL、口令、推广位、relation_id、令牌、密钥、设备原始标识等）即失败
    common/generated/src/main/ets/DeviceHashSeeds.ets         契约快照 specs/device-hash.vectors.json 的 invalid_hash_seeds（APP-03b，
                                                              BR-ID-09 无效设备哈希清单的种子）
    common/generated/src/main/ets/BundledConfig.ets           包内默认配置 default_config.json 的同一份文本（APP-03b，03 §4.3）
    common/generated/src/main/resources/rawfile/default_config.json
                                                              openapi GET /v1/config 的 200 响应示例 data（去掉示例里的地址类字段，
                                                              link_patterns 只留版本；TODO(N-21)：发布构建改取生产配置当时的值）
    common/core/src/test/ClientCoreVectorsData.ets            specs/client-core-vectors.json 全文（APP-03b，Codex 写的三端共用向量）
    common/core/src/test/DeviceHashVectorsData.ets            契约快照 specs/device-hash.vectors.json 全文（APP-03b，设备哈希向量单测用）
    common/generated/src/main/ets/BridgeContract.ets          bridge.schema.json 的 params schema（JSON 文本）、signed_paths、not_exposed、
                                                              events 名单与 apps.json 的 trade_only 目标（APP-04，桥协议判定用）
    common/core/src/test/BridgeVectorsData.ets                specs/bridge-vectors.json 全文（APP-04，Codex 写的三端共用桥向量）
    common/core/src/test/LinkPatternVectorsData.ets           specs/link-pattern-vectors.json 全文（链接形态表 path_patterns 写法的三端共用向量）
    common/core/src/test/ExternalNavigationVectorsData.ets    specs/external-navigation.vectors.json 全文（原样拷自 rebate-platform 的三端共用导航向量）
    common/core/src/test/LoginVectorsData.ets                 specs/login-vectors.json 全文（APP-05a，Codex 写的三端共用登录向量）
    common/core/src/test/SearchProductVectorsData.ets         specs/search-product-vectors.json 全文（APP-06a，Codex 写的三端共用搜索与详情向量）
    common/core/src/test/OAuthLoginVectorsData.ets            specs/oauth-login-vectors.json 全文（APP-05b，Codex 写的三端共用第三方登录、绑手机与并号向量）
    common/core/src/test/OpenTradeVectorsData.ets             specs/open-trade-vectors.json 全文（APP-06b，Codex 写的三端共用 open 购买、外跳与授权向量）
    common/core/src/test/ClipboardVectorsData.ets             specs/clipboard-vectors.json 全文（APP-07，Codex 写的三端共用剪贴板识别向量）
    common/core/src/test/ClipboardCandidatesVectorsData.ets   specs/clipboard-candidates-vectors.json 全文（FU-CLIP，Codex 写的三端共用商品候选、
                                                              加盐指纹、桥读取最小化与系统分享向量）
    common/core/src/test/ClipboardHarmonyVectorsData.ets      specs/clipboard-harmony-vectors.json 全文（HM-05r，鸿蒙独有的适配器探测 / 去向 / 读取
                                                              与升级迁移向量；测试 v3 起用途说明向量随 2026-10-30 默认开启作废）。clipboard-vectors.json 的 importGate 节另核对与 Android
                                                              主干字节一致（只允许 D6 的 4 行 platforms 改动，见 IMPORT_GATE_*）
    common/core/src/test/OrderVectorsData.ets                 specs/order-vectors.json 全文（APP-08，Codex 写的三端共用订单列表、详情与待跟单卡向量）
    common/core/src/test/WalletVectorsData.ets                specs/wallet-vectors.json 全文（APP-09，Codex 写的三端共用钱包、提现与收款账号向量）
    common/core/src/test/MeVectorsData.ets                    specs/me-vectors.json 全文（ME_VECTORS_JSON）与契约快照
                                                              specs/system-permissions.json 全文（ME_PERMISSIONS_JSON）（APP-12，Codex 写的
                                                              三端共用「我的」、设置、隐私中心、封禁与申诉、推送上报与客服入口向量）
    common/core/src/test/HomeVectorsData.ets                  specs/home-sdui-vectors.json 全文（HOME_VECTORS_JSON，APP-11，Codex 写的三端共用
                                                              首页 SDUI 向量）
    entry/src/staging/ets/variant/HomeGoldenPages.ets         specs/home-sdui-vectors.json goldenPages 原文（APP-11 R1-17，只在 staging：
                                                              本机假服务按 golden:<名字> 场景逐页下发，截图与 fixture 一一对应）
    common/generated/src/main/ets/DefaultHomePage.ets         包内 default_home.json 的同一份文本（APP-11 G17：取自向量 goldenPages.default_home，
    common/generated/src/main/resources/rawfile/default_home.json   三端同一来源；--check 保证与向量一致）
    common/core/src/test/AgentVectorsData.ets                 specs/agent-vectors.json 全文（AGENT_VECTORS_JSON，APP-10，Codex 写的三端共用 Agent 向量）
    common/core/src/test/AgentTransportVectorsData.ets        specs/agent-transport-vectors.json 全文（AGENT_TRANSPORT_VECTORS_JSON，APP-10b，
                                                              Codex 写的三端共用 Agent 真实流式传输向量）
    common/core/src/test/AccountVectorsData.ets               specs/account-vectors.json 全文（ACCOUNT_VECTORS_JSON，APP-13a，Codex 写的三端共用注销与换手机号向量）
    common/core/src/test/PrivacyVisualVectorsData.ets         specs/privacy-visual-vectors.json 全文（PRIVACY_VISUAL_VECTORS_JSON，APP-12w-b，
                                                              Android / iOS 写的三端共用隐私中心 / 关于 / 客服视觉夹具；--check 守与两端逐字节相同）
    common/core/src/test/RiskAppealVisualVectorsData.ets      specs/risk-appeal-visual-vectors.json 全文（RISK_APPEAL_VISUAL_VECTORS_JSON，APP-12w-c，
                                                              Android 写的三端共用账号状态 / 申诉视觉夹具；--check 守与 Android 逐字节相同）
    common/core/src/test/AgentStreamFixturesData.ets          契约快照 contracts/fixtures/agent-streams/*.ndjson 全文（AGENT_STREAM_FIXTURES，
                                                              APP-10，键为文件名，值为原文）
    entry/src/staging/ets/variant/AgentFixtures.ets           同一批 ndjson 原文（APP-10，只在 staging：Debug 假服务按启动参数
                                                              couli_debug_agent_fixture <名字> 把指定 fixture 转成 SSE 下发）
不生成请求 / 响应模型；apps.json 只生成 trade_only 名单（BridgeContract）与鸿蒙安装检测查询项（AppQueries + querySchemes），inbound 等其余片段未接。
生成物不写时间戳，同一快照重复生成逐字相同。
"""

import json
import os
import re
import shutil
import sys
import tempfile
from ds02_test_data import build_test_outputs
import gen_theme

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SNAPSHOT = os.path.join(ROOT, "contracts", "snapshot")
MODULE = os.path.join("common", "generated")
HEADER = "// 生成物，禁止手改；来源 contract.lock（tools/codegen/gen.py 生成）\n"

# 生成物自身使用的类型名；契约枚举转换后与它们或 ArkTS 全局类型重名时加前缀 Contract。
RESERVED_TYPE_NAMES = {
    "ContractEnums", "RetryKind", "ErrorCodeInfo", "ErrorCodes", "RouteKind", "RouteSpec", "Routes",
    "DebugRoutes", "AppStoreSpec", "AppStores", "AppQueries", "ApiOperation", "ApiOperations", "AppVersionCheckExample", "BridgeMethodSpec", "BridgeMethods", "BridgeErrors", "BridgeSignedPath", "BridgeContract", "DefaultTexts", "DesignTokens",
    "ClientEvent", "ClientEvents", "ClientEventValue", "DeviceHashSeeds", "BundledConfig", "DefaultHomePage",
    "Object", "Function", "String", "Number", "Boolean", "Symbol", "Array", "Map", "Set", "Date",
    "Error", "Promise", "JSON", "Math", "RegExp", "Record", "Partial", "Required", "Readonly",
    "BigInt", "Intl", "Reflect", "Proxy", "WeakMap", "WeakSet", "Color", "Resource", "Context",
}


class GenError(Exception):
    pass


def load(rel):
    path = os.path.join(SNAPSHOT, rel)
    if not os.path.isfile(path):
        raise GenError("快照缺文件：contracts/snapshot/" + rel + "（先跑 tools/contracts/sync.sh）")
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def read_text(rel):
    with open(os.path.join(SNAPSHOT, rel), encoding="utf-8") as f:
        return f.read()


def ts_str(value):
    """ArkTS 单引号字符串字面量。"""
    out = []
    for ch in value:
        code = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == "'":
            out.append("\\'")
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif ch == "\t":
            out.append("\\t")
        elif code < 0x20 or code in (0x2028, 0x2029, 0x7F):
            out.append("\\u%04x" % code)
        else:
            out.append(ch)
    return "'" + "".join(out) + "'"


def ts_nullable_str(value):
    return "null" if value is None else ts_str(value)


def upper_camel(snake):
    parts = [p for p in re.split(r"[^A-Za-z0-9]+", snake) if p]
    name = "".join(p[:1].upper() + p[1:] for p in parts)
    if not name or name[0].isdigit():
        name = "V" + name
    return name


def upper_snake(raw):
    name = re.sub(r"[^A-Za-z0-9]+", "_", raw).strip("_").upper()
    if not name:
        raise GenError("无法转换的枚举值 %r" % raw)
    if name[0].isdigit():
        name = "V_" + name
    return name


def enum_type_name(key):
    name = upper_camel(key)
    if name in RESERVED_TYPE_NAMES:
        name = "Contract" + name
    return name


# ---------------------------------------------------------------- 枚举


def collect_enums():
    enum_dir = os.path.join(SNAPSHOT, "contracts", "enums")
    if not os.path.isdir(enum_dir):
        raise GenError("快照缺 contracts/enums/")
    result = []  # [(key, [raw...])]
    seen = {}
    for fname in sorted(os.listdir(enum_dir)):
        if not fname.endswith(".json"):
            continue
        rel = "contracts/enums/" + fname
        data = load(rel)
        for key, definition in data["enums"].items():
            if key in seen:
                raise GenError("枚举 %s 在 %s 与 %s 重复定义" % (key, seen[key], rel))
            seen[key] = rel
            values = definition.get("values")
            if not isinstance(values, dict) or not values:
                raise GenError("%s:%s 没有 values" % (rel, key))
            result.append((key, list(values.keys())))
    return result


def gen_enums(enums):
    lines = [HEADER, "// 契约枚举：contracts/enums/*.yaml。未知取值由 parseXxx 返回 undefined（不抛错），即 ArkTS 侧的 unknown。\n"]
    type_names = {}
    for key, values in enums:
        tname = enum_type_name(key)
        if tname in type_names.values():
            raise GenError("枚举类型名冲突：%s" % tname)
        type_names[key] = tname
        members = []
        used = set()
        for raw in values:
            member = upper_snake(raw)
            if member in used:
                raise GenError("枚举 %s 的成员名冲突：%s" % (key, member))
            used.add(member)
            members.append((member, raw))
        lines.append("")
        lines.append("/** 契约枚举 %s */" % key)
        lines.append("export enum %s {" % tname)
        lines.append(",\n".join("  %s = %s" % (m, ts_str(r)) for m, r in members))
        lines.append("}")
        lines.append("")
        lines.append("export function parse%s(raw: string): %s | undefined {" % (tname, tname))
        lines.append("  switch (raw) {")
        for m, r in members:
            lines.append("    case %s:" % ts_str(r))
            lines.append("      return %s.%s;" % (tname, m))
        lines.append("    default:")
        lines.append("      return undefined;")
        lines.append("  }")
        lines.append("}")
    lines.append("")
    lines.append("/** 全部契约枚举：蛇形原名 → 契约顺序的 raw 值。 */")
    lines.append("export class ContractEnums {")
    lines.append("  static readonly all: Map<string, string[]> = ContractEnums.build();")
    lines.append("")
    lines.append("  private static build(): Map<string, string[]> {")
    lines.append("    const all: Map<string, string[]> = new Map<string, string[]>();")
    for key, values in enums:
        lines.append("    all.set(%s, [%s]);" % (ts_str(key), ", ".join(ts_str(v) for v in values)))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n", type_names


# ---------------------------------------------------------------- 错误码

RETRY_KINDS = ["never", "after_action", "later", "immediate", "not_applicable"]


def gen_error_codes():
    data = load("contracts/error-codes.json")
    lines = [HEADER, "// 错误码表：contracts/error-codes.yaml（含废弃与 P1 码）。\n"]
    lines.append("export enum RetryKind {")
    lines.append(",\n".join("  %s = %s" % (upper_snake(k), ts_str(k)) for k in RETRY_KINDS))
    lines.append("}")
    lines.append("")
    lines.append("""export class ErrorCodeInfo {
  readonly code: number;
  readonly http: number;
  readonly retryKind: RetryKind;
  readonly retryKindByReason: Map<string, RetryKind>;
  readonly isDeprecated: boolean;
  readonly isP1: boolean;

  constructor(code: number, http: number, retryKind: RetryKind, retryKindByReason: Map<string, RetryKind>,
    isDeprecated: boolean, isP1: boolean) {
    this.code = code;
    this.http = http;
    this.retryKind = retryKind;
    this.retryKindByReason = retryKindByReason;
    this.isDeprecated = isDeprecated;
    this.isP1 = isP1;
  }
}

function reasons(keys: string[], kinds: RetryKind[]): Map<string, RetryKind> {
  const map: Map<string, RetryKind> = new Map<string, RetryKind>();
  for (let i: number = 0; i < keys.length; i++) {
    map.set(keys[i], kinds[i]);
  }
  return map;
}

export class ErrorCodes {
  static readonly all: Map<number, ErrorCodeInfo> = ErrorCodes.build();

  static info(code: number): ErrorCodeInfo | undefined {
    return ErrorCodes.all.get(code);
  }

  private static build(): Map<number, ErrorCodeInfo> {
    const all: Map<number, ErrorCodeInfo> = new Map<number, ErrorCodeInfo>();""")
    seen = set()

    def rk(value, where):
        if value not in RETRY_KINDS:
            raise GenError("错误码 %s 的 retry_kind 未知：%r" % (where, value))
        return "RetryKind." + upper_snake(value)

    for row in data["codes"]:
        code = row["code"]
        if not isinstance(code, int) or code in seen:
            raise GenError("错误码非法或重复：%r" % code)
        seen.add(code)
        by_reason = row.get("retry_kind_by_reason") or {}
        reason_keys = ", ".join(ts_str(k) for k in by_reason)
        reason_kinds = ", ".join(rk(v, code) for v in by_reason.values())
        lines.append("    all.set(%d, new ErrorCodeInfo(%d, %d, %s, reasons([%s], [%s]), %s, %s));" % (
            code, code, int(row["http"]), rk(row.get("retry_kind"), code), reason_keys, reason_kinds,
            "true" if row.get("deprecated") is True else "false",
            "true" if row.get("phase") == "P1" else "false"))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- 路由


def route_specs(route_entry_type, route_entry_values, debug_only):
    data = load("contracts/routes.json")
    agent_guide_accounts = agent_guide_account_values()
    out = []
    for name, route in data["routes"].items():
        if bool(route.get("debug_only")) != debug_only:
            continue
        kind = route.get("kind")
        if kind not in ("native", "h5"):
            raise GenError("路由 %s 的 kind 未知：%r" % (name, kind))
        auth = route.get("auth")
        if not isinstance(auth, str):
            raise GenError("路由 %s 缺 auth" % name)
        since = route.get("since") or {}
        entries = route.get("entry") or []
        for e in entries:
            if e not in route_entry_values:
                raise GenError("路由 %s 的 entry %r 不在 route_entry 枚举里" % (name, e))
        entry_src = ", ".join("%s.%s" % (route_entry_type, upper_snake(e)) for e in entries)
        agent_guide = route.get("agent_guide", False)
        if not isinstance(agent_guide, bool):
            raise GenError("路由 %s 的 agent_guide 不是布尔" % name)
        account = route.get("agent_guide_account")
        if account is not None and account not in agent_guide_accounts:
            raise GenError("路由 %s 的 agent_guide_account %r 不在契约取值 %r 里" % (name, account, agent_guide_accounts))
        if account is not None and agent_guide:
            raise GenError("路由 %s 同时声明 agent_guide 与 agent_guide_account" % name)
        params, required, additional = route_params(name, route.get("params"))
        out.append("    all.set(%s, new RouteSpec(%s, RouteKind.%s, %s, %s, [%s], %s, %s, %s, %s,\n"
                   "      [%s], [%s], %s));" % (
            ts_str(name), ts_str(name), upper_snake(kind), ts_str(auth), ts_nullable_str(since.get("harmony")),
            entry_src, ts_nullable_str(route.get("h5_path")), "true" if debug_only else "false",
            "true" if agent_guide else "false", ts_nullable_str(account),
            ", ".join(params), ", ".join(ts_str(r) for r in required), "true" if additional else "false"))
    return out


# routes.json params 用到的 JSON Schema 关键字；出现别的关键字时报错，免得生成物悄悄漏掉约束。
PARAM_TYPES = ("string", "integer", "number", "boolean", "object", "array")
# CT-LOCK-02：a7c9f1fc 的 Agreement.version（integer, minimum 1）带来 minimum。
PARAM_KEYWORDS = {"type", "enum", "minLength", "maxLength", "minimum", "pattern", "description", "additionalProperties"}


def agent_guide_account_values():
    """agent_guide_account 的契约取值：从 routes.json $comment 里「agent_guide_account (a | b | c)」读出。"""
    comment = load("contracts/routes.json").get("$comment", "")
    m = re.search(r"agent_guide_account \(([a-z_ |]+)\)", comment)
    if not m:
        raise GenError("routes.json $comment 里找不到 agent_guide_account 的取值说明")
    return [v.strip() for v in m.group(1).split("|") if v.strip()]


def route_params(name, schema):
    if not isinstance(schema, dict) or schema.get("type") != "object":
        raise GenError("路由 %s 的 params 不是 object schema" % name)
    unknown = set(schema) - {"type", "additionalProperties", "properties", "required"}
    if unknown:
        raise GenError("路由 %s 的 params 有未支持的关键字 %r" % (name, sorted(unknown)))
    additional = schema.get("additionalProperties", True)
    if not isinstance(additional, bool):
        raise GenError("路由 %s 的 additionalProperties 不是布尔" % name)
    required = schema.get("required", [])
    props = schema.get("properties", {})
    for r in required:
        if r not in props:
            raise GenError("路由 %s 的必填参数 %s 没有定义" % (name, r))
    out = []
    for pname, p in props.items():
        extra = set(p) - PARAM_KEYWORDS
        if extra:
            raise GenError("路由 %s 参数 %s 有未支持的关键字 %r" % (name, pname, sorted(extra)))
        ptype = p.get("type")
        if ptype not in PARAM_TYPES:
            raise GenError("路由 %s 参数 %s 的 type 未知：%r" % (name, pname, ptype))
        enum = p.get("enum")
        if enum is not None and (not isinstance(enum, list) or not all(isinstance(v, str) for v in enum)):
            raise GenError("路由 %s 参数 %s 的 enum 只支持字符串" % (name, pname))
        for k in ("minLength", "maxLength"):
            if k in p and (not isinstance(p[k], int) or isinstance(p[k], bool)):
                raise GenError("路由 %s 参数 %s 的 %s 不是整数" % (name, pname, k))
        if "minimum" in p:
            if ptype not in ("integer", "number"):
                raise GenError("路由 %s 参数 %s 的 minimum 只用于 integer / number" % (name, pname))
            if not isinstance(p["minimum"], (int, float)) or isinstance(p["minimum"], bool):
                raise GenError("路由 %s 参数 %s 的 minimum 不是数字" % (name, pname))
        out.append("new RouteParamSpec(%s, RouteParamType.%s, %s, %s, %s, %s%s)" % (
            ts_str(pname), upper_snake(ptype),
            "null" if enum is None else "[" + ", ".join(ts_str(v) for v in enum) + "]",
            "null" if "minLength" not in p else str(p["minLength"]),
            "null" if "maxLength" not in p else str(p["maxLength"]),
            ts_nullable_str(p.get("pattern")),
            "" if "minimum" not in p else ", " + (str(p["minimum"]) if isinstance(p["minimum"], int) else repr(p["minimum"]))))
    return out, required, additional


def gen_routes(route_entry_type, route_entry_values):
    lines = [HEADER, "// 路由表：contracts/routes.json。debug_only 路由不在这里，只生成到 src/staging（DebugRoutes）。\n"]
    lines.append("import { %s } from './ContractEnums';" % route_entry_type)
    lines.append("")
    lines.append("""export enum RouteKind {
  NATIVE = 'native',
  H5 = 'h5'
}

export enum RouteParamType {
  STRING = 'string',
  INTEGER = 'integer',
  NUMBER = 'number',
  BOOLEAN = 'boolean',
  OBJECT = 'object',
  ARRAY = 'array'
}

/** routes.json params.properties 的一项（只含契约用到的 JSON Schema 关键字；缺省为 null）。 */
export class RouteParamSpec {
  readonly name: string;
  readonly type: RouteParamType;
  readonly enumValues: string[] | null;
  readonly minLength: number | null;
  readonly maxLength: number | null;
  readonly pattern: string | null;
  /** 数值下限（含），integer / number 参数用（CT-LOCK-02 起：Agreement.version）。 */
  readonly minimum: number | null;

  constructor(name: string, type: RouteParamType, enumValues: string[] | null, minLength: number | null,
    maxLength: number | null, pattern: string | null, minimum: number | null = null) {
    this.name = name;
    this.type = type;
    this.enumValues = enumValues;
    this.minLength = minLength;
    this.maxLength = maxLength;
    this.pattern = pattern;
    this.minimum = minimum;
  }
}

export class RouteSpec {
  readonly name: string;
  readonly kind: RouteKind;
  readonly auth: string;
  readonly sinceHarmony: string | null;
  readonly entries: %(t)s[];
  readonly h5Path: string | null;
  readonly debugOnly: boolean;
  /** Agent 页面引导卡可打开的目标（routes.json agent_guide，缺省 false）。 */
  readonly agentGuide: boolean;
  /** 账号安全类路由的引导拒答类别（routes.json agent_guide_account：phone | delete | fund；缺省 null）。 */
  readonly agentGuideAccount: string | null;
  /** params.properties（契约顺序）。 */
  readonly params: RouteParamSpec[];
  readonly requiredParams: string[];
  /** params.additionalProperties（契约里都是 false）。 */
  readonly additionalParams: boolean;

  constructor(name: string, kind: RouteKind, auth: string, sinceHarmony: string | null, entries: %(t)s[],
    h5Path: string | null, debugOnly: boolean, agentGuide: boolean = false, agentGuideAccount: string | null = null,
    params: RouteParamSpec[] = [], requiredParams: string[] = [], additionalParams: boolean = false) {
    this.name = name;
    this.kind = kind;
    this.auth = auth;
    this.sinceHarmony = sinceHarmony;
    this.entries = entries;
    this.h5Path = h5Path;
    this.debugOnly = debugOnly;
    this.agentGuide = agentGuide;
    this.agentGuideAccount = agentGuideAccount;
    this.params = params;
    this.requiredParams = requiredParams;
    this.additionalParams = additionalParams;
  }

  param(name: string): RouteParamSpec | undefined {
    for (const p of this.params) {
      if (p.name === name) {
        return p;
      }
    }
    return undefined;
  }
}

/** 非 debug_only 路由（三套构建配置都有）。 */
export class Routes {
  static readonly all: Map<string, RouteSpec> = Routes.build();

  static spec(name: string): RouteSpec | undefined {
    return Routes.all.get(name);
  }

  private static build(): Map<string, RouteSpec> {
    const all: Map<string, RouteSpec> = new Map<string, RouteSpec>();""" % {"t": route_entry_type})
    lines.extend(route_specs(route_entry_type, route_entry_values, False))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


def gen_debug_routes(route_entry_type, route_entry_values):
    lines = [HEADER, "// debug_only 路由：只在 generated 模块的 staging target（Debug / Staging 配置）编译，Release 产物里没有。\n"]
    lines.append("import { %s } from '../../main/ets/ContractEnums';" % route_entry_type)
    lines.append("import { RouteKind, RouteParamSpec, RouteParamType, RouteSpec } from '../../main/ets/Routes';")
    lines.append("")
    lines.append("export class DebugRoutes {")
    lines.append("  static readonly all: Map<string, RouteSpec> = DebugRoutes.build();")
    lines.append("")
    lines.append("  static spec(name: string): RouteSpec | undefined {")
    lines.append("    return DebugRoutes.all.get(name);")
    lines.append("  }")
    lines.append("")
    lines.append("  private static build(): Map<string, RouteSpec> {")
    lines.append("    const all: Map<string, RouteSpec> = new Map<string, RouteSpec>();")
    lines.extend(route_specs(route_entry_type, route_entry_values, True))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


def gen_core_test_debug_routes(route_entry_type, route_entry_values):
    """debug_only 路由表的测试副本（core 本机单测按 default target 编译，拿不到 generated 的 staging 源码）。
    与 DebugRoutes 同一生成函数产出；只在 core 的 src/test，不进任何产物。"""
    lines = [HEADER, "// debug_only 路由表的测试副本（APP-02a）：core 单测在 default target 下模拟 Debug / Staging 构建注册调试路由。\n"
             "// 只在 src/test，不进产物；内容与 generated/src/staging/ets/DebugRoutes.ets 同源。\n"]
    lines.append("import { %s, RouteKind, RouteParamSpec, RouteParamType, RouteSpec } from 'generated';" % route_entry_type)
    lines.append("")
    lines.append("export class TestDebugRoutes {")
    lines.append("  static readonly all: Map<string, RouteSpec> = TestDebugRoutes.build();")
    lines.append("")
    lines.append("  private static build(): Map<string, RouteSpec> {")
    lines.append("    const all: Map<string, RouteSpec> = new Map<string, RouteSpec>();")
    lines.extend(route_specs(route_entry_type, route_entry_values, True))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


def debug_route_names():
    data = load("contracts/routes.json")
    return [n for n, r in data["routes"].items() if r.get("debug_only")]


# ---------------------------------------------------------------- 桥


def gen_bridge():
    data = load("contracts/bridge.schema.json")
    lines = [HEADER, "// 桥方法与桥错误码：contracts/bridge.schema.json。缺省：timeoutMs null、gestureRequired false、sinceHarmony null。\n"]
    lines.append("""export class BridgeMethodSpec {
  readonly name: string;
  readonly level: string;
  readonly timeoutMs: number | null;
  readonly sinceHarmony: string | null;
  readonly gestureRequired: boolean;

  constructor(name: string, level: string, timeoutMs: number | null, sinceHarmony: string | null,
    gestureRequired: boolean) {
    this.name = name;
    this.level = level;
    this.timeoutMs = timeoutMs;
    this.sinceHarmony = sinceHarmony;
    this.gestureRequired = gestureRequired;
  }
}

export class BridgeMethods {
  static readonly all: Map<string, BridgeMethodSpec> = BridgeMethods.build();

  static spec(name: string): BridgeMethodSpec | undefined {
    return BridgeMethods.all.get(name);
  }

  private static build(): Map<string, BridgeMethodSpec> {
    const all: Map<string, BridgeMethodSpec> = new Map<string, BridgeMethodSpec>();""")
    for name, m in data["methods"].items():
        level = m.get("level")
        if not isinstance(level, str):
            raise GenError("桥方法 %s 缺 level" % name)
        timeout = m.get("timeout_ms")
        if timeout is not None and not isinstance(timeout, int):
            raise GenError("桥方法 %s 的 timeout_ms 不是整数" % name)
        since = m.get("since") or {}
        lines.append("    all.set(%s, new BridgeMethodSpec(%s, %s, %s, %s, %s));" % (
            ts_str(name), ts_str(name), ts_str(level), "null" if timeout is None else str(timeout),
            ts_nullable_str(since.get("harmony")), "true" if m.get("gesture_required") is True else "false"))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    lines.append("")
    lines.append("export class BridgeErrors {")
    lines.append("  static readonly all: Map<number, string> = BridgeErrors.build();")
    lines.append("")
    lines.append("  private static build(): Map<number, string> {")
    lines.append("    const all: Map<number, string> = new Map<number, string>();")
    for code, desc in data["errors"].items():
        if not re.fullmatch(r"[0-9]+", code) or not isinstance(desc, str):
            raise GenError("桥错误码非法：%r" % code)
        lines.append("    all.set(%d, %s);" % (int(code), ts_str(desc)))
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


def gen_bridge_contract():
    """bridge.schema.json 的协议数据（APP-04 / HM-03）：顶层 version、方法 params 的 JSON Schema 子集、$defs、signed_paths、not_exposed、
    events 名单、envelope 的 id 上限，以及 apps.json 里 trade_only 的外跳目标（ext.openApp 的 90403）。
    params 原样转写成 JSON 文本，由 core/bridge 的 BridgeSchema 在运行时按子集关键字校验（与 H5 SDK 同一份 schema）。"""
    data = load("contracts/bridge.schema.json")
    apps = load("contracts/apps.json")
    schema_version = data.get("version")
    if not isinstance(schema_version, int) or isinstance(schema_version, bool):
        raise GenError("bridge.schema.json 顶层 version 不是整数：%r" % (schema_version,))
    envelope = data.get("envelope", {}).get("request", {})
    props = envelope.get("properties", {})
    if props.get("v", {}).get("enum") != [1]:
        raise GenError("bridge envelope.v 不是 [1]")
    id_max = props.get("id", {}).get("maxLength")
    if not isinstance(id_max, int):
        raise GenError("bridge envelope.id 缺 maxLength")
    methods = {}
    for name, m in data["methods"].items():
        params = m.get("params")
        if not isinstance(params, dict):
            raise GenError("桥方法 %s 缺 params" % name)
        methods[name] = params
    schema_text = json.dumps({"methods": methods, "$defs": data.get("$defs", {})}, ensure_ascii=False,
                             sort_keys=False, separators=(",", ":"))
    signed = data.get("signed_paths", [])
    for item in signed:
        if not isinstance(item.get("method"), str) or not isinstance(item.get("path"), str):
            raise GenError("signed_paths 条目非法：%r" % (item,))
    not_exposed = data.get("not_exposed", [])
    events = list(data.get("events", {}).keys())
    events_text = json.dumps(data.get("events", {}), ensure_ascii=False, separators=(",", ":"))
    trade_only = [k for k, v in apps.get("apps", {}).items() if v.get("trade_only") is True]
    share_patterns = []
    sp = data["methods"].get("share.open", {}).get("share_page_paths", {})
    for key, v in sp.items():
        if key.startswith("$"):
            continue
        share_patterns.append(v.get("path_pattern"))
    lines = [HEADER, "// 桥协议数据（APP-04）：contracts/bridge.schema.json 的 params schema、signed_paths、not_exposed、events，",
             "// 与 contracts/apps.json 的 trade_only 目标。params 原样转写为 JSON，由 core/bridge 按 JSON Schema 子集校验。\n"]
    lines.append("export class BridgeSignedPath {")
    lines.append("  readonly method: string;")
    lines.append("  readonly path: string;")
    lines.append("")
    lines.append("  constructor(method: string, path: string) {")
    lines.append("    this.method = method;")
    lines.append("    this.path = path;")
    lines.append("  }")
    lines.append("}")
    lines.append("")
    lines.append("export class BridgeContract {")
    lines.append("  /** bridge.schema.json 顶层 version（LOCK-harmony Q9：bridge_call 的 schema_version 取它，03 §4.7、D10-1612 ④ (i)）。 */")
    lines.append("  static readonly SCHEMA_VERSION: number = %d;" % schema_version)
    lines.append("  /** envelope.v 唯一取值。 */")
    lines.append("  static readonly ENVELOPE_VERSION: number = 1;")
    lines.append("  /** envelope.id 的 maxLength。 */")
    lines.append("  static readonly ENVELOPE_ID_MAX: number = %d;" % id_max)
    lines.append("  /** {\"methods\": {方法名: params schema}, \"$defs\": {...}} 的 JSON 文本。 */")
    lines.append("  static readonly PARAMS_SCHEMA_JSON: string = %s;" % ts_str(schema_text))
    lines.append("  /** signed_paths：net.signedRequest 只签这些 method + path。 */")
    lines.append("  static readonly SIGNED_PATHS: BridgeSignedPath[] = [%s];" % ", ".join(
        "new BridgeSignedPath(%s, %s)" % (ts_str(i["method"]), ts_str(i["path"])) for i in signed))
    lines.append("  /** not_exposed：不开放给 H5 的能力（任何同名调用按不存在处理）。 */")
    lines.append("  static readonly NOT_EXPOSED: string[] = [%s];" % ", ".join(ts_str(x) for x in not_exposed))
    lines.append("  /** events：原生只下发这些事件名。 */")
    lines.append("  static readonly EVENTS: string[] = [%s];" % ", ".join(ts_str(x) for x in events))
    lines.append("  /** events 的 data schema（{事件名: schema}）的 JSON 文本。 */")
    lines.append("  static readonly EVENTS_SCHEMA_JSON: string = %s;" % ts_str(events_text))
    lines.append("  /** apps.json 里 trade_only 的外跳目标（ext.openApp 一律 90403）。 */")
    lines.append("  static readonly TRADE_ONLY_TARGETS: string[] = [%s];" % ", ".join(ts_str(x) for x in trade_only))
    lines.append("  /** share.open 的 share_page_paths[*].path_pattern（null = 未定，按不放行处理）。 */")
    lines.append("  static readonly SHARE_PAGE_PATTERNS: (string | null)[] = [%s];" % ", ".join(
        ts_nullable_str(x) for x in share_patterns))
    lines.append("}")
    return "\n".join(lines) + "\n"


BRIDGE_VECTORS = os.path.join("specs", "bridge-vectors.json")


def gen_bridge_vectors_data():
    """specs/bridge-vectors.json（APP-04，Codex 先写的三端共用向量）。"""
    return gen_vectors_data(BRIDGE_VECTORS, "BRIDGE_VECTORS_JSON",
                            "桥协议与外部页导航向量（APP-04）：specs/bridge-vectors.json 全文，供 BridgeVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


LINK_PATTERN_VECTORS = os.path.join("specs", "link-pattern-vectors.json")


def gen_link_pattern_vectors_data():
    """specs/link-pattern-vectors.json（链接形态表 path_patterns 写法的三端共用向量）。"""
    return gen_vectors_data(LINK_PATTERN_VECTORS, "LINK_PATTERN_VECTORS_JSON",
                            "链接形态表 path_patterns 写法向量：specs/link-pattern-vectors.json 全文，供 LinkPatternWildcard.test.ets "
                            "解析。只在 src/test，不进产物。")


EXTERNAL_NAVIGATION_VECTORS = os.path.join("specs", "external-navigation.vectors.json")


def gen_external_navigation_vectors_data():
    """specs/external-navigation.vectors.json（原样拷自 rebate-platform 的三端共用导航向量）。"""
    return gen_vectors_data(EXTERNAL_NAVIGATION_VECTORS, "EXTERNAL_NAVIGATION_VECTORS_JSON",
                            "第三方页导航向量：specs/external-navigation.vectors.json 全文，供 ExternalNavigationShared.test.ets "
                            "解析。只在 src/test，不进产物。")


LOGIN_VECTORS = os.path.join("specs", "login-vectors.json")


def gen_login_vectors_data():
    """specs/login-vectors.json（APP-05a，Codex 先写的三端共用登录向量）。"""
    return gen_vectors_data(LOGIN_VECTORS, "LOGIN_VECTORS_JSON",
                            "短信登录主链路向量（APP-05a）：specs/login-vectors.json 全文，供 LoginVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


SEARCH_PRODUCT_VECTORS = os.path.join("specs", "search-product-vectors.json")


def gen_search_product_vectors_data():
    """specs/search-product-vectors.json（APP-06a，Codex 先写的三端共用搜索与详情向量）。"""
    return gen_vectors_data(SEARCH_PRODUCT_VECTORS, "SEARCH_PRODUCT_VECTORS_JSON",
                            "搜索与商品详情向量（APP-06a）：specs/search-product-vectors.json 全文，供 SearchProductVector.test.ets "
                            "解析。只在 src/test，不进产物。")


OAUTH_LOGIN_VECTORS = os.path.join("specs", "oauth-login-vectors.json")


def gen_oauth_login_vectors_data():
    """specs/oauth-login-vectors.json（APP-05b，Codex 先写的三端共用第三方登录、绑手机与并号向量）。"""
    return gen_vectors_data(OAUTH_LOGIN_VECTORS, "OAUTH_LOGIN_VECTORS_JSON",
                            "第三方登录、绑手机与并号向量（APP-05b）：specs/oauth-login-vectors.json 全文，供 OAuthLoginVector.test.ets "
                            "解析。只在 src/test，不进产物。")


OPEN_TRADE_VECTORS = os.path.join("specs", "open-trade-vectors.json")


def gen_open_trade_vectors_data():
    """specs/open-trade-vectors.json（APP-06b，Codex 先写的三端共用 open 购买、外跳与授权向量）。"""
    return gen_vectors_data(OPEN_TRADE_VECTORS, "OPEN_TRADE_VECTORS_JSON",
                            "open 购买、外跳与授权向量（APP-06b）：specs/open-trade-vectors.json 全文，供 OpenTradeVector.test.ets "
                            "解析。只在 src/test，不进产物。")


CLIPBOARD_VECTORS = os.path.join("specs", "clipboard-vectors.json")


# HM-05r（编排 D10-133 D9）：importGate 节由 Android 维护，鸿蒙引入字节一致的副本。基准 = rebate-android origin/main
# 4dd38764d07e（FU-AND-0724，specs/clipboard-vectors.json 最后一次改动；373cb22 上内容相同）从 "readPolicyStatus" 行到 "readPolicy": [ 之前
# 的 142 行原文（含 readPolicyStatus 与 importGate，每行带换行）。唯一允许的差异是 D6 的 4 行 platforms（AgentChat 两行只留 ios、
# *_android_0724_g27 两行加 harmony）：把这 4 处还原后逐字节算 sha256 必须等于基准；Android 再改这一节时更新基准与本表，三端同步。
IMPORT_GATE_ANDROID_SHA256 = "58870f224008e54e0507049a40d13baa5e44d3a2e6971a8ab9af7a2f6f6c9303"
IMPORT_GATE_ANDROID_LINES = 142
IMPORT_GATE_D6_EDITS = (
    ('"name":"G11_agent_chat","platforms":["ios"]', '"name":"G11_agent_chat","platforms":["ios","harmony"]'),
    ('"name":"G11_agent_chat_wait_ready","platforms":["ios"]', '"name":"G11_agent_chat_wait_ready","platforms":["ios","harmony"]'),
    ('"name":"G11_agent_chat_android_0724_g27","platforms":["android","harmony"]',
     '"name":"G11_agent_chat_android_0724_g27","platforms":["android"]'),
    ('"name":"G11_agent_chat_wait_ready_android_0724_g27","platforms":["android","harmony"]',
     '"name":"G11_agent_chat_wait_ready_android_0724_g27","platforms":["android"]'),
)


def check_import_gate_sync(text):
    """clipboard-vectors.json 的 readPolicyStatus + importGate 原文与 Android 基准逐字节一致（D6 的 4 处除外）。"""
    import hashlib
    lines = text.split("\n")
    try:
        start = next(i for i, line in enumerate(lines) if line.startswith('  "readPolicyStatus"'))
        end = next(i for i, line in enumerate(lines) if line == '  "readPolicy": [')
    except StopIteration:
        raise GenError("%s 缺 readPolicyStatus / importGate 节或 readPolicy 节（HM-05r D9：importGate 字节级同步 Android）" % CLIPBOARD_VECTORS)
    if end - start != IMPORT_GATE_ANDROID_LINES:
        raise GenError("%s importGate 节行数 %d ≠ Android 基准 %d" % (CLIPBOARD_VECTORS, end - start, IMPORT_GATE_ANDROID_LINES))
    block = "\n".join(lines[start:end]) + "\n"
    for harmony, android in IMPORT_GATE_D6_EDITS:
        if block.count(harmony) != 1:
            raise GenError("%s importGate 缺 D6 改动或重复：%s" % (CLIPBOARD_VECTORS, harmony))
        block = block.replace(harmony, android)
    digest = hashlib.sha256(block.encode("utf-8")).hexdigest()
    if digest != IMPORT_GATE_ANDROID_SHA256:
        raise GenError("%s importGate 与 Android 基准不一致（sha256 %s ≠ %s；只允许 D6 的 4 行 platforms 改动）"
                       % (CLIPBOARD_VECTORS, digest, IMPORT_GATE_ANDROID_SHA256))


def gen_clipboard_vectors_data():
    """specs/clipboard-vectors.json（APP-07，Codex 先写的三端共用剪贴板识别向量；HM-05r 起含 Android 同步的 importGate）。"""
    with open(os.path.join(ROOT, CLIPBOARD_VECTORS), encoding="utf-8") as f:
        check_import_gate_sync(f.read())
    return gen_vectors_data(CLIPBOARD_VECTORS, "CLIPBOARD_VECTORS_JSON",
                            "剪贴板识别向量（APP-07）：specs/clipboard-vectors.json 全文，供 ClipboardVector.test.ets "
                            "解析。只在 src/test，不进产物。")


CLIPBOARD_CANDIDATES_VECTORS = os.path.join("specs", "clipboard-candidates-vectors.json")


def gen_clipboard_candidates_vectors_data():
    """specs/clipboard-candidates-vectors.json（FU-CLIP，Codex 先写的三端共用商品候选、加盐指纹、桥读取与系统分享向量）。"""
    return gen_vectors_data(CLIPBOARD_CANDIDATES_VECTORS, "CLIPBOARD_CANDIDATES_VECTORS_JSON",
                            "剪贴板商品候选向量（FU-CLIP）：specs/clipboard-candidates-vectors.json 全文，供 "
                            "ClipboardCandidatesVector.test.ets 解析。只在 src/test，不进产物。")


CLIPBOARD_HARMONY_VECTORS = os.path.join("specs", "clipboard-harmony-vectors.json")


def gen_clipboard_harmony_vectors_data():
    """specs/clipboard-harmony-vectors.json（HM-05r 测试 v1 / v3：鸿蒙适配器与本机旧键迁移向量，鸿蒙独有）。"""
    return gen_vectors_data(CLIPBOARD_HARMONY_VECTORS, "CLIPBOARD_HARMONY_VECTORS_JSON",
                            "鸿蒙剪贴板适配器与本机旧键迁移向量（HM-05r）：specs/clipboard-harmony-vectors.json 全文，供 "
                            "Hm05rVector.test.ets 解析。只在 src/test，不进产物。")


ORDER_VECTORS = os.path.join("specs", "order-vectors.json")


def gen_order_vectors_data():
    """specs/order-vectors.json（APP-08，Codex 先写的三端共用订单列表、详情与待跟单卡向量）。"""
    return gen_vectors_data(ORDER_VECTORS, "ORDER_VECTORS_JSON",
                            "订单列表、详情与待跟单卡向量（APP-08）：specs/order-vectors.json 全文，供 OrderVector.test.ets "
                            "解析。只在 src/test，不进产物。")


WALLET_VECTORS = os.path.join("specs", "wallet-vectors.json")


def gen_wallet_vectors_data():
    """specs/wallet-vectors.json（APP-09，Codex 先写的三端共用钱包、提现、实名与收款账号向量）。"""
    return gen_vectors_data(WALLET_VECTORS, "WALLET_VECTORS_JSON",
                            "钱包、提现、实名与收款账号向量（APP-09）：specs/wallet-vectors.json 全文，供 WalletVector.test.ets "
                            "解析。只在 src/test，不进产物。")


ME_VECTORS = os.path.join("specs", "me-vectors.json")
SYSTEM_PERMISSIONS = os.path.join("contracts", "snapshot", "specs", "system-permissions.json")


# APP-12v-harmony（brief-harmony H-M10、G-M18）：visualMe 组由 Android 维护，三端逐字节同一份。基准 = rebate-android origin/main c8eac4a
# （APP-12v-a c234526 引入）与 rebate-ios origin/main 9a7b870 的 specs/me-vectors.json 中从 '  "visualMe": {' 行到 '  "visualSettings"' 之前
# 的 253 行原文（两端逐字节相同，sha256 下列，含末行 '  },'）。
# APP-12w-a-harmony 测试作者 v1（brief-a-harmony H-S09，D10-600）：visualSettings 组照 Android d16c686 / iOS 9a7b870 逐字节拷贝（两端全文件
# 相同，拷后鸿蒙全文件与两端逐字节一致），放在 visualMe 之后、文件最后：从 '  "visualSettings": {' 行到文件末 '}' 之前的 286 行原文 sha256
# 必须等于基准。已有各组不在这里核对（逐字节不变由 tools/ci/me12wa/check_settings_visual.py G5 守）。
VISUAL_ME_ANDROID_SHA256 = "20f05b2cc0f0c051c5248029e7250d0b1e5e2407861dfbc7f03c7c81ffece9ef"
VISUAL_ME_ANDROID_LINES = 253
VISUAL_SETTINGS_ANDROID_SHA256 = "0f3e62421e1ec29fa4d2ad37db80a0d74ad0284c1c867fa935e3e482dceb9d60"
VISUAL_SETTINGS_ANDROID_LINES = 286


def check_visual_me_sync(text):
    """me-vectors.json 的 visualMe、visualSettings 两组与 Android / iOS 基准逐字节一致；visualMe 紧接着 visualSettings，visualSettings 是最后一组。"""
    import hashlib
    lines = text.split("\n")
    starts = [i for i, line in enumerate(lines) if line == '  "visualMe": {']
    if len(starts) != 1:
        raise GenError("%s 缺 visualMe 组或出现多次（APP-12v H-M10：visualMe 字节级同步 Android / iOS）" % ME_VECTORS)
    settings = [i for i, line in enumerate(lines) if line == '  "visualSettings": {']
    if len(settings) != 1:
        raise GenError("%s 缺 visualSettings 组或出现多次（APP-12w-a H-S09：visualSettings 字节级同步 Android / iOS）" % ME_VECTORS)
    start, middle = starts[0], settings[0]
    if lines[-2:] != ["}", ""] or lines[-3] != "  }":
        raise GenError("%s visualSettings 必须是最后一组（文件以 '  }\\n}\\n' 结尾）" % ME_VECTORS)
    end = len(lines) - 2
    if middle - start != VISUAL_ME_ANDROID_LINES:
        raise GenError("%s visualMe 组行数 %d ≠ Android 基准 %d（visualMe 之后必须紧接 visualSettings）"
                       % (ME_VECTORS, middle - start, VISUAL_ME_ANDROID_LINES))
    digest = hashlib.sha256(("\n".join(lines[start:middle]) + "\n").encode("utf-8")).hexdigest()
    if digest != VISUAL_ME_ANDROID_SHA256:
        raise GenError("%s visualMe 与 Android / iOS 基准不一致（sha256 %s ≠ %s）" % (ME_VECTORS, digest, VISUAL_ME_ANDROID_SHA256))
    if end - middle != VISUAL_SETTINGS_ANDROID_LINES:
        raise GenError("%s visualSettings 组行数 %d ≠ Android 基准 %d" % (ME_VECTORS, end - middle, VISUAL_SETTINGS_ANDROID_LINES))
    digest = hashlib.sha256(("\n".join(lines[middle:end]) + "\n").encode("utf-8")).hexdigest()
    if digest != VISUAL_SETTINGS_ANDROID_SHA256:
        raise GenError("%s visualSettings 与 Android / iOS 基准不一致（sha256 %s ≠ %s）"
                       % (ME_VECTORS, digest, VISUAL_SETTINGS_ANDROID_SHA256))


def gen_me_vectors_data():
    """specs/me-vectors.json（APP-12，Codex 先写的三端共用向量）+ 锁定契约的 specs/system-permissions.json（隐私中心「系统权限」一节的
    权限清单，G26：测试不另手写清单）。两份原文各成一个常量，同一文件。APP-12v 起 visualMe 组另核对与 Android / iOS 逐字节一致。"""
    with open(os.path.join(ROOT, ME_VECTORS), encoding="utf-8") as f:
        check_visual_me_sync(f.read())
    vectors = gen_vectors_data(ME_VECTORS, "ME_VECTORS_JSON",
                               "「我的」、设置、隐私中心、封禁与申诉、推送上报与客服入口向量（APP-12）：specs/me-vectors.json 全文，"
                               "供 MeVector.test.ets 解析；ME_PERMISSIONS_JSON 是契约快照 specs/system-permissions.json 全文。"
                               "只在 src/test，不进产物。")
    path = os.path.join(ROOT, SYSTEM_PERMISSIONS)
    if not os.path.isfile(path):
        raise GenError("缺 " + SYSTEM_PERMISSIONS)
    with open(path, encoding="utf-8") as f:
        text = f.read()
    try:
        json.loads(text)
    except ValueError as e:
        raise GenError("%s 不是合法 JSON：%s" % (SYSTEM_PERMISSIONS, e))
    return vectors + "\nexport const ME_PERMISSIONS_JSON: string = " + ts_str(text) + ";\n"


PRIVACY_VISUAL_VECTORS = os.path.join("specs", "privacy-visual-vectors.json")
# APP-12w-b-harmony 测试作者 v1（brief-b-harmony H-P14）：specs/privacy-visual-vectors.json 整份照 rebate-android origin/main 56192eb
# （e9fdd94 引入）与 rebate-ios f2d2209 逐字节拷贝（两端全文件相同，128 行，sha256 下列）。鸿蒙不用的字段（behaviorOnlyPermissionEntry、
# photos 状态）不删；鸿蒙差异（个性化失败键 error.50001、staging 假服务 kf 链接）在测试里映射，不改本文件。
PRIVACY_VISUAL_ANDROID_SHA256 = "9306dfda11365c910dce4829dd7fb7b7e7bb8ee10779093048f7a63826936605"
PRIVACY_VISUAL_ANDROID_LINES = 128


def gen_privacy_visual_vectors_data():
    """specs/privacy-visual-vectors.json（APP-12w-b，三端同一份）：全文与 Android / iOS 基准逐字节一致才生成。"""
    import hashlib
    path = os.path.join(ROOT, PRIVACY_VISUAL_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + PRIVACY_VISUAL_VECTORS)
    with open(path, "rb") as f:
        data = f.read()
    lines = data.decode("utf-8").count("\n")
    if lines != PRIVACY_VISUAL_ANDROID_LINES:
        raise GenError("%s 行数 %d ≠ Android / iOS 基准 %d（H-P14：整份逐字节拷贝）" % (PRIVACY_VISUAL_VECTORS, lines,
                                                                         PRIVACY_VISUAL_ANDROID_LINES))
    digest = hashlib.sha256(data).hexdigest()
    if digest != PRIVACY_VISUAL_ANDROID_SHA256:
        raise GenError("%s 与 Android / iOS 基准不一致（sha256 %s ≠ %s；H-P14：鸿蒙差异在测试里映射，不改文件）"
                       % (PRIVACY_VISUAL_VECTORS, digest, PRIVACY_VISUAL_ANDROID_SHA256))
    return gen_vectors_data(PRIVACY_VISUAL_VECTORS, "PRIVACY_VISUAL_VECTORS_JSON",
                            "隐私中心 / 关于 / 联系客服视觉夹具（APP-12w-b）：specs/privacy-visual-vectors.json 全文，供 "
                            "Me12wbPrivacy.test.ets 解析。只在 src/test，不进产物。")


CTA_KEY_VECTORS = os.path.join("specs", "cta-key-vectors.json")
# FU-X-CTA-KEY-DRIFT-harmony（D10-861）：specs/cta-key-vectors.json 整份照 rebate-ios FU-X-CTA-KEY-DRIFT-ios 逐字节拷贝（95 行，
# sha256 下列；安卓副本同值）。鸿蒙差异（下架判「稍后再试」+ error.30141，D10-907 ①）在测试里映射，不改本文件。
# LOCK-harmony（D10-2108，锁 d47f660e5）：只换第 4 行 contractCommit 后的值，与 rebate-ios 94abbe0、rebate-android 9f015b2 逐字节相同。
# 2026-12-22 升锁 3be055c2：只换第 4 行 contractCommit 后的值，其余与 rebate-ios / rebate-android 主干逐字节相同。
CTA_VECTORS_IOS_SHA256 = "4adf45c14eff15830ee8f99fd1c75489a674ee031fbc196150d84fd86c3410b6"
CTA_VECTORS_IOS_LINES = 95


def gen_cta_key_vectors_data():
    """specs/cta-key-vectors.json（三端同一份）：全文与 iOS 基准逐字节一致才生成 designsystem 本机单测的字符串常量。"""
    import hashlib
    path = os.path.join(ROOT, CTA_KEY_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + CTA_KEY_VECTORS)
    with open(path, "rb") as f:
        data = f.read()
    lines = data.decode("utf-8").count("\n")
    if lines != CTA_VECTORS_IOS_LINES:
        raise GenError("%s 行数 %d ≠ iOS 基准 %d（D10-861：三端逐字节照抄）" % (CTA_KEY_VECTORS, lines,
                                                                    CTA_VECTORS_IOS_LINES))
    digest = hashlib.sha256(data).hexdigest()
    if digest != CTA_VECTORS_IOS_SHA256:
        raise GenError("%s 与 iOS 基准不一致（sha256 %s ≠ %s；D10-907：鸿蒙差异在测试里映射，不改文件）"
                       % (CTA_KEY_VECTORS, digest, CTA_VECTORS_IOS_SHA256))
    return gen_vectors_data(CTA_KEY_VECTORS, "CTA_KEY_VECTORS_JSON",
                            "购买按钮 cta 文案键向量（FU-X-CTA-KEY-DRIFT）：specs/cta-key-vectors.json 全文，供 "
                            "CtaKeyVector.test.ets 解析。只在 src/test，不进产物。")


REALNAME_VECTORS = os.path.join("specs", "realname-submit-vectors.json")
# FU-HM-REALNAME-API-harmony（D10-887 ⑥）：specs/realname-submit-vectors.json 整份照 rebate-ios 75eb599 逐字节拷贝（41 行，sha256 下列；安卓副本同值）。
# 鸿蒙差异在测试映射，不改本文件（任务书 §4）。常量名不带 KEY / TOKEN（gitleaks generic-api-key，见 CTA 交回 §5-2）。
# LOCK-harmony（D10-2108，锁 d47f660e5）：只换第 4 行 contractCommit 后的值，与 rebate-ios 94abbe0、rebate-android 9f015b2 逐字节相同。
# 2026-12-22 升锁 3be055c2：只换第 4 行 contractCommit 后的值，其余与 rebate-ios / rebate-android 主干逐字节相同。
REALNAME_VECTORS_IOS_SHA256 = "e3d1dbee647db1023b2ed1f297b8738be8042c3a46b9f438cacd870de3302073"
REALNAME_VECTORS_IOS_LINES = 41


def gen_realname_vectors_data():
    """specs/realname-submit-vectors.json（三端同一份）：全文与 iOS 基准逐字节一致才生成 core 本机单测的字符串常量。"""
    import hashlib
    path = os.path.join(ROOT, REALNAME_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + REALNAME_VECTORS)
    with open(path, "rb") as f:
        data = f.read()
    lines = data.decode("utf-8").count("\n")
    if lines != REALNAME_VECTORS_IOS_LINES:
        raise GenError("%s 行数 %d ≠ iOS 基准 %d（D10-887 ⑥：三端逐字节照抄）" % (REALNAME_VECTORS, lines,
                                                                     REALNAME_VECTORS_IOS_LINES))
    digest = hashlib.sha256(data).hexdigest()
    if digest != REALNAME_VECTORS_IOS_SHA256:
        raise GenError("%s 与 iOS 基准不一致（sha256 %s ≠ %s；鸿蒙差异在测试里映射，不改文件）"
                       % (REALNAME_VECTORS, digest, REALNAME_VECTORS_IOS_SHA256))
    return gen_vectors_data(REALNAME_VECTORS, "REALNAME_VECTORS_JSON",
                            "实名提交向量（FU-X-REALNAME-API）：specs/realname-submit-vectors.json 全文，供 RealnameVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


RISK_APPEAL_VISUAL_VECTORS = os.path.join("specs", "risk-appeal-visual-vectors.json")
# APP-12w-c-harmony 测试作者 v1（brief-c-harmony H-R14）：specs/risk-appeal-visual-vectors.json 整份照 rebate-android origin/main 6557750
# 逐字节拷贝（489 行，sha256 下列；iOS 本地 origin/main 9a7b870 还没有这份文件）。文件里与鸿蒙不符的两处（about_this_file 写锁 a7c9f1f、
# boards note 写「副文案 G-R08 不做」）不改；drafts 表里 H-R03 的四句鸿蒙走契约键，测试按「显示值逐字等于 drafts 值」映射，不改本文件。
RISK_APPEAL_VISUAL_ANDROID_SHA256 = "2144a9a9cfbf7447f100d1367a053e21fb5bb4ed2f915df923921700a711a5f0"
RISK_APPEAL_VISUAL_ANDROID_LINES = 489


def gen_risk_appeal_visual_vectors_data():
    """specs/risk-appeal-visual-vectors.json（APP-12w-c，三端同一份）：全文与 Android 基准逐字节一致才生成。"""
    import hashlib
    path = os.path.join(ROOT, RISK_APPEAL_VISUAL_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + RISK_APPEAL_VISUAL_VECTORS)
    with open(path, "rb") as f:
        data = f.read()
    lines = data.decode("utf-8").count("\n")
    if lines != RISK_APPEAL_VISUAL_ANDROID_LINES:
        raise GenError("%s 行数 %d ≠ Android 基准 %d（H-R14：整份逐字节拷贝）" % (RISK_APPEAL_VISUAL_VECTORS, lines,
                                                                  RISK_APPEAL_VISUAL_ANDROID_LINES))
    digest = hashlib.sha256(data).hexdigest()
    if digest != RISK_APPEAL_VISUAL_ANDROID_SHA256:
        raise GenError("%s 与 Android 基准不一致（sha256 %s ≠ %s；H-R14：鸿蒙差异在测试里映射，不改文件）"
                       % (RISK_APPEAL_VISUAL_VECTORS, digest, RISK_APPEAL_VISUAL_ANDROID_SHA256))
    return gen_vectors_data(RISK_APPEAL_VISUAL_VECTORS, "RISK_APPEAL_VISUAL_VECTORS_JSON",
                            "账号状态 / 申诉视觉夹具（APP-12w-c）：specs/risk-appeal-visual-vectors.json 全文，供 "
                            "Me12wcRisk.test.ets 解析。只在 src/test，不进产物。")


HOME_VECTORS = os.path.join("specs", "home-sdui-vectors.json")


def gen_home_vectors_data():
    """specs/home-sdui-vectors.json（APP-11，Codex 先写的三端共用首页 SDUI 向量）。"""
    return gen_vectors_data(HOME_VECTORS, "HOME_VECTORS_JSON",
                            "首页 SDUI 向量（APP-11）：specs/home-sdui-vectors.json 全文，供 HomeVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


AGENT_VECTORS = os.path.join("specs", "agent-vectors.json")
AGENT_FIXTURE_DIR = "contracts/fixtures/agent-streams"


def gen_agent_vectors_data():
    """specs/agent-vectors.json（APP-10，Codex 先写的三端共用 Agent 流、卡片、文本与策略向量）。"""
    return gen_vectors_data(AGENT_VECTORS, "AGENT_VECTORS_JSON",
                            "Agent 向量（APP-10）：specs/agent-vectors.json 全文，供 AgentVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


AGENT_TRANSPORT_VECTORS = os.path.join("specs", "agent-transport-vectors.json")


def gen_agent_transport_vectors_data():
    """specs/agent-transport-vectors.json（APP-10b，Codex 先写的三端共用 Agent 真实流式传输、历史、反馈、举报向量）。"""
    return gen_vectors_data(AGENT_TRANSPORT_VECTORS, "AGENT_TRANSPORT_VECTORS_JSON",
                            "Agent 传输向量（APP-10b）：specs/agent-transport-vectors.json 全文，供 AgentTransportVector.test.ets "
                            "解析。只在 src/test，不进产物。")


ACCOUNT_VECTORS = os.path.join("specs", "account-vectors.json")


def gen_account_vectors_data():
    """specs/account-vectors.json（APP-13a，Codex 先写的三端共用注销、换手机号、二次验证与入口裁剪向量）。"""
    return gen_vectors_data(ACCOUNT_VECTORS, "ACCOUNT_VECTORS_JSON",
                            "注销与换手机号向量（APP-13a）：specs/account-vectors.json 全文，供 AccountVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


def agent_fixture_texts():
    """契约快照里的 Agent 流样例（APP-10 §2 第 1 条：sync.sh 原样拷贝的 ndjson）；按文件名排序，逐行校验是 JSON 对象。"""
    base = os.path.join(SNAPSHOT, *AGENT_FIXTURE_DIR.split("/"))
    if not os.path.isdir(base):
        raise GenError("快照缺目录：contracts/snapshot/" + AGENT_FIXTURE_DIR + "（先跑 tools/contracts/sync.sh）")
    names = sorted(n for n in os.listdir(base) if n.endswith(".ndjson"))
    if not names:
        raise GenError("contracts/snapshot/" + AGENT_FIXTURE_DIR + " 下没有 ndjson")
    result = []
    for name in names:
        text = read_text(AGENT_FIXTURE_DIR + "/" + name)
        for i, line in enumerate(text.splitlines()):
            if not line:
                continue
            try:
                node = json.loads(line)
            except ValueError as e:
                raise GenError("%s 第 %d 行不是合法 JSON：%s" % (name, i + 1, e))
            if not isinstance(node, dict):
                raise GenError("%s 第 %d 行不是 JSON 对象" % (name, i + 1))
        result.append((name, text))
    return result


def agent_fixture_map_source(const_name, fn_name):
    lines = ["export const %s: Map<string, string> = %s();" % (const_name, fn_name), "",
             "function %s(): Map<string, string> {" % fn_name,
             "  const map: Map<string, string> = new Map<string, string>();"]
    for name, text in agent_fixture_texts():
        lines.append("  map.set(%s, %s);" % (ts_str(name), ts_str(text)))
    lines.append("  return map;")
    lines.append("}")
    return "\n".join(lines) + "\n"


def gen_agent_stream_fixtures_data():
    """contracts/snapshot/contracts/fixtures/agent-streams/*.ndjson（APP-10）：键为文件名（含 .ndjson），值为原文。"""
    return (HEADER + "// Agent 流样例（APP-10）：契约快照 contracts/fixtures/agent-streams/ 下每个 ndjson 的原文，"
            "供 AgentVector.test.ets 与 Agent 集成测试逐行喂入。只在 src/test，不进产物。\n\n"
            + agent_fixture_map_source("AGENT_STREAM_FIXTURES", "buildAgentStreamFixtures"))


def gen_agent_debug_fixtures():
    """同一批 ndjson 原文（APP-10 §3 鸿蒙）：只进 entry 的 staging 源码集，Debug 假服务按 couli_debug_agent_fixture <名字> 下发。"""
    return (HEADER.replace("来源 contract.lock", "来源 contract.lock（contracts/fixtures/agent-streams）")
            + "// Debug / Staging 专用（entry staging 源码集）：Agent 流样例原文，本机假服务把指定 fixture 逐行转成 SSE 下发。\n\n"
            + agent_fixture_map_source("AGENT_DEBUG_FIXTURES", "buildAgentDebugFixtures"))


def default_home_text():
    """包内 default_home.json（APP-11 G17）：逐项取向量 goldenPages.default_home（三端同一来源），按固定格式序列化。"""
    path = os.path.join(ROOT, HOME_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + HOME_VECTORS)
    with open(path, encoding="utf-8") as f:
        vectors = json.load(f)
    page = vectors.get("goldenPages", {}).get("default_home")
    if not isinstance(page, dict):
        raise GenError(HOME_VECTORS + " 缺 goldenPages.default_home")
    text = json.dumps(page, ensure_ascii=False, indent=2) + "\n"
    for _path, leaf in string_leaves(page):
        if re.search(r"https?://", leaf):
            raise GenError("包内默认首页不得引用网络图片或链接：%r" % leaf)
    return text


def gen_home_golden_pages():
    """goldenPages 原文（APP-11 R1-17）：Debug / Staging 本机假服务按 golden:<名字> 场景逐页原样下发，截图与 fixture 一一对应。
    只进 entry 的 staging 源码集（Release 不编译）。"""
    path = os.path.join(ROOT, HOME_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + HOME_VECTORS)
    with open(path, encoding="utf-8") as f:
        vectors = json.load(f)
    pages = vectors.get("goldenPages")
    if not isinstance(pages, dict) or not pages:
        raise GenError(HOME_VECTORS + " 缺 goldenPages")
    text = json.dumps(pages, ensure_ascii=False, sort_keys=False)
    return (HEADER.replace("来源 contract.lock", "来源 specs/home-sdui-vectors.json goldenPages")
            + "// Debug / Staging 专用（entry staging 源码集）：首页 golden 样例原文，本机假服务按场景 golden:<名字> 逐页原样下发（R1-17）。\n\n"
            + "export const HOME_GOLDEN_PAGES_JSON: string = " + ts_str(text) + ";\n"
            + "export const HOME_GOLDEN_PAGE_NAMES: string[] = " + json.dumps(list(pages.keys())) + ";\n")


def gen_default_home(text):
    lines = [HEADER.replace("来源 contract.lock", "来源 specs/home-sdui-vectors.json goldenPages.default_home"),
             "// 包内默认首页（APP-11 G17；03 §6.2 第 4 步三级兜底的最后一级）：与 resources/rawfile/default_home.json 同一份文本\n"
             "// （gen.py 同时产出，--check 保证与向量一致）。只含不依赖数据源的金刚区与双入口卡；没有 banner、公告、商品卡、popup。\n"
             "// TODO(N-35)：CT-07 / F1-02 给出正式文件后改为按契约产物生成。\n"]
    lines.append("export class DefaultHomePage {")
    lines.append("  /** 页面配置 JSON 文本。 */")
    lines.append("  static readonly DATA_JSON: string = %s;" % ts_str(text))
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- 文案


def gen_texts():
    data = load("contracts/texts.default.json")
    lines = [HEADER, "// 包内默认文案：contracts/texts.default.json。同一份快照也原样复制到 resources/rawfile/texts.default.json，\n"
             "// 运行时由客户端装配已核对过的配置与字典。默认表和兜底表独立不变，两者由 gen.py 同时产出。\n"]
    lines.append("export class DefaultTexts {")
    lines.append("  private static readonly texts: Map<string, string> = DefaultTexts.buildTexts();")
    lines.append("  private static readonly fallbacks: Map<string, string> = DefaultTexts.buildFallbacks();")
    lines.append("")
    lines.append("  private static overrides: Map<string, string> = new Map<string, string>();")
    lines.append("")
    lines.append("  static setOverrides(texts: Map<string, string>): void {")
    lines.append("    DefaultTexts.overrides = new Map<string, string>(texts);")
    lines.append("  }")
    lines.append("")
    lines.append("  static text(key: string): string | undefined {")
    lines.append("    return DefaultTexts.overrides.get(key) ?? DefaultTexts.bundled(key);")
    lines.append("  }")
    lines.append("")
    lines.append("  static bundled(key: string): string | undefined {")
    lines.append("    return DefaultTexts.texts.get(key);")
    lines.append("  }")
    lines.append("")
    lines.append("  static fallback(key: string): string | undefined {")
    lines.append("    return DefaultTexts.fallbacks.get(key);")
    lines.append("  }")
    lines.append("")
    lines.append("  static allKeys(): string[] {")
    lines.append("    return Array.from(DefaultTexts.texts.keys());")
    lines.append("  }")
    for method, table in (("buildTexts", data["texts"]), ("buildFallbacks", data["fallbacks"])):
        lines.append("")
        lines.append("  private static %s(): Map<string, string> {" % method)
        lines.append("    const map: Map<string, string> = new Map<string, string>();")
        for k, v in table.items():
            if not isinstance(v, str):
                raise GenError("文案 %s 不是字符串" % k)
            lines.append("    map.set(%s, %s);" % (ts_str(k), ts_str(v)))
        lines.append("    return map;")
        lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- 令牌


# 显式已知分组表（D10-3257 (1)，照 iOS D10-3148）：tokens 下只认这些顶层分组，键名区分大小写。
# TOKEN_GENERATED_GROUPS：本端生成（gen_tokens 读 color / space / radius / font / interaction / component / focus / shadow，
#   gen_theme 读 color / shadow）。
# TOKEN_SKIPPED_GROUPS：已知、原生不生成。motion 只给 Web 用，原生三端按平台默认动效、不读 motion 令牌
#   （00 D37、D10-837）；三端同口径跳过（D10-3147 (1) 甲、D10-3257 (1)）。整棵子树不读、不校验。
# 表外任何顶层分组都 GenError 并报出分组名：令牌源加了新分组，必须先裁定本端怎么处理，不静默忽略。
TOKEN_GENERATED_GROUPS = ("color", "font", "space", "radius", "shadow", "focus", "interaction", "component")
TOKEN_SKIPPED_GROUPS = ("motion",)


def check_token_groups(tokens):
    if not isinstance(tokens, dict):
        raise GenError("design-tokens.json 的 tokens 不是对象")
    known = set(TOKEN_GENERATED_GROUPS) | set(TOKEN_SKIPPED_GROUPS)
    unknown = [k for k in tokens if k not in known]
    if unknown:
        raise GenError("design-tokens.json 有生成器不认识的顶层分组：%s（已知分组：生成 %s；已知不生成 %s；新分组须先裁定本端处理方式）"
                       % (", ".join(repr(k) for k in unknown), "、".join(TOKEN_GENERATED_GROUPS),
                          "、".join(TOKEN_SKIPPED_GROUPS)))


def gen_tokens():
    data = load("design/design-tokens.json")
    tokens = data["tokens"]
    check_token_groups(tokens)
    colors = []
    colors_dark = []

    def color(path, value):
        # 只认 #RRGGBB 与 CSS 顺序的 #RRGGBBAA（D10-693），原串照抄（大小写、通道顺序都不动；资源的 #AARRGGBB 由 gen_theme 派生）。
        if not isinstance(value, str) or not re.fullmatch(r"#[0-9A-Fa-f]{6}(?:[0-9A-Fa-f]{2})?", value):
            raise GenError("颜色令牌 %s 不是 #RRGGBB / #RRGGBBAA：%r" % (path, value))
        return value

    def walk(node, prefix):
        for key, child in node.items():
            path = key if not prefix else prefix + "." + key
            if isinstance(child, dict) and "value" in child:
                colors.append((path, color(path, child["value"])))
                if "dark" not in child:
                    raise GenError("颜色令牌 %s 缺 dark（不回落浅色）" % path)
                colors_dark.append((path, color(path + ".dark", child["dark"])))
            elif isinstance(child, dict):
                walk(child, path)

    walk(tokens["color"], "")

    def numbers(node, label):
        out = []
        for key, leaf in node.items():
            value = leaf.get("value")
            if not isinstance(value, (int, float)) or isinstance(value, bool):
                raise GenError("%s.%s 不是数字" % (label, key))
            out.append((key, value))
        return out

    def num(v):
        return str(int(v)) if float(v).is_integer() else repr(v)

    lines = [HEADER, "// 设计令牌原始值：design/tokens/design-tokens.json。颜色键为去掉 tokens.color. 的点分路径。\n"
             "// spacing / radius / fontSize 是任务书 §5.6 的约定接口；lineHeight、fontWeight、touchTarget 供 DesignSystem 映射用。\n"]
    lines.append("export class DesignTokens {")
    lines.append("  static readonly version: string = %s;" % ts_str(data["metadata"]["version"]))
    lines.append("  static readonly colors: Map<string, string> = DesignTokens.buildColors();")
    lines.append("  /** color.* 的深色（dark 原串，键与 colors 相同；8 位为 CSS 顺序 #RRGGBBAA）。 */")
    lines.append("  static readonly colorsDark: Map<string, string> = DesignTokens.buildColorsDark();")
    lines.append("  static readonly spacing: Map<string, number> = DesignTokens.buildSpacing();")
    lines.append("  static readonly radius: Map<string, number> = DesignTokens.buildRadius();")
    lines.append("  static readonly fontSize: Map<string, number> = DesignTokens.buildFontSize();")
    lines.append("  static readonly lineHeight: Map<string, number> = DesignTokens.buildLineHeight();")
    lines.append("  static readonly fontWeight: Map<string, number> = DesignTokens.buildFontWeight();")
    lines.append("  static readonly touchTarget: Map<string, number> = DesignTokens.buildTouchTarget();")
    lines.append("  /** component.*（DS-01）：键为去掉 component. 的点分路径，如 'button.min-height'。 */")
    lines.append("  static readonly component: Map<string, number> = DesignTokens.buildComponent();")
    lines.append("  /** focus.*（DS-01）：width、offset。 */")
    lines.append("  static readonly focus: Map<string, number> = DesignTokens.buildFocus();")
    lines.append("  /** shadow.*（DS-01）：每层 x / y / blur / spread / color / opacity；none 为空数组。 */")
    lines.append("  static readonly shadows: Map<string, ShadowLayerToken[]> = DesignTokens.buildShadows();")
    lines.append("  /** shadow.* 的深色（键与 shadows 相同；none 为空数组）。 */")
    lines.append("  static readonly shadowsDark: Map<string, ShadowLayerToken[]> = DesignTokens.buildShadowsDark();")
    for method, rows in (("buildColors", colors), ("buildColorsDark", colors_dark)):
        lines.append("")
        lines.append("  private static %s(): Map<string, string> {" % method)
        lines.append("    const map: Map<string, string> = new Map<string, string>();")
        for k, v in rows:
            lines.append("    map.set(%s, %s);" % (ts_str(k), ts_str(v)))
        lines.append("    return map;")
        lines.append("  }")
    for method, node, label in (("buildSpacing", tokens["space"], "space"), ("buildRadius", tokens["radius"], "radius"),
                                ("buildFontSize", tokens["font"]["size"], "font.size"),
                                ("buildLineHeight", tokens["font"]["line-height"], "font.line-height"),
                                ("buildFontWeight", tokens["font"]["weight"], "font.weight"),
                                ("buildTouchTarget", tokens["interaction"]["target"], "interaction.target")):
        lines.append("")
        lines.append("  private static %s(): Map<string, number> {" % method)
        lines.append("    const map: Map<string, number> = new Map<string, number>();")
        for k, v in numbers(node, label):
            lines.append("    map.set(%s, %s);" % (ts_str(k), num(v)))
        lines.append("    return map;")
        lines.append("  }")
    component = []

    def walk_numbers(node, prefix):
        for key, child in node.items():
            path = key if not prefix else prefix + "." + key
            if isinstance(child, dict) and "value" in child:
                value = child["value"]
                if not isinstance(value, (int, float)) or isinstance(value, bool):
                    raise GenError("component.%s 不是数字" % path)
                component.append((path, value))
            elif isinstance(child, dict):
                walk_numbers(child, path)

    walk_numbers(tokens["component"], "")
    lines.append("")
    lines.append("  private static buildComponent(): Map<string, number> {")
    lines.append("    const map: Map<string, number> = new Map<string, number>();")
    for k, v in component:
        lines.append("    map.set(%s, %s);" % (ts_str(k), num(v)))
    lines.append("    return map;")
    lines.append("  }")
    lines.append("")
    lines.append("  private static buildFocus(): Map<string, number> {")
    lines.append("    const map: Map<string, number> = new Map<string, number>();")
    for k, v in numbers(tokens["focus"], "focus"):
        lines.append("    map.set(%s, %s);" % (ts_str(k), num(v)))
    lines.append("    return map;")
    lines.append("  }")
    for method, dark in (("buildShadows", False), ("buildShadowsDark", True)):
        lines.append("")
        lines.append("  private static %s(): Map<string, ShadowLayerToken[]> {" % method)
        lines.append("    const map: Map<string, ShadowLayerToken[]> = new Map<string, ShadowLayerToken[]>();")
        for name, leaf in tokens["shadow"].items():
            layers = leaf.get("value")
            where = "shadow." + name
            if not isinstance(layers, list):
                raise GenError("%s 不是数组" % where)
            if dark and layers:
                # 有层的阴影必须带 dark（不回落浅色）；none 这类空数组取自己的 value。
                if "dark" not in leaf:
                    raise GenError("%s 缺 dark（不回落浅色）" % where)
                layers, where = leaf["dark"], where + ".dark"
                if not isinstance(layers, list):
                    raise GenError("%s 不是数组" % where)
            parts = []
            for layer in layers:
                for f in ("x", "y", "blur", "spread", "opacity"):
                    if not isinstance(layer.get(f), (int, float)) or isinstance(layer.get(f), bool):
                        raise GenError("%s.%s 不是数字" % (where, f))
                if not re.fullmatch(r"#[0-9A-Fa-f]{6}", str(layer.get("color"))):
                    raise GenError("%s.color 不是 #RRGGBB" % where)
                parts.append("new ShadowLayerToken(%s, %s, %s, %s, %s, %s)" % (
                    num(layer["x"]), num(layer["y"]), num(layer["blur"]), num(layer["spread"]),
                    ts_str(layer["color"]), num(layer["opacity"])))
            lines.append("    map.set(%s, [%s]);" % (ts_str(name), ", ".join(parts)))
        lines.append("    return map;")
        lines.append("  }")
    lines.append("}")
    shadow_class = [
        "",
        "/** 一层阴影令牌（design-tokens.json 的 shadow.* 原值；颜色 #RRGGBB + 不透明度 0–1）。 */",
        "export class ShadowLayerToken {",
        "  readonly x: number;",
        "  readonly y: number;",
        "  readonly blur: number;",
        "  readonly spread: number;",
        "  readonly color: string;",
        "  readonly opacity: number;",
        "",
        "  constructor(x: number, y: number, blur: number, spread: number, color: string, opacity: number) {",
        "    this.x = x;",
        "    this.y = y;",
        "    this.blur = blur;",
        "    this.spread = spread;",
        "    this.color = color;",
        "    this.opacity = opacity;",
        "  }",
        "}",
        "",
    ]
    # 类声明不提升：ShadowLayerToken 必须写在 DesignTokens 前面（DesignTokens 的静态初始化要用它）。
    at = lines.index("export class DesignTokens {")
    return "\n".join(lines[:at] + shadow_class[1:] + lines[at:]) + "\n"


# ---------------------------------------------------------------- 测试数据


FORMAT_VECTORS = os.path.join("specs", "format-vectors.json")
DS_MODULE = os.path.join("common", "designsystem")


def gen_format_vectors_data():
    """specs/format-vectors.json → designsystem 本机单测可 import 的字符串常量（Local Test 读不了文件）。"""
    path = os.path.join(ROOT, FORMAT_VECTORS)
    if not os.path.isfile(path):
        raise GenError("缺 " + FORMAT_VECTORS)
    with open(path, encoding="utf-8") as f:
        text = f.read()
    try:
        json.loads(text)
    except ValueError as e:
        raise GenError("%s 不是合法 JSON：%s" % (FORMAT_VECTORS, e))
    return (HEADER.replace("来源 contract.lock", "来源 specs/format-vectors.json")
            + "// 格式向量（DS-01）：specs/format-vectors.json 全文，供 FormatVector.test.ets 解析。只在 src/test，不进产物。\n\n"
            + "export const FORMAT_VECTORS_JSON: string = " + ts_str(text) + ";\n")


ROUTER_VECTORS = os.path.join("specs", "router-vectors.json")
CORE_MODULE = os.path.join("common", "core")


def gen_vectors_data(rel, const_name, comment):
    """specs/*.json → core 本机单测可 import 的字符串常量（Local Test 读不了文件）。"""
    path = os.path.join(ROOT, rel)
    if not os.path.isfile(path):
        raise GenError("缺 " + rel)
    with open(path, encoding="utf-8") as f:
        text = f.read()
    try:
        json.loads(text)
    except ValueError as e:
        raise GenError("%s 不是合法 JSON：%s" % (rel, e))
    return (HEADER.replace("来源 contract.lock", "来源 " + rel.replace(os.sep, "/"))
            + "// " + comment + "\n\n"
            + "export const " + const_name + ": string = " + ts_str(text) + ";\n")


def gen_router_vectors_data():
    """specs/router-vectors.json（APP-02a）。"""
    return gen_vectors_data(ROUTER_VECTORS, "ROUTER_VECTORS_JSON",
                            "Router 判定向量（APP-02a）：specs/router-vectors.json 全文，供 RouterVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


PRIVACY_GATE_VECTORS = os.path.join("specs", "privacy-gate-vectors.json")


def gen_privacy_gate_vectors_data():
    """specs/privacy-gate-vectors.json（APP-02b）。"""
    return gen_vectors_data(PRIVACY_GATE_VECTORS, "PRIVACY_GATE_VECTORS_JSON",
                            "隐私闸门向量（APP-02b）：specs/privacy-gate-vectors.json 全文，供 PrivacyGateVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


def gen_snapshot_data():
    rels = []
    for dirpath, _, names in os.walk(SNAPSHOT):
        for name in names:
            rel = os.path.relpath(os.path.join(dirpath, name), SNAPSHOT).replace(os.sep, "/")
            rels.append(rel)
    rels.sort()
    lines = [HEADER, "// 一致性测试数据：contracts/snapshot/ 下每个文件的全文（键为快照内相对路径）。只在 src/test，不进产物。\n"]
    lines.append("export const SNAPSHOT_JSON: Map<string, string> = buildSnapshotJson();")
    lines.append("")
    lines.append("function buildSnapshotJson(): Map<string, string> {")
    lines.append("  const map: Map<string, string> = new Map<string, string>();")
    for rel in rels:
        lines.append("  map.set(%s, %s);" % (ts_str(rel), ts_str(read_text(rel))))
    lines.append("  return map;")
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- 商店对照表与版本检查示例（APP-02c）

# 版本检查假数据的唯一标记（三端同一串；release-scan.sh 查 Release 产物里不得出现它）。
UPDATE_EXAMPLE_MARKER = "COULI_UPDATE_CHECK_EXAMPLE_MARKER_5b7e3d91c2a4"
APP_VERSION_CHECK_PATH = "/v1/app-versions/check"


def gen_app_stores():
    """specs/app-stores.yaml → AppStores（规划/03 §4.1：商店对照表由契约生成，代码里不写死商店键与打开方式）。"""
    data = load("specs/app-stores.json")
    version = data.get("version")
    stores = data.get("stores")
    if not isinstance(version, str) or not isinstance(stores, list):
        raise GenError("app-stores.json 缺 version 或 stores")
    lines = [HEADER, "// 商店对照表：specs/app-stores.yaml（APP-02c；规划/03 §4.1、BR-ID-01）。\n"
             "// 值为 null 的商店一律视为「本机打不开」（needs N-17：商店键与打开方式待接入时按官方文档填）。\n"]
    lines.append("""export class AppStoreSpec {
  /** 商店键（与 GET /v1/app-versions/check 的 default_store、stores[].store 同一套）；未定时为 null。 */
  readonly key: string | null;
  readonly name: string;
  /** client_platform：ios / android / harmony。 */
  readonly platform: string;
  /** X-Channel 取值（鸿蒙为 agc）。 */
  readonly channels: string[];
  /** Android 安装来源包名。 */
  readonly installSourcePackages: string[];
  /** 详情页的打开方式；null = 本机打不开。 */
  readonly openMethod: string | null;
  /** 详情页的目标；null = 本机打不开。 */
  readonly target: string | null;

  constructor(key: string | null, name: string, platform: string, channels: string[], installSourcePackages: string[],
    openMethod: string | null, target: string | null) {
    this.key = key;
    this.name = name;
    this.platform = platform;
    this.channels = channels;
    this.installSourcePackages = installSourcePackages;
    this.openMethod = openMethod;
    this.target = target;
  }
}
""")
    lines.append("export class AppStores {")
    lines.append("  static readonly version: string = %s;" % ts_str(version))
    lines.append("  static readonly all: AppStoreSpec[] = [")
    for index, item in enumerate(stores):
        where = "app-stores.json stores[%d]" % index
        if not isinstance(item, dict):
            raise GenError(where + " 不是对象")
        name, platform = item.get("name"), item.get("platform")
        if not isinstance(name, str) or not isinstance(platform, str):
            raise GenError(where + " 缺 name 或 platform")
        key = item.get("key")
        if key is not None and (not isinstance(key, str) or not re.fullmatch(r"[a-z0-9_]+", key)):
            raise GenError("%s 的 key 不是小写字母、数字、下划线：%r" % (where, key))
        channels = item.get("channels") or []
        packages = item.get("install_source_packages") or []
        if not all(isinstance(v, str) for v in channels) or not all(isinstance(v, str) for v in packages):
            raise GenError(where + " 的 channels / install_source_packages 不是字符串列表")
        detail = item.get("detail_page") or {}
        open_method, target = detail.get("open_method"), detail.get("target")
        for label, value in (("open_method", open_method), ("target", target)):
            if value is not None and not isinstance(value, str):
                raise GenError("%s 的 detail_page.%s 不是字符串或 null" % (where, label))
        lines.append("    new AppStoreSpec(%s, %s, %s, [%s], [%s], %s, %s)%s" % (
            ts_nullable_str(key), ts_str(name), ts_str(platform), ", ".join(ts_str(v) for v in channels),
            ", ".join(ts_str(v) for v in packages), ts_nullable_str(open_method), ts_nullable_str(target),
            "," if index < len(stores) - 1 else ""))
    lines.append("  ];")
    lines.append("")
    lines.append("  /** 某一端（ios / android / harmony）的商店。 */")
    lines.append("  static forPlatform(platform: string): AppStoreSpec[] {")
    lines.append("    return AppStores.all.filter((s: AppStoreSpec) => s.platform === platform);")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


def gen_app_version_check_example():
    """openapi GET /v1/app-versions/check 的 200 响应示例 data → 调试假数据（只进 Debug / Staging）。"""
    data = load("contracts/openapi.json")
    try:
        example = data["paths"][APP_VERSION_CHECK_PATH]["get"]["responses"]["200"]["content"]["application/json"]["example"]
    except (KeyError, TypeError) as e:
        raise GenError("openapi.json 里没有 GET %s 的 200 响应示例（%r）" % (APP_VERSION_CHECK_PATH, e))
    body = example.get("data") if isinstance(example, dict) else None
    if not isinstance(body, dict):
        raise GenError("GET %s 的响应示例没有 data 对象" % APP_VERSION_CHECK_PATH)
    text = json.dumps(body, ensure_ascii=False, separators=(",", ":"))
    lines = [HEADER, "// openapi GET %s 的 200 响应示例里的 data（AppVersionCheck），原样转写（APP-02c）。\n"
             "// 只在 generated 模块的 staging target（Debug / Staging）编译：调试面板的版本检查假数据；Release 里没有，\n"
             "// release-scan 查 MARKER。\n" % APP_VERSION_CHECK_PATH]
    lines.append("export class AppVersionCheckExample {")
    lines.append("  static readonly MARKER: string = %s;" % ts_str(UPDATE_EXAMPLE_MARKER))
    lines.append("  static readonly DATA_JSON: string = %s;" % ts_str(text))
    lines.append("}")
    return "\n".join(lines) + "\n"


UPDATE_GATE_VECTORS = os.path.join("specs", "update-vectors.json")


def gen_update_gate_vectors_data():
    """specs/update-vectors.json（APP-02c）。"""
    return gen_vectors_data(UPDATE_GATE_VECTORS, "UPDATE_GATE_VECTORS_JSON",
                            "UpdateGate 向量（APP-02c）：specs/update-vectors.json 全文，供 UpdateGateVector.test.ets 解析。"
                            "只在 src/test，不进产物。")



# ---------------------------------------------------------------- 操作登记表（APP-03a）

HTTP_METHODS = ("get", "post", "put", "patch", "delete")
# CT-LOCK-01：后台接口（/admin/v1/*，x-auth admin / super）不给 App 生成，登记表只收客户端路径。
EXCLUDED_PATH_PREFIXES = ("/admin/",)
X_AUTH_VALUES = ("none", "optional", "login", "phone", "realname")
SESSION_SCOPES = ("full", "deletion_only")


# 按已审定的敏感操作校对契约。第二项是二次验证动作，不能由作废动作反推。
SENSITIVE_ACTIONS = {
    "createWithdrawal": ("withdraw", None),
    "savePayoutAccount": ("payout_account_change", "payout_account_change"),
    "bindPhone": ("phone_change", "phone_change"),
    "requestDeletion": ("account_deletion", "account_deletion"),
}


def gen_api_operations():
    """openapi 的每个 operation → ApiOperation（网络层按它决定公共头、签名、幂等键、受限会话放行与恢复规则）。
    不生成请求 / 响应模型（另立任务）。缺省：x-signed / x-idempotent 缺省 false；x-step-up 缺省 null；
    x-session-scopes 缺省 [full]（04 §5 受限会话）；x-min-version-gate 缺省 'not_marked'（GET 不标）。"""
    data = load("contracts/openapi.json")
    paths = data.get("paths")
    if not isinstance(paths, dict):
        raise GenError("openapi.json 没有 paths")
    rows = []
    seen = set()
    for path, item in paths.items():
        if not isinstance(item, dict):
            raise GenError("openapi.json paths[%s] 不是对象" % path)
        if path.startswith(EXCLUDED_PATH_PREFIXES):
            continue
        for method in HTTP_METHODS:
            op = item.get(method)
            if op is None:
                continue
            op_id = op.get("operationId")
            where = "%s %s" % (method.upper(), path)
            if not isinstance(op_id, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", op_id):
                raise GenError("%s 的 operationId 非法：%r" % (where, op_id))
            if op_id in seen:
                raise GenError("operationId 重复：%s" % op_id)
            seen.add(op_id)
            auth = op.get("x-auth")
            if auth not in X_AUTH_VALUES:
                raise GenError("%s 的 x-auth 未知：%r" % (where, auth))
            flags = {}
            for key in ("x-signed", "x-idempotent", "x-sensitive-operation"):
                value = op.get(key, False)
                if not isinstance(value, bool):
                    raise GenError("%s 的 %s 不是布尔" % (where, key))
                flags[key] = value
            step_up = op.get("x-step-up")
            if step_up is not None and (not isinstance(step_up, str) or not re.fullmatch(r"[a-z_]+", step_up)):
                raise GenError("%s 的 x-step-up 非法：%r" % (where, step_up))
            # BR-ID-10：敏感操作按 x-sensitive-operation 落未决记录。提现保留 withdraw 作废动作，
            # 但从 2026-11-14 起不申请、不发送二次验证令牌。新增动作未映射时禁止静默丢掉幂等保护。
            sensitive = flags["x-sensitive-operation"]
            action, expected_step = SENSITIVE_ACTIONS.get(op_id, (None, None))
            abandon_actions = (data.get("components", {}).get("schemas", {})
                               .get("IdempotencyAbandonAction", {}).get("enum", []))
            if sensitive != (action is not None) or step_up != expected_step or (sensitive and (
                    not flags["x-idempotent"] or not flags["x-signed"] or
                    not isinstance(abandon_actions, list) or action not in abandon_actions)):
                raise GenError("%s 的敏感操作标记、签名、幂等、二次验证或作废动作有误" % where)
            codes = op.get("x-error-codes", [])
            if not isinstance(codes, list) or not all(isinstance(c, int) and not isinstance(c, bool) for c in codes):
                raise GenError("%s 的 x-error-codes 不是整数列表" % where)
            scopes = op.get("x-session-scopes", ["full"])
            if not isinstance(scopes, list) or not scopes or not all(s in SESSION_SCOPES for s in scopes):
                raise GenError("%s 的 x-session-scopes 非法：%r" % (where, scopes))
            gate = op.get("x-min-version-gate", None)
            if gate is None:
                gate_raw = "not_marked"
            elif gate is True:
                gate_raw = "true"
            elif gate is False:
                gate_raw = "false"
            elif gate == "conditional":
                gate_raw = "conditional"
            else:
                raise GenError("%s 的 x-min-version-gate 非法：%r" % (where, gate))
            impl = op.get("x-implementation")
            if impl not in (None, "planned"):
                raise GenError("%s 的 x-implementation 未知：%r" % (where, impl))
            rows.append("    ApiOperations.put(all, new ApiOperation(%s, %s, %s, %s, %s, %s, %s, [%s], [%s], %s, %s, %s));" % (
                ts_str(op_id), ts_str(method.upper()), ts_str(path), ts_str(auth),
                "true" if flags["x-signed"] else "false", "true" if flags["x-idempotent"] else "false",
                ts_nullable_str(step_up), ", ".join(str(c) for c in codes), ", ".join(ts_str(s) for s in scopes),
                ts_str(gate_raw), "true" if impl == "planned" else "false", ts_nullable_str(action)))
    if not rows:
        raise GenError("openapi.json 没有任何 operation")
    lines = [HEADER, "// 操作登记表（APP-03a）：contracts/openapi.yaml 的每个 operation 与扩展字段。不含请求 / 响应模型。\n"]
    lines.append("""/** 一个 openapi operation（03 §4.2：签名只看 signed，受限会话只看 sessionScopes，未决键只看 sensitiveAction）。 */
export class ApiOperation {
  readonly operationId: string;
  /** 大写 HTTP 方法。 */
  readonly method: string;
  /** openapi 路径模板，如 /v1/links/{link_id}/open。 */
  readonly pathTemplate: string;
  /** x-auth：none | optional | login | phone | realname。 */
  readonly auth: string;
  /** x-signed（缺省 false）。 */
  readonly signed: boolean;
  /** x-idempotent（缺省 false）。 */
  readonly idempotent: boolean;
  /** x-step-up 的 step_up_action（只有确需二次验证的操作）；其余为 null。 */
  readonly stepUp: string | null;
  /** x-sensitive-operation 为 true 时的作废动作，对应 IdempotencyAbandonAction。 */
  readonly sensitiveAction: string | null;
  /** x-error-codes（公共码之外可能返回的业务码）。 */
  readonly errorCodes: number[];
  /** x-session-scopes（缺省 [full]）。 */
  readonly sessionScopes: string[];
  /** x-min-version-gate：'true' | 'false' | 'conditional'；没有标注（GET 等）为 'not_marked'。 */
  readonly minVersionGate: string;
  /** x-implementation: planned（服务端尚未上线）。 */
  readonly planned: boolean;

  constructor(operationId: string, method: string, pathTemplate: string, auth: string, signed: boolean,
    idempotent: boolean, stepUp: string | null, errorCodes: number[], sessionScopes: string[], minVersionGate: string,
    planned: boolean, sensitiveAction: string | null = null) {
    this.sensitiveAction = sensitiveAction;
    this.operationId = operationId;
    this.method = method;
    this.pathTemplate = pathTemplate;
    this.auth = auth;
    this.signed = signed;
    this.idempotent = idempotent;
    this.stepUp = stepUp;
    this.errorCodes = errorCodes;
    this.sessionScopes = sessionScopes;
    this.minVersionGate = minVersionGate;
    this.planned = planned;
  }

  /** GET 以外都是写操作（03 §4.2「Idempotency-Key（写操作）」「写接口不自动重试」）。 */
  get isWrite(): boolean {
    return this.method !== 'GET';
  }

  acceptsScope(scope: string): boolean {
    return this.sessionScopes.indexOf(scope) >= 0;
  }
}

export class ApiOperations {
  static readonly all: Map<string, ApiOperation> = ApiOperations.build();

  /** 按 operationId 取；没有返回 undefined。 */
  static byId(operationId: string): ApiOperation | undefined {
    return ApiOperations.all.get(operationId);
  }

  private static put(all: Map<string, ApiOperation>, op: ApiOperation): void {
    all.set(op.operationId, op);
  }

  private static build(): Map<string, ApiOperation> {
    const all: Map<string, ApiOperation> = new Map<string, ApiOperation>();""")
    lines.extend(rows)
    lines.append("    return all;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


NETWORK_VECTORS = os.path.join("specs", "network-vectors.json")


def gen_network_vectors_data():
    """specs/network-vectors.json（APP-03a，Codex 先写的三端共用向量）。"""
    return gen_vectors_data(NETWORK_VECTORS, "NETWORK_VECTORS_JSON",
                            "网络向量（APP-03a）：specs/network-vectors.json 全文，供 NetworkVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


REQUEST_SIGN_VECTORS = os.path.join("contracts", "snapshot", "specs", "request-sign.vectors.json")


def gen_request_sign_vectors_data():
    """契约快照 specs/request-sign.vectors.json（BR-ID-09 三端与服务端共用的签名向量，APP-03a）。"""
    return gen_vectors_data(REQUEST_SIGN_VECTORS, "REQUEST_SIGN_VECTORS_JSON",
                            "签名向量（APP-03a，BR-ID-09）：契约快照 specs/request-sign.vectors.json 全文，"
                            "供 RequestSignVector.test.ets 解析。只在 src/test，不进产物。")


CLIENT_CORE_VECTORS = os.path.join("specs", "client-core-vectors.json")


def gen_client_core_vectors_data():
    """specs/client-core-vectors.json（APP-03b，Codex 先写的三端共用向量）。"""
    return gen_vectors_data(CLIENT_CORE_VECTORS, "CLIENT_CORE_VECTORS_JSON",
                            "客户端核心向量（APP-03b）：specs/client-core-vectors.json 全文，供 ClientCoreVector.test.ets 解析。"
                            "只在 src/test，不进产物。")


DEVICE_HASH_VECTORS = os.path.join("contracts", "snapshot", "specs", "device-hash.vectors.json")


def gen_device_hash_vectors_data():
    """契约快照 specs/device-hash.vectors.json（BR-ID-09 设备哈希向量，APP-03b）。"""
    return gen_vectors_data(DEVICE_HASH_VECTORS, "DEVICE_HASH_VECTORS_JSON",
                            "设备哈希向量（APP-03b，BR-ID-09）：契约快照 specs/device-hash.vectors.json 全文，"
                            "供 DeviceHashVector.test.ets 解析。只在 src/test，不进产物。")


# ---------------------------------------------------------------- Tracker 事件（APP-03b）

# 03 §4.7、02 §12.6：事件字段不带完整推广 URL、口令、推广位或 relation_id 等渠道标识，也不带令牌、密钥与设备原始标识
# （三端同一份规则，与 Android 生成器一致）。字段名按 _ 分段，任一段命中即失败。
FORBIDDEN_EVENT_FIELD = re.compile(
    r"(^|_)(url|uri|href|tpwd|kouling|password|passwd|pwd|pid|adzone|adzone_id|position_id|relation_id|special_id|"
    r"token|access_token|refresh_token|h5_token|secret|install_secret|sign|phone|mobile|id_card|idfa|idfv|oaid|odid|"
    r"android_id|imei)($|_)")
# 规则自检：这些字段名必须被拦下，这些必须放行（生成器每次运行都先核对，规则失效即失败）。
FORBIDDEN_EVENT_FIELD_SAMPLES = ["promo_url", "tpwd", "pid", "relation_id", "access_token", "install_secret", "odid",
                                 "phone", "share_url_text"]
ALLOWED_EVENT_FIELD_SAMPLES = ["phase", "union_platform", "registered_domain", "duration_ms", "page_version", "reason"]
# events.yaml 的字段类型 → ArkTS 类型。
EVENT_FIELD_TYPES = {"string": "string", "integer": "number", "boolean": "boolean"}
# 公共字段里由业务传入的部分（生成函数的参数）；其余由 TrackerQueue 补齐。
EVENT_CALLER_COMMON = ["page", "spm", "trace_id"]
# 生成函数参数名（避开 ArkTS 关键字；事件字段与它们同名时报错）。
EVENT_RESERVED_PARAMS = {"page", "spm", "traceId", "fields"}


def check_event_field_name(name, where):
    if not isinstance(name, str) or not re.fullmatch(r"[a-z][a-z0-9_]*", name):
        raise GenError("%s 字段名不是小写蛇形：%r" % (where, name))
    if FORBIDDEN_EVENT_FIELD.search(name):
        raise GenError("%s 字段名 %r 命中禁用规则（03 §4.7：不为推广 URL、口令、推广位、relation_id、令牌、密钥、"
                       "设备原始标识设字段）" % (where, name))


def self_check_forbidden_rule():
    for sample in FORBIDDEN_EVENT_FIELD_SAMPLES:
        if not FORBIDDEN_EVENT_FIELD.search(sample):
            raise GenError("事件字段禁用规则自检失败：%r 应被拦下" % sample)
    for sample in ALLOWED_EVENT_FIELD_SAMPLES:
        if FORBIDDEN_EVENT_FIELD.search(sample):
            raise GenError("事件字段禁用规则自检失败：%r 不应被拦下" % sample)


def lower_camel(snake):
    name = upper_camel(snake)
    return name[:1].lower() + name[1:]


def gen_client_events(enum_type_names):
    """specs/events.yaml → ClientEvents（每个事件一个静态构造函数）与枚举字段类型。"""
    self_check_forbidden_rule()
    data = load("specs/events.json")
    common = data.get("common_fields")
    events = data.get("events")
    if not isinstance(common, dict) or not isinstance(events, dict) or not events:
        raise GenError("events.json 缺 common_fields 或 events")
    for name in common:
        check_event_field_name(name, "events.json common_fields")
    for name in EVENT_CALLER_COMMON:
        if name not in common:
            raise GenError("events.json common_fields 缺 %s" % name)
    taken = set(enum_type_names) | RESERVED_TYPE_NAMES
    enum_blocks = []
    functions = []
    names = []
    for event, spec in events.items():
        where = "events.json events.%s" % event
        if not isinstance(event, str) or not re.fullmatch(r"[a-z][a-z0-9_]*", event):
            raise GenError("%s 事件名不是小写蛇形" % where)
        if not isinstance(spec, dict) or not isinstance(spec.get("fields"), dict):
            raise GenError("%s 缺 fields" % where)
        names.append(event)
        required, optional, checks, puts = [], [], [], []
        params_seen = set()
        for field, fspec in spec["fields"].items():
            fwhere = "%s.fields.%s" % (where, field)
            check_event_field_name(field, fwhere)
            if field in common:
                raise GenError("%s 与公共字段同名" % fwhere)
            if not isinstance(fspec, dict):
                raise GenError("%s 不是对象" % fwhere)
            param = lower_camel(field)
            if param in EVENT_RESERVED_PARAMS or param in params_seen:
                raise GenError("%s 的参数名 %s 与其他参数冲突" % (fwhere, param))
            params_seen.add(param)
            ftype = fspec.get("type")
            if ftype == "enum":
                values = fspec.get("values")
                if not isinstance(values, list) or not values or not all(isinstance(v, str) for v in values):
                    raise GenError("%s 的 values 不是非空字符串列表" % fwhere)
                type_name = "Event" + upper_camel(event) + upper_camel(field)
                if type_name in taken:
                    raise GenError("%s 的类型名 %s 与其他类型名冲突" % (fwhere, type_name))
                taken.add(type_name)
                members, used = [], set()
                for value in values:
                    member = upper_snake(value)
                    if member in used:
                        raise GenError("%s 的取值 %r 转成成员名后重复" % (fwhere, value))
                    used.add(member)
                    members.append("  %s = %s" % (member, ts_str(value)))
                note = fspec.get("note", "")
                enum_blocks.append("/** events.yaml %s.%s%s */\nexport enum %s {\n%s\n}" % (
                    event, field, "：" + comment_text(note) if note else "", type_name, ",\n".join(members)))
                ts_type = type_name
            elif ftype in EVENT_FIELD_TYPES:
                ts_type = EVENT_FIELD_TYPES[ftype]
            else:
                raise GenError("%s 的 type 不认识：%r" % (fwhere, ftype))
            is_required = fspec.get("required") is True
            required_when = fspec.get("required_when")
            if required_when is not None:
                if is_required or not isinstance(required_when, dict) or len(required_when) != 1:
                    raise GenError("%s 的 required_when 只能是单个条件" % fwhere)
                (cond_field, cond_value), = required_when.items()
                cond = spec["fields"].get(cond_field)
                if not isinstance(cond, dict) or cond.get("type") != "enum" or cond.get("required") is not True:
                    raise GenError("%s 的 required_when 只能引用必填的枚举字段" % fwhere)
                if cond_value not in cond.get("values", []):
                    raise GenError("%s 的 required_when 取值 %r 不在 %s 的取值里" % (fwhere, cond_value, cond_field))
                cond_type = "Event" + upper_camel(event) + upper_camel(cond_field)
                checks.append("    if (%s === %s.%s && %s === null) {\n"
                              "      throw new Error(%s);\n"
                              "    }" % (lower_camel(cond_field), cond_type, upper_snake(cond_value), param,
                                        ts_str("%s.%s 在 %s=%s 时必填" % (event, field, cond_field, cond_value))))
            if ftype == "integer":
                checks.append("    if (%s !== null && !Number.isInteger(%s)) {\n"
                              "      throw new Error(%s);\n"
                              "    }" % (param, param, ts_str("%s.%s 必须是整数" % (event, field))))
            if is_required:
                required.append("%s: %s" % (param, ts_type))
                puts.append("    fields.set(%s, %s);" % (ts_str(field), param))
            else:
                optional.append("%s: %s | null = null" % (param, ts_type))
                puts.append("    if (%s !== null) {\n      fields.set(%s, %s);\n    }" % (param, ts_str(field), param))
        params = ["page: string"] + required + optional + ["spm: string | null = null", "traceId: string | null = null"]
        description = comment_text(spec.get("description", ""))
        source = comment_text(spec.get("source", ""))
        doc = "%s%s" % (event, "：" + description if description else "")
        if source:
            doc += "（" + source + "）"
        body = ["  /** %s */" % doc,
                "  static %s(%s): ClientEvent {" % (lower_camel(event), ", ".join(params))]
        body.extend(checks)
        body.append("    const fields: Map<string, ClientEventValue> = new Map<string, ClientEventValue>();")
        body.extend(puts)
        body.append("    return new ClientEvent(EVENT_KEY, %s, page, spm, traceId, fields);" % ts_str(event))
        body.append("  }")
        functions.append("\n".join(body))
    lines = [HEADER, "// 埋点事件（APP-03b）：specs/events.yaml（version %s）的事件构造函数与枚举字段类型。03 §4.7、拍板第二批 TECH-21：\n"
                     "// 业务代码只能调用 ClientEvents 的生成函数；事件族（families）随各自任务补。字段名禁用规则见 gen.py FORBIDDEN_EVENT_FIELD。\n"
             % comment_text(str(data.get("version")))]
    lines.append("""/** 事件字段的取值类型（events.yaml 的 string / integer / boolean / enum）。 */
export type ClientEventValue = string | number | boolean;

/** 构造凭据：不导出，模块外造不出 ClientEvent（只能经 ClientEvents 的生成函数）。 */
class ClientEventKey {
  readonly generated: boolean = true;
}

const EVENT_KEY: ClientEventKey = new ClientEventKey();

/**
 * 一个待采集的事件：事件名、业务传入的公共字段（page、spm、trace_id）与事件字段（契约顺序）。
 * 其余公共字段（event_id、client_at、session_id、device_id、user_id、platform、app_version、channel）由 TrackerQueue 补齐。
 */
export class ClientEvent {
  readonly name: string;
  readonly page: string;
  readonly spm: string | null;
  readonly traceId: string | null;
  readonly fields: Map<string, ClientEventValue>;

  constructor(key: ClientEventKey, name: string, page: string, spm: string | null, traceId: string | null,
    fields: Map<string, ClientEventValue>) {
    if (key !== EVENT_KEY) {
      throw new Error('ClientEvent 只能由 ClientEvents 的生成函数构造');
    }
    this.name = name;
    this.page = page;
    this.spm = spm;
    this.traceId = traceId;
    this.fields = fields;
  }
}
""")
    lines.append("\n\n".join(enum_blocks))
    lines.append("")
    lines.append("/** specs/events.yaml 的事件构造函数（静态方法名为事件名的小驼峰）。 */")
    lines.append("export class ClientEvents {")
    lines.append("  /** 全部事件名（契约顺序）。 */")
    lines.append("  static readonly names: string[] = [%s];" % ", ".join(ts_str(n) for n in names))
    lines.append("")
    lines.append("\n\n".join(functions))
    lines.append("}")
    return "\n".join(lines) + "\n"


def comment_text(text):
    """放进 /** */ 注释的单行文本（去掉换行与注释结束符）。"""
    return re.sub(r"\s+", " ", str(text)).replace("*/", "* /").strip()


# ---------------------------------------------------------------- 设备哈希种子（APP-03b）


def gen_device_hash_seeds():
    data = load("specs/device-hash.vectors.json")
    seeds = data.get("invalid_hash_seeds")
    if not isinstance(seeds, list) or not seeds:
        raise GenError("device-hash.vectors.json 缺 invalid_hash_seeds")
    hashes = []
    for index, item in enumerate(seeds):
        value = item.get("device_hash") if isinstance(item, dict) else None
        if not isinstance(value, str) or not re.fullmatch(r"[0-9a-f]{64}", value):
            raise GenError("device-hash.vectors.json invalid_hash_seeds[%d] 的 device_hash 不是 64 位小写十六进制" % index)
        hashes.append(value)
    lines = [HEADER, "// 无效设备哈希清单的种子（APP-03b）：契约快照 specs/device-hash.vectors.json 的 invalid_hash_seeds\n"
                     "// （BR-ID-09 细则「设备标识的无效值」，即配置 device.invalid_hashes 的初始值）。客户端在上报前排除命中的值。\n"]
    lines.append("export class DeviceHashSeeds {")
    lines.append("  static readonly INVALID_HASHES: string[] = [")
    lines.append(",\n".join("    " + ts_str(h) for h in hashes))
    lines.append("  ];")
    lines.append("")
    lines.append("  static has(deviceHash: string): boolean {")
    lines.append("    return DeviceHashSeeds.INVALID_HASHES.indexOf(deviceHash) >= 0;")
    lines.append("  }")
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- 包内默认配置（APP-03b）

CONFIG_PATH = "/v1/config"
# 示例里的地址类字段（示例域名不是生产地址，不进包）。
# CT-LOCK-01：platform_icons（CT-17f，替换图地址与摘要）同样不进包——包内默认配置没有替换图，客户端显示包内平台标识；
# 下发接入归 F-X-05。
BUNDLED_CONFIG_DROPPED_KEYS = ["h5_base_url", "share_domains", "kf", "external_hosts", "platform_icons"]
NON_PROD_ADDRESS = re.compile(r"(?i)https?://|\.test\b|\.invalid\b|\.example\b|\.local\b|example\.(com|net|org)\b")


def string_leaves(node, path="$"):
    if isinstance(node, dict):
        for key, value in node.items():
            for item in string_leaves(value, "%s.%s" % (path, key)):
                yield item
    elif isinstance(node, list):
        for index, value in enumerate(node):
            for item in string_leaves(value, "%s[%d]" % (path, index)):
                yield item
    elif isinstance(node, str):
        yield path, node


def bundled_config_text():
    """openapi GET /v1/config 的 200 响应示例 data → 包内默认配置（03 §4.3）。
    去掉示例里的地址类字段；link_patterns 只留版本、规则为空（示例规则里的主机是示例域名）；剩下的字符串里不得有非生产地址。
    TODO(N-21)：发布构建改为按生产配置当时的值生成（features.search_status、link_patterns 等，03 §4.3）。"""
    data = load("contracts/openapi.json")
    try:
        example = data["paths"][CONFIG_PATH]["get"]["responses"]["200"]["content"]["application/json"]["example"]
    except (KeyError, TypeError) as e:
        raise GenError("openapi.json 里没有 GET %s 的 200 响应示例（%r）" % (CONFIG_PATH, e))
    body = example.get("data") if isinstance(example, dict) else None
    if not isinstance(body, dict):
        raise GenError("GET %s 的响应示例没有 data 对象" % CONFIG_PATH)
    config = dict((k, v) for k, v in body.items() if k not in BUNDLED_CONFIG_DROPPED_KEYS)
    patterns = config.get("link_patterns")
    if not isinstance(patterns, dict) or not isinstance(patterns.get("version"), str):
        raise GenError("GET %s 的响应示例缺 link_patterns.version" % CONFIG_PATH)
    config["link_patterns"] = {"version": patterns["version"], "rules": []}
    for path, text in string_leaves(config):
        if NON_PROD_ADDRESS.search(text):
            raise GenError("包内默认配置 %s 含非生产地址：%r" % (path, text))
    return json.dumps(config, ensure_ascii=False, indent=2) + "\n"


def gen_bundled_config(text):
    lines = [HEADER, "// 包内默认配置（APP-03b；03 §4.3）：与 resources/rawfile/default_config.json 同一份文本（gen.py 同时产出，\n"
                     "// --check 保证一致）。没有当前配置与 LKG 时 ConfigStore 用它；单测不需要 Context 读 rawfile。\n"
                     "// 来源：openapi GET /v1/config 的 200 响应示例 data，去掉地址类字段，link_patterns 只留版本、规则为空。\n"
                     "// TODO(N-21)：发布构建改为按生产配置当时的值生成（features.search_status、link_patterns 等），不用契约示例。\n"]
    lines.append("export class BundledConfig {")
    lines.append("  /** /v1/config 的 data 对象（JSON 文本）。 */")
    lines.append("  static readonly DATA_JSON: string = %s;" % ts_str(text))
    lines.append("}")
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- apps.json → 鸿蒙安装检测（FU-HM-PDD-INSTALLED）

# apps.json 的 status 取值：只有 verified 的目标进生成物；candidate 的值（未核实）不声明、不检测，安装状态一律 unknown（G05）。
# 出现这两个以外的取值即失败，免得契约换了词以后静默全部当未核实。
APPS_STATUS_VERIFIED = "verified"
APPS_STATUS_KNOWN = ("candidate", APPS_STATUS_VERIFIED)
# dev-reference/harmony/app-launch.md：querySchemes 仅 entry 模块可配；API 20 及以前最多 50 项（最低兼容 20，按 50），每项 ≤ 128 字节。
QUERY_SCHEMES_MAX = 50
QUERY_SCHEME_MAX_BYTES = 128
ENTRY_MODULE_JSON5 = os.path.join("entry", "src", "main", "module.json5")


def harmony_query_schemes():
    """apps.json → [(平台键, [scheme…])]，只收 status 为 verified、鸿蒙 query_schemes 非空的目标（按 apps.json 顺序）。"""
    apps = load("contracts/apps.json").get("apps")
    if not isinstance(apps, dict):
        raise GenError("apps.json 缺 apps")
    result = []
    for key, app in apps.items():
        where = "apps.json apps.%s" % key
        if not isinstance(app, dict):
            raise GenError(where + " 不是对象")
        status = app.get("status")
        if status not in APPS_STATUS_KNOWN:
            raise GenError("%s 的 status 不是 %s 之一：%r" % (where, " / ".join(APPS_STATUS_KNOWN), status))
        schemes = (app.get("harmony") or {}).get("query_schemes")
        if not isinstance(schemes, list) or not all(isinstance(s, str) for s in schemes):
            raise GenError(where + " 的 harmony.query_schemes 不是字符串列表")
        for s in schemes:
            if not re.fullmatch(r"[A-Za-z][A-Za-z0-9+.\-]*", s) or len(s.encode("utf-8")) > QUERY_SCHEME_MAX_BYTES:
                raise GenError("%s 的 harmony.query_schemes 项不是合法 scheme（不含 ://，≤ %d 字节）：%r"
                               % (where, QUERY_SCHEME_MAX_BYTES, s))
        if status == APPS_STATUS_VERIFIED and schemes:
            result.append((key, list(dict.fromkeys(schemes))))
    return result


def module_query_schemes(entries):
    """module.json5 的 querySchemes：各目标 scheme 去重后的并集（保持顺序），API 20 上限 50 项。"""
    merged = list(dict.fromkeys(s for _, schemes in entries for s in schemes))
    if len(merged) > QUERY_SCHEMES_MAX:
        raise GenError("鸿蒙 querySchemes 共 %d 项，超过 API 20 上限 %d" % (len(merged), QUERY_SCHEMES_MAX))
    return merged


def gen_app_queries(entries):
    lines = [HEADER, "// apps.json → 鸿蒙安装检测的查询项（FU-HM-PDD-INSTALLED；03 §4.5、BR-ATTR-27 ①）。\n"
             "// 只收 status 为 verified 且鸿蒙 query_schemes 非空的目标；candidate 的值不进来（未核实的 scheme 不声明、不检测，\n"
             "// 安装状态一律 unknown，G05）。同一份清单由 gen.py 写进 entry/src/main/module.json5 的 querySchemes（canOpenLink 前提）。\n"]
    lines.append("export class AppQueries {")
    lines.append("  /** 鸿蒙：平台键 → 用于 bundleManager.canOpenLink 的 scheme（不含 ://）。没有的平台 = 无查询项。 */")
    if entries:
        lines.append("  static readonly HARMONY_SCHEMES: Record<string, string[]> = {")
        for index, (key, schemes) in enumerate(entries):
            lines.append("    %s: [%s]%s" % (ts_str(key), ", ".join(ts_str(s) for s in schemes),
                                            "," if index < len(entries) - 1 else ""))
        lines.append("  };")
    else:
        lines.append("  static readonly HARMONY_SCHEMES: Record<string, string[]> = {};")
    lines.append("}")
    return "\n".join(lines) + "\n"


def patch_module_query_schemes(schemes):
    """entry/src/main/module.json5 的 module.querySchemes 由本生成器拥有：清单为空时不出现该键，非空时紧跟 installationFree 一行。
    其余内容原样保留（文件本身不是整份生成物）。"""
    path = os.path.join(ROOT, ENTRY_MODULE_JSON5)
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    text = re.sub(r'\n[ \t]*"querySchemes"[ \t]*:[ \t]*\[[^\]]*\][ \t]*,?[ \t]*(?=\n)', "", text)
    if not schemes:
        return text
    anchor = re.search(r'\n([ \t]*)"installationFree"[ \t]*:[^\n]*,[ \t]*(?=\n)', text)
    if anchor is None:
        raise GenError(ENTRY_MODULE_JSON5 + " 找不到 \"installationFree\": …, 一行，querySchemes 无处插入")
    indent = anchor.group(1)
    block = "\n%s\"querySchemes\": [\n%s\n%s]," % (
        indent, ",\n".join(indent + "  " + json.dumps(s) for s in schemes), indent)
    return text[:anchor.end()] + block + text[anchor.end():]


# ---------------------------------------------------------------- 汇总

INDEX = HEADER + """// generated 模块统一导出（import { … } from 'generated'）。
// 'generated/ets/DebugOnly' 由 hvigor 按 target 选目录：staging target（Debug / Staging）→ src/staging，导出 DebugRoutes；
// default target（Release）→ src/release，只导出一个 false 标记，Release 里没有 DebugRoutes、debug_only 路由名
// 与版本检查假数据 AppVersionCheckExample（APP-02c）。

%s
export * from 'generated/ets/DebugOnly';
"""

RELEASE_DEBUG_ONLY = HEADER + """// Release（generated 模块 default target）：debug_only 路由不编译进来；DebugRoutes 只在 src/staging。

export const DEBUG_ROUTES_COMPILED: boolean = false;
"""

STAGING_DEBUG_ONLY = HEADER + """// Debug / Staging（generated 模块 staging target）：导出 debug_only 路由表与版本检查假数据（APP-02c）。

export { DebugRoutes } from './DebugRoutes';
export { AppVersionCheckExample } from './AppVersionCheckExample';

export const DEBUG_ROUTES_COMPILED: boolean = true;
"""


def build_outputs():
    enums = collect_enums()
    enum_src, type_names = gen_enums(enums)
    enum_values = dict(enums)
    if "route_entry" not in enum_values:
        raise GenError("契约缺 route_entry 枚举（RouteSpec.entries 依赖它）")
    route_entry_type = type_names["route_entry"]
    route_entry_values = set(enum_values["route_entry"])
    main = os.path.join(MODULE, "src", "main", "ets")
    bundled_text = bundled_config_text()
    query_entries = harmony_query_schemes()
    outputs = {
        os.path.join(main, "ContractEnums.ets"): enum_src,
        os.path.join(main, "ErrorCodes.ets"): gen_error_codes(),
        os.path.join(main, "Routes.ets"): gen_routes(route_entry_type, route_entry_values),
        os.path.join(main, "BridgeMethods.ets"): gen_bridge(),
        os.path.join(main, "BridgeContract.ets"): gen_bridge_contract(),
        os.path.join(main, "DefaultTexts.ets"): gen_texts(),
        os.path.join(main, "DesignTokens.ets"): gen_tokens(),
        os.path.join(MODULE, "src", "main", "resources", "rawfile", "texts.default.json"):
            read_text("contracts/texts.default.json"),
        os.path.join(MODULE, "src", "staging", "ets", "DebugRoutes.ets"):
            gen_debug_routes(route_entry_type, route_entry_values),
        os.path.join(main, "AppStores.ets"): gen_app_stores(),
        os.path.join(main, "AppQueries.ets"): gen_app_queries(query_entries),
        ENTRY_MODULE_JSON5: patch_module_query_schemes(module_query_schemes(query_entries)),
        os.path.join(main, "ApiOperations.ets"): gen_api_operations(),
        os.path.join(MODULE, "src", "staging", "ets", "AppVersionCheckExample.ets"): gen_app_version_check_example(),
        os.path.join(MODULE, "src", "staging", "ets", "DebugOnly.ets"): STAGING_DEBUG_ONLY,
        os.path.join(MODULE, "src", "release", "ets", "DebugOnly.ets"): RELEASE_DEBUG_ONLY,
        os.path.join(MODULE, "src", "test", "ContractSnapshotData.ets"): gen_snapshot_data(),
        os.path.join(DS_MODULE, "src", "test", "FormatVectorsData.ets"): gen_format_vectors_data(),
        os.path.join(DS_MODULE, "src", "test", "CtaKeyVectorsData.ets"): gen_cta_key_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "RealnameVectorsData.ets"): gen_realname_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "RouterVectorsData.ets"): gen_router_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "PrivacyGateVectorsData.ets"): gen_privacy_gate_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "UpdateGateVectorsData.ets"): gen_update_gate_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "NetworkVectorsData.ets"): gen_network_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "RequestSignVectorsData.ets"): gen_request_sign_vectors_data(),
        os.path.join(main, "ClientEvents.ets"): gen_client_events(type_names.values()),
        os.path.join(main, "DeviceHashSeeds.ets"): gen_device_hash_seeds(),
        os.path.join(main, "BundledConfig.ets"): gen_bundled_config(bundled_text),
        os.path.join(main, "DefaultHomePage.ets"): gen_default_home(default_home_text()),
        os.path.join(MODULE, "src", "main", "resources", "rawfile", "default_home.json"): default_home_text(),
        os.path.join(MODULE, "src", "main", "resources", "rawfile", "default_config.json"): bundled_text,
        os.path.join(CORE_MODULE, "src", "test", "ClientCoreVectorsData.ets"): gen_client_core_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "DeviceHashVectorsData.ets"): gen_device_hash_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "BridgeVectorsData.ets"): gen_bridge_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "LinkPatternVectorsData.ets"): gen_link_pattern_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "ExternalNavigationVectorsData.ets"): gen_external_navigation_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "LoginVectorsData.ets"): gen_login_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "SearchProductVectorsData.ets"): gen_search_product_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "OAuthLoginVectorsData.ets"): gen_oauth_login_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "OpenTradeVectorsData.ets"): gen_open_trade_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "ClipboardVectorsData.ets"): gen_clipboard_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "ClipboardCandidatesVectorsData.ets"):
            gen_clipboard_candidates_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "ClipboardHarmonyVectorsData.ets"): gen_clipboard_harmony_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "OrderVectorsData.ets"): gen_order_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "WalletVectorsData.ets"): gen_wallet_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "MeVectorsData.ets"): gen_me_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "PrivacyVisualVectorsData.ets"): gen_privacy_visual_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "RiskAppealVisualVectorsData.ets"): gen_risk_appeal_visual_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "HomeVectorsData.ets"): gen_home_vectors_data(),
        os.path.join("entry", "src", "staging", "ets", "variant", "HomeGoldenPages.ets"): gen_home_golden_pages(),
        os.path.join(CORE_MODULE, "src", "test", "AgentVectorsData.ets"): gen_agent_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "AgentTransportVectorsData.ets"): gen_agent_transport_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "AccountVectorsData.ets"): gen_account_vectors_data(),
        os.path.join(CORE_MODULE, "src", "test", "AgentStreamFixturesData.ets"): gen_agent_stream_fixtures_data(),
        os.path.join("entry", "src", "staging", "ets", "variant", "AgentFixtures.ets"): gen_agent_debug_fixtures(),
        os.path.join(CORE_MODULE, "src", "test", "TestDebugRoutes.ets"):
            gen_core_test_debug_routes(route_entry_type, route_entry_values),
    }
    outputs.update(build_test_outputs(ROOT))
    # TOKENS-PIPE：主题资源与 CouliThemeTokens 同一次从锁定快照生成，--check 一并覆盖（gen_theme.check 仍供 HM-LINT-11）。
    outputs.update(gen_theme.build_outputs())
    outputs[os.path.join(MODULE, "Index.ets")] = INDEX % index_exports(outputs, main)
    return outputs


def index_exports(outputs, main):
    lines = []
    for name in ("ContractEnums", "ErrorCodes", "Routes", "BridgeMethods", "BridgeContract", "DefaultTexts", "DesignTokens", "AppStores", "AppQueries",
                 "ApiOperations", "ClientEvents", "DeviceHashSeeds", "BundledConfig", "DefaultHomePage"):
        src = outputs[os.path.join(main, name + ".ets")]
        names = re.findall(r"^export (?:enum|class|function|const|type) ([A-Za-z0-9_]+)", src, re.M)
        lines.append("export {\n%s\n} from './src/main/ets/%s';" % (",\n".join("  " + n for n in names), name))
    return "\n".join(lines)


# 由生成器完全拥有的目录：里面出现不是本次生成的文件也算漂移。
OWNED_DIRS = [
    os.path.join(MODULE, "src", "main", "ets"),
    os.path.join(MODULE, "src", "main", "resources", "rawfile"),
    os.path.join(MODULE, "src", "staging"),
    os.path.join(MODULE, "src", "release"),
]


def owned_files(base):
    found = set()
    for d in OWNED_DIRS:
        full = os.path.join(base, d)
        if not os.path.isdir(full):
            continue
        for dirpath, _, names in os.walk(full):
            for name in names:
                if name == ".DS_Store":
                    continue
                found.add(os.path.relpath(os.path.join(dirpath, name), base))
    return found


def write_outputs(base, outputs):
    for rel in owned_files(base) - set(outputs):
        os.remove(os.path.join(base, rel))
    for rel, text in outputs.items():
        path = os.path.join(base, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)


def check(outputs):
    drift = []
    tmp = tempfile.mkdtemp(prefix="couli-gen-")
    try:
        write_outputs(tmp, outputs)
        for rel in sorted(outputs):
            current = os.path.join(ROOT, rel)
            if not os.path.isfile(current):
                drift.append(rel + "（缺失）")
                continue
            with open(current, encoding="utf-8", newline="") as a, open(os.path.join(tmp, rel), encoding="utf-8", newline="") as b:
                if a.read() != b.read():
                    drift.append(rel)
        for rel in sorted(owned_files(ROOT) - set(outputs)):
            drift.append(rel + "（多余，不是生成物）")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return drift


def main(argv):
    if len(argv) > 1 and argv[1] not in ("--check",):
        print("用法：gen.py [--check]", file=sys.stderr)
        return 2
    try:
        outputs = build_outputs()
    except GenError as e:
        print("gen.py: " + str(e), file=sys.stderr)
        return 1
    if len(argv) > 1 and argv[1] == "--check":
        drift = check(outputs)
        if drift:
            print("gen.py --check：生成物与快照不一致（运行 python3 tools/codegen/gen.py 重新生成）：", file=sys.stderr)
            for rel in drift:
                print("  " + rel, file=sys.stderr)
            return 1
        print("gen.py --check：%d 个生成物与快照一致" % len(outputs))
        return 0
    write_outputs(ROOT, outputs)
    print("gen.py：已生成 %d 个文件" % len(outputs))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
