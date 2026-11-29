#!/bin/bash
# 带百川鸿蒙 SDK 的 Staging 单独构建（HM-17，NATIVE/TB-APP-AUTH-HM/plan.md §3.3 第 3 条；D10-3742 Q3 / Q4 / Q8 / Q10）。
# 不是冻结件，也不进整轮：整轮（tools/ci/verify.sh、device-test.sh）照旧编桩、一字不改。
#
# 做什么：
#   1. 核 SDK 目录（只认环境变量 COULI_BAICHUAN_HM_DIR）：按 tools/vendor/baichuan-harmony-1.0.1.sha256 逐个核摘要，pending 一律不过；
#   2. 核仓库：工作树干净（含未跟踪文件），给了 --head 时 HEAD 必须是它；仓库内任何 oh-package*.json5 都不得出现 @ohos/alibc；
#   3. rsync 到它自己的镜像（默认 ~/couli-build/rebate-harmony/<工作树名>-bcsdk，不碰 verify.sh 的镜像）；
#   4. 在镜像里把 tgz 复制到 vendor/，给 entry/oh-package.json5 加 "@ohos/alibc": "file:../vendor/<tgz>"，ohpm install
#      （这个镜像里的锁文件会变，不回写仓库）；
#   5. hvigorw -p product=staging -p buildMode=release -p couliBaichuan=on assembleHap（entry/hvigorfile.ts 的插件再核一遍并换源码目录）；
#   6. 核产物：日志有 `COULI baichuan sdk: on (`、hap 的 module.json 依赖里有 alibc、modules.abc 里没有桩目录的记录、找到 alibc 的 HSP，
#      打印 sha256；
#   7. tools/ci/hm17/check_module_surface.py --product staging --sdk 核 module.json 的入站 scheme、querySchemes、alibc 依赖
#      正好等于基线 + 生成项（plan.md §5「怎么核漂移」第 3 条）；不符脚本失败。
#
# 用法：
#   COULI_BAICHUAN_HM_DIR=<SDK 目录> tools/vendor/hm-baichuan-staging.sh [--head <提交>]   带包打 Staging
#   COULI_BAICHUAN_HM_DIR=<SDK 目录> tools/vendor/hm-baichuan-staging.sh --check-sdk       只核 SDK 目录，不构建
#   COULI_BAICHUAN_HM_DIR=<SDK 目录> tools/vendor/hm-baichuan-staging.sh --digest          打印清单里各文件的实算摘要（填清单用，不判定）
# 环境变量：COULI_BAICHUAN_HM_DIR（必填）、COULI_HM_BCSDK_BUILD_DIR（镜像目录，可选）、DEVECO_HOME、DEVECO_SDK_HOME。
# 退出码：0 成功；1 核对或构建失败；2 用法错误。兼容 macOS 自带 bash 3.2；路径一律加引号。
set -euo pipefail

MODE=build
EXPECT_HEAD=""
while [ $# -gt 0 ]; do
    case "$1" in
        --head) [ $# -ge 2 ] || { echo "用法：--head <提交>" >&2; exit 2; }; EXPECT_HEAD="$2"; shift 2 ;;
        --check-sdk) MODE=check; shift ;;
        --digest) MODE=digest; shift ;;
        *) echo "用法：hm-baichuan-staging.sh [--head <提交> | --check-sdk | --digest]" >&2; exit 2 ;;
    esac
done

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MANIFEST="$ROOT/tools/vendor/baichuan-harmony-1.0.1.sha256"
DEPENDENCY="@ohos/alibc"
LOG_ON="COULI baichuan sdk: on ("

die() {
    echo "hm-baichuan-staging：$1" >&2
    exit 1
}

sha256_of() {
    shasum -a 256 "$1" | awk '{print $1}'
}

