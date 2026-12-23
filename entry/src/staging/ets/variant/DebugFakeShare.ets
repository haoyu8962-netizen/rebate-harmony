// Debug / Staging 专用：分享页 createShare 的本机假数据与测试图（APP-13s / HM-10s F7）。只在 product=staging 编译，Release 没有本文件，
// 测试图也只在 src/staging/resources（Release 的 default target 不挂这个资源目录）。由 DebugFakeServer 在启动参数打开时调用，不发任何网络请求；
// 测试图经 BuildVariant.shareImageFetcher 按图片地址给出（同一道替身闸门 DebugFakeServer.mockGate）。值都是合成样例，不是任何平台的真实报文。
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ShareImageFetcher } from 'core';
import { FakeAnswer } from './DebugFakeSearch';

/** 固定标记（Release 制品不得出现）。 */
export const DEBUG_FAKE_SHARE_MARKER: string = 'COULI_FAKE_SHARE_SERVER_APP13S_7b3e51';
/** 启动参数键（aa start ... --ps couli_debug_share_scene <scene>）。 */
export const DEBUG_SHARE_SCENE_KEY: string = 'couli_debug_share_scene';

/** 测试图地址（.invalid 保留域名：假服务没开时真实取图必然失败，不会连到任何地方）。顺序 = 契约 images[] 顺序。 */
const IMAGE_HOST: string = 'https://img.couli-debug.invalid/share/';
const IMAGE_1: string = IMAGE_HOST + 'share-test-1-red-circle.png';
const IMAGE_2: string = IMAGE_HOST + 'share-test-2-blue-triangle.png';

/** 同一个幂等键的「服务端」记录：首次结果（0 与 3xxxx 才保存，照平台幂等模块的标准模式）。 */
class StoredAnswer {
  readonly code: number;
  readonly data: string;

  constructor(code: number, data: string) {
    this.code = code;
    this.data = data;
  }
}

function pad12(n: number): string {
  return ('000000000000' + n.toString(16)).slice(-12);
}

/**
 * 场景（启动参数 couli_debug_share_scene，缺省 ok）：
 * - ok：成功；同一幂等键重放原结果（同一个 link_id），新键新 link（照契约：同键重试回原 link，新页面新键新 link）；
 * - lost_once：本进程第一次新键「服务端已处理但客户端收不到」（记下结果、回断连）；同页【重试】用同键拿到同一个 link，之后照 ok；
 * - slow：3 秒后才回答（生成中【取消】、离开后迟到回包丢弃）；
 * - fail：一律 50303（临时失败，不保存，同键重试会再算一次）；
 * - auth：第一个新键 30101（保存，同键重放 30101）；去授权回来按新键 → 成功；
 * - final：30141（商品已下架，只给【知道了】）。
 * 每产生一条新分享记录打一行日志（share fake created n=…），设备验收按它核对服务端记录数。
 */
export class DebugFakeShare {
  static readonly marker: string = DEBUG_FAKE_SHARE_MARKER;
  static scene: string = '';
  private static readonly stored: Map<string, StoredAnswer> = new Map<string, StoredAnswer>();
  private static created: number = 0;
  private static lostUsed: boolean = false;
  private static authUsed: boolean = false;

  /** 换场景：清掉记录（每次带这个启动参数都从头开始）。 */
  static reset(scene: string): void {
    DebugFakeShare.scene = scene;
    DebugFakeShare.stored.clear();
    DebugFakeShare.lostUsed = false;
    DebugFakeShare.authUsed = false;
  }

  /** POST /v1/shares；其余 null。 */
  static answer(url: string, method: string, body: string | null, idempotencyKey: string | undefined): FakeAnswer | null {
    if (method !== 'POST' || !url.split('?')[0].endsWith('/v1/shares')) {
      return null;
    }
    const s: string = DebugFakeShare.scene;
    const delay: number = s === 'slow' ? 3000 : 600;
    const key: string = idempotencyKey ?? '';
    const replay: StoredAnswer | undefined = DebugFakeShare.stored.get(key);
    if (key.length > 0 && replay !== undefined) {
      hilog.info(0x0000, 'Couli', 'share fake replay code=%{public}d n=%{public}d', replay.code, DebugFakeShare.created);
      return new FakeAnswer(replay.code, replay.data, delay);
    }
    if (s === 'fail') {
      return new FakeAnswer(50303, '{}', delay);
    }
    if (s === 'final') {
      return DebugFakeShare.keep(key, new FakeAnswer(30141, '{}', delay));
    }
    if (s === 'auth' && !DebugFakeShare.authUsed) {
      DebugFakeShare.authUsed = true;
      return DebugFakeShare.keep(key, new FakeAnswer(30101, '{"auth_methods":["web_code"],"auth_url":null,"state":null}',
        delay));
    }
    const productKey: string = DebugFakeShare.productKeyOf(body);
    DebugFakeShare.created++;
    const n: number = DebugFakeShare.created;
    const answer: FakeAnswer = new FakeAnswer(0, DebugFakeShare.materials(n, productKey), delay);
    DebugFakeShare.keep(key, answer);
    hilog.info(0x0000, 'Couli', 'share fake created n=%{public}d key=%{public}s %{public}s', n, key.substring(0, 8),
      DebugFakeShare.marker);
    if (s === 'lost_once' && !DebugFakeShare.lostUsed) {
      // 服务端已处理（记录已保存），客户端收不到回包：按断连结束（FakeAnswer code -1，DebugFakeServer 回 DISCONNECT）。
      DebugFakeShare.lostUsed = true;
      return new FakeAnswer(-1, '{}', delay);
    }
    return answer;
  }