# ---------------------------------------------------------------- 1. SDK 目录
SDK_DIR="${COULI_BAICHUAN_HM_DIR:-}"
[ -n "$SDK_DIR" ] || die "没有设环境变量 COULI_BAICHUAN_HM_DIR"
case "$SDK_DIR" in
    /*) ;;
    *) die "COULI_BAICHUAN_HM_DIR 必须是绝对路径：$SDK_DIR" ;;
esac
printf '%s' "$SDK_DIR" | LC_ALL=C grep -Eq '^[ -~]+$' || die "COULI_BAICHUAN_HM_DIR 只能含 ASCII：$SDK_DIR"
[ -d "$SDK_DIR" ] || die "SDK 目录不存在：$SDK_DIR"
[ -f "$MANIFEST" ] || die "找不到摘要清单 $MANIFEST"

TGZ=""
PROBLEMS=""
COUNT=0
while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in ''|'#'*) continue ;; esac
    digest="$(printf '%s\n' "$line" | awk '{print $1}')"
    name="$(printf '%s\n' "$line" | awk '{print $2}')"
    if ! printf '%s' "$name" | grep -Eq '^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$' || printf '%s' "$name" | grep -Eq '(^|/)\.\.(/|$)'; then
        die "清单里的文件名不对：$line"
    fi
    if [ "$digest" != "pending" ] && ! printf '%s' "$digest" | grep -Eq '^[0-9a-f]{64}$'; then
        die "清单里的摘要不对：$line"
    fi
    COUNT=$((COUNT + 1))
    case "$name" in *.tgz) TGZ="$name" ;; esac
    file="$SDK_DIR/$name"
    if [ "$MODE" = "digest" ]; then
        if [ -f "$file" ]; then
            printf '%s  %s\n' "$(sha256_of "$file")" "$name"
        else
            printf '缺  %s\n' "$name"
        fi
        continue
    fi
    if [ "$digest" = "pending" ]; then
        PROBLEMS="${PROBLEMS}；$name 的摘要还是 pending"
    elif [ ! -f "$file" ]; then
        PROBLEMS="${PROBLEMS}；缺 $name"
    elif [ "$(sha256_of "$file")" != "$digest" ]; then
        PROBLEMS="${PROBLEMS}；$name 的摘要和清单不符"
    fi
done < "$MANIFEST"
[ "$COUNT" -gt 0 ] || die "清单里没有任何文件：$MANIFEST"
[ "$MODE" = "digest" ] && exit 0
[ -z "$PROBLEMS" ] || die "SDK 目录核对不过（${PROBLEMS#；}）"
[ -n "$TGZ" ] || die "清单里没有 .tgz 包"
# 安全图片与仓库外清单由 entry/hvigorfile.ts 的插件核（放了就必须对得上，没放也能打）；这里只报有没有。
if [ -f "$SDK_DIR/resources/base/media/yw_1222.jpg" ]; then
    echo "SDK 目录：${SDK_DIR}（清单 ${COUNT} 项核对通过；有安全图片，摘要由插件对仓库外清单核）"
else
    echo "SDK 目录：${SDK_DIR}（清单 ${COUNT} 项核对通过；没有安全图片，SDK 初始化预期失败）"
fi
[ "$MODE" = "check" ] && exit 0

# ---------------------------------------------------------------- 2. 仓库
DEVECO_HOME="${DEVECO_HOME:-/Applications/DevEco-Studio.app/Contents}"
HVIGORW="$DEVECO_HOME/tools/hvigor/bin/hvigorw"
OHPM="$DEVECO_HOME/tools/ohpm/bin/ohpm"
NODE_BIN="$DEVECO_HOME/tools/node/bin"
JSON5_MODULE="$DEVECO_HOME/tools/hvigor/hvigor-ohos-plugin/node_modules/json5"
export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$DEVECO_HOME/sdk}"
if [ -z "${JAVA_HOME:-}" ] && [ -d "$DEVECO_HOME/jbr/Contents/Home" ]; then
    export JAVA_HOME="$DEVECO_HOME/jbr/Contents/Home"
fi
export PATH="${JAVA_HOME:+$JAVA_HOME/bin:}$NODE_BIN:$PATH"
for tool in "$HVIGORW" "$OHPM" "$NODE_BIN/node"; do
    [ -x "$tool" ] || die "找不到 ${tool}（设 DEVECO_HOME）"
done

HEAD="$(git -C "$ROOT" rev-parse HEAD)" || die "读不出 HEAD"
if [ -n "$EXPECT_HEAD" ]; then
    WANT="$(git -C "$ROOT" rev-parse --verify "$EXPECT_HEAD^{commit}" 2>/dev/null)" || die "--head 不是有效提交：$EXPECT_HEAD"
    [ "$HEAD" = "$WANT" ] || die "HEAD 是 ${HEAD}，不是 --head 给的 $WANT"
fi
DIRTY="$(git -C "$ROOT" status --porcelain --untracked-files=all)" || die "git status 失败"
[ -z "$DIRTY" ] || die "工作树不干净，先收拾好再打（git status --porcelain 非空）"
rc=0
git -C "$ROOT" grep -n -F "$DEPENDENCY" -- '*oh-package*.json5' >/dev/null || rc=$?
case "$rc" in
    0) die "仓库里的 oh-package*.json5 出现了 ${DEPENDENCY}（D10-3742 Q3：SDK 依赖只在带包镜像里加）" ;;
    1) ;;
    *) die "git grep 失败（退出码 ${rc}）" ;;
esac

# ---------------------------------------------------------------- 3. 自己的镜像
BUILD_DIR="${COULI_HM_BCSDK_BUILD_DIR:-$HOME/couli-build/rebate-harmony/$(basename "$ROOT")-bcsdk}"
BUILD_DIR="$(printf '%s' "$BUILD_DIR" | sed -e 's#//*#/#g' -e 's#/$##')"
case "$BUILD_DIR" in
    /*) ;;
    *) die "COULI_HM_BCSDK_BUILD_DIR 必须是绝对路径：$BUILD_DIR" ;;
esac
printf '%s' "$BUILD_DIR" | grep -Eq '^(/[A-Za-z0-9._()@ -]+)+$' \
    || die "镜像目录含 hvigor 不接受的字符（只能 ASCII 字母数字 ._()@ - 空格）：$BUILD_DIR"
for bad in /tmp /private/tmp "${TMPDIR:-/nonexistent-tmpdir}"; do
    bad="$(printf '%s' "$bad" | sed -e 's#//*#/#g' -e 's#/$##')"
    case "$BUILD_DIR/" in "$bad"/*) die "镜像目录不能在 $bad 下：$BUILD_DIR" ;; esac
done
VERIFY_DIR="${COULI_HM_BUILD_DIR:-$HOME/couli-build/rebate-harmony/$(basename "$ROOT")}"
[ "$BUILD_DIR" != "$(printf '%s' "$VERIFY_DIR" | sed -e 's#//*#/#g' -e 's#/$##')" ] \
    || die "镜像目录和 verify.sh 的镜像相同：$BUILD_DIR"
OUT_DIR="$BUILD_DIR/.bcsdk-out"
LOG_DIR="$OUT_DIR/logs"

mkdir -p "$BUILD_DIR"
rsync -a --delete \
    --exclude 'oh_modules' --exclude 'build' --exclude '.hvigor' --exclude '.test' --exclude '.preview' \
    --exclude '.git' --exclude '.idea' --exclude '.DS_Store' --exclude '.verify-out' --exclude '.bcsdk-out' \
    --exclude '/vendor/' \
    "$ROOT/" "$BUILD_DIR/" || die "rsync 失败"
rm -rf "$BUILD_DIR/vendor" "$OUT_DIR"
mkdir -p "$BUILD_DIR/vendor" "$LOG_DIR"
cp "$SDK_DIR/$TGZ" "$BUILD_DIR/vendor/$TGZ" || die "复制 $TGZ 失败"
cmp -s "$SDK_DIR/$TGZ" "$BUILD_DIR/vendor/$TGZ" || die "复制后的 $TGZ 与原件不一致"

# ---------------------------------------------------------------- 4. 镜像里加依赖 + ohpm install
"$NODE_BIN/node" - "$JSON5_MODULE" "$BUILD_DIR/entry/oh-package.json5" "$DEPENDENCY" "file:../vendor/$TGZ" <<'JS' \
    || die "改写镜像里的 entry/oh-package.json5 失败"
const fs = require('fs');
const [json5, file, name, spec] = process.argv.slice(2);
const pkg = require(json5).parse(fs.readFileSync(file, 'utf8'));
pkg.dependencies = pkg.dependencies || {};
if (pkg.dependencies[name] !== undefined) {
  console.error(file + ' 已经有 ' + name);
  process.exit(1);
}
pkg.dependencies[name] = spec;
fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + '\n');
console.log('镜像 entry/oh-package.json5：dependencies["' + name + '"] = "' + spec + '"');
JS
if ! (cd "$BUILD_DIR" && "$OHPM" install --all) >"$LOG_DIR/ohpm-install.log" 2>&1; then
    tail -20 "$LOG_DIR/ohpm-install.log" || true
    die "ohpm install 失败，见 $LOG_DIR/ohpm-install.log"
fi

# ---------------------------------------------------------------- 5. 带包构建
LOG="$LOG_DIR/build-staging-bcsdk.log"
HAP="$BUILD_DIR/entry/build/staging/outputs/staging/entry-staging-unsigned.hap"
rm -f "$HAP"
if ! (cd "$BUILD_DIR" && COULI_BAICHUAN_HM_DIR="$SDK_DIR" "$HVIGORW" --mode module -p product=staging -p buildMode=release \
        -p couliBaichuan=on assembleHap --no-daemon) >"$LOG" 2>&1; then
    grep -E "COULI baichuan sdk|ERROR|Error Message" "$LOG" | head -30 || true
    die "构建失败，见 $LOG"
fi

# ---------------------------------------------------------------- 6. 核产物
grep -F "$LOG_ON" "$LOG" || die "构建日志里没有「${LOG_ON}」，插件没有判定 on，见 $LOG"
[ -f "$HAP" ] || die "构建成功但找不到 $HAP"
cp "$HAP" "$OUT_DIR/Staging-bcsdk.hap" || die "复制 hap 失败"
python3 -I - "$OUT_DIR/Staging-bcsdk.hap" <<'PY' || die "产物核对不过"
import json, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    module = json.loads(z.read('module.json'))
    abc = z.read('ets/modules.abc').decode('latin1')
deps = module.get('module', {}).get('dependencies', []) or []
alibc = [d for d in deps if 'alibc' in json.dumps(d)]
if not alibc:
    print('hap 的 module.json dependencies 里没有 alibc：%s' % json.dumps(deps, ensure_ascii=False))
    sys.exit(1)
print('module.json dependencies（alibc）：%s' % json.dumps(alibc, ensure_ascii=False))
if 'entry/src/baichuan_stub/' in abc:
    print('modules.abc 里有 entry/src/baichuan_stub/ 的记录：带包构建仍编了桩')
    sys.exit(1)
# 提交 4 接线之后，这条是「真绑定确实编进去了」的唯一直接证据：找不到就判失败（HM-17 评审 r1 F8，D10-3882）
if 'entry/src/baichuan_sdk/' not in abc:
    print('modules.abc 里没有 entry/src/baichuan_sdk/ 的记录：真绑定没有编进带包产物')
    sys.exit(1)
print('modules.abc 里有 entry/src/baichuan_sdk/ 的记录')
PY
# 生成项（--skill-scheme / --query-scheme）现在为空：apps.json 还没有百川的项（plan.md §5 末段；生成器归契约线，D10-3742 Q7）。
SURFACE_CHECK="$ROOT/tools/ci/hm17/check_module_surface.py"
[ -f "$SURFACE_CHECK" ] || die "找不到 $SURFACE_CHECK"
rc=0
python3 -I "$SURFACE_CHECK" --hap "$OUT_DIR/Staging-bcsdk.hap" --product staging --sdk || rc=$?
[ "$rc" -eq 0 ] || die "模组声明核对不过（check_module_surface.py 退出码 ${rc}）"
HSPS="$(find "$BUILD_DIR" -path "$BUILD_DIR/oh_modules" -prune -o -path "$BUILD_DIR/vendor" -prune -o \
    -path '*/oh_modules' -prune -o -name '*alibc*.hsp' -type f -print)"
if [ -z "$HSPS" ]; then
    HSPS="$(find "$BUILD_DIR" -name '*alibc*.hsp' -type f -print)"
    [ -n "$HSPS" ] || die "镜像里找不到 alibc 的 HSP"
    echo "WARN 构建产物目录里没有 alibc 的 HSP，只在 oh_modules 里找到（安装时要单独装它）"
fi
echo "产物 sha256："
printf '  %s  %s\n' "$(sha256_of "$OUT_DIR/Staging-bcsdk.hap")" "$OUT_DIR/Staging-bcsdk.hap"
printf '%s\n' "$HSPS" | while IFS= read -r hsp; do
    printf '  %s  %s\n' "$(sha256_of "$hsp")" "$hsp"
done
echo "HM_BAICHUAN_STAGING_OK head=$HEAD 镜像=$BUILD_DIR 日志=$LOG"