  private static keep(key: string, answer: FakeAnswer): FakeAnswer {
    if (key.length > 0 && (answer.code === 0 || (answer.code >= 30000 && answer.code < 40000))) {
      DebugFakeShare.stored.set(key, new StoredAnswer(answer.code, answer.data));
    }
    return answer;
  }

  private static productKeyOf(body: string | null): string {
    if (body === null) {
      return '';
    }
    try {
      const parsed: Record<string, Object> = JSON.parse(body) as Record<string, Object>;
      const key: Object | undefined = parsed['product_key'];
      return typeof key === 'string' ? key as string : '';
    } catch (e) {
      return '';
    }
  }

  /** 淘宝有券样例（契约 ShareMaterials；copy.parts 六段全返回、全部默认勾选；poster_url 为 null；images = [红底圆圈「1」, 蓝底三角「2」]）。 */
  private static materials(n: number, productKey: string): string {
    const linkId: string = '0199a3b4-5c6d-7e8f-9a0b-' + pad12(0x5ad000 + n);
    const shareUrl: string = 'https://s.click.example.test/t?e=dbgshare' + n;
    const tpwd: string = '₤DbgShare' + n + '₤';
    const title: string = productKey.endsWith(':milk') || productKey.length === 0 ?
      '全脂纯牛奶 250ml × 24 盒 整箱装 早餐奶 学生奶' : '测试分享商品 ' + productKey;
    const parts: Record<string, Object> = {};
    parts['title'] = title;
    parts['price_line'] = '券后 ¥46.78 · 10-12 取价';
    parts['pre_coupon_line'] = '券前价 ¥56.78';
    parts['coupon_line'] = '券面额 ¥10';
    parts['tpwd_line'] = '复制 ' + tpwd + ' 打开淘宝';
    parts['link_line'] = '下单链接 ' + shareUrl;
    const order: string[] = ['title', 'price_line', 'pre_coupon_line', 'coupon_line', 'tpwd_line', 'link_line'];
    const lines: string[] = order.map((k: string): string => parts[k] as string);
    lines.push('券后价按单件计算，不含运费及会员价等优惠，以下单页为准');
    const copy: Record<string, Object> = {};
    copy['default_text'] = lines.join('\n');
    copy['parts'] = parts;
    copy['include_default'] = order;
    const img1: Record<string, Object> = {};
    img1['url'] = IMAGE_1;
    const img2: Record<string, Object> = {};
    img2['url'] = IMAGE_2;
    const est: Record<string, Object> = {};
    est['rebate_min_fen'] = 210;
    est['rebate_max_fen'] = 210;
    est['rebate_basis'] = 'normal';
    const data: Record<string, Object | null> = {};
    data['link_id'] = linkId;
    data['share_url'] = shareUrl;
    data['tpwd'] = tpwd;
    data['poster_url'] = null;
    data['images'] = [img1, img2];
    data['copy'] = copy;
    data['est_promo'] = est;
    data['quoted_at'] = new Date(Date.now() - 5 * 60 * 1000).toISOString();
    return JSON.stringify(data);
  }

  /** 是不是假服务的测试图地址。 */
  static ownsImage(url: string): boolean {
    return url === IMAGE_1 || url === IMAGE_2;
  }

  /** 测试图字节（包内 src/staging/resources/base/media，逐字节同任务书给的两张 PNG）；读不出为 null。 */
  static imageBytes(context: common.Context, url: string): ArrayBuffer | null {
    try {
      const res: Resource = url === IMAGE_1 ? $r('app.media.share_test_1_red_circle') :
        $r('app.media.share_test_2_blue_triangle');
      const bytes: Uint8Array = context.resourceManager.getMediaContentSync(res.id);
      return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    } catch (e) {
      hilog.warn(0x0000, 'Couli', '%{public}s', 'share fake image unreadable');
      return null;
    }
  }
}

/**
 * 分享页取图的调试包装：替身闸门放行（假服务打开且当前环境允许调试假数据）且是测试图地址时给包内测试图；其余交给真实取图（每次调用重新判断）。
 */
export class DebugShareImageFetcher implements ShareImageFetcher {
  private readonly context: common.Context;
  private readonly real: ShareImageFetcher;
  private readonly gate: () => boolean;

  constructor(context: common.Context, real: ShareImageFetcher, gate: () => boolean) {
    this.context = context;
    this.real = real;
    this.gate = gate;
  }

  fetch(url: string): Promise<ArrayBuffer | null> {
    if (this.gate() && DebugFakeShare.ownsImage(url)) {
      const bytes: ArrayBuffer | null = DebugFakeShare.imageBytes(this.context, url);
      return new Promise<ArrayBuffer | null>((resolve: (v: ArrayBuffer | null) => void): void => {
        setTimeout((): void => resolve(bytes), 300);
      });
    }
    return this.real.fetch(url);
  }
}
