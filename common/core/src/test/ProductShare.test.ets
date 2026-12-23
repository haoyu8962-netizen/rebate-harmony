// APP-13s / HM-10s（分享商品页切片）实现者单元测试（任务书 NATIVE/APP-13s/brief.md §3）：选图与序号、页面实例幂等键与迟到回包、
// 预览开关前后状态不变、文案勾选与编辑覆盖、交给系统分享的载荷、回包解析、素材图取图状态。不连网、不起模拟器：网络端口与取图端口都是本地替身。
import { describe, expect, it } from '@ohos/hypium';
import {
  ApiOutcome, ApiRequest, ApiResult, ProductShareController, SearchApiPort, ShareCopyPart, ShareCopyState, ShareErrorKind,
  ShareHandoffPayload, ShareImageKind, ShareImageLoader, ShareImagePort, ShareImageStatus, ShareMaterials, SharePhase,
  ShareRequestParams, ShareSelection, ShareToggle, TransportFailure
} from '../../Index';
import { flush } from './NetworkTestRig';
import { ShareViewerLayout } from 'designsystem/src/main/ets/logic/ShareViewerLayout';

/** 淘宝有券样例（契约 ShareMaterials 的形状；值是合成的）。 */
function materialsJson(linkSuffix: string, poster: boolean = false): string {
  const parts: Record<string, Object | null> = {};
  parts['title'] = '测试商品 A';
  parts['price_line'] = '券后 ¥46.78 · 10-12 取价';
  parts['pre_coupon_line'] = '券前价 ¥56.78';
  parts['coupon_line'] = '券面额 ¥10';
  parts['tpwd_line'] = '复制 ₤T' + linkSuffix + '₤ 打开淘宝';
  parts['link_line'] = null;
  const copy: Record<string, Object> = {};
  copy['default_text'] = '测试商品 A\n券后 ¥46.78 · 10-12 取价\n券前价 ¥56.78\n券面额 ¥10\n复制 ₤T' + linkSuffix
    + '₤ 打开淘宝\n券后价按单件计算，不含运费及会员价等优惠，以下单页为准';
  copy['parts'] = parts;
  copy['include_default'] = ['title', 'price_line', 'pre_coupon_line', 'coupon_line', 'tpwd_line', 'unknown_part'];
  const img1: Record<string, Object> = {};
  img1['url'] = 'https://img.example.test/1.png';
  const img2: Record<string, Object> = {};
  img2['url'] = 'https://img.example.test/2.png';
  const est: Record<string, Object> = {};
  est['rebate_min_fen'] = 210;
  est['rebate_max_fen'] = 210;
  est['rebate_basis'] = 'normal';
  const data: Record<string, Object | null> = {};
  data['link_id'] = '0199a3b4-5c6d-7e8f-9a0b-' + linkSuffix;
  data['share_url'] = 'https://s.click.example.test/t?e=' + linkSuffix;
  data['tpwd'] = '₤T' + linkSuffix + '₤';
  data['poster_url'] = poster ? 'https://img.example.test/poster.png' : null;
  data['images'] = [img1, img2];
  data['copy'] = copy;
  data['est_promo'] = est;
  data['quoted_at'] = '2026-12-01T10:00:00+08:00';
  return JSON.stringify(data);
}

function dataOf(json: string): Record<string, Object> {
  return JSON.parse(json) as Record<string, Object>;
}

function ok(json: string): ApiResult {
  return new ApiResult(ApiOutcome.SUCCESS, 0, '', dataOf(json), 'trace-ok-0a1b2c', 200, TransportFailure.NONE, null, null,
    null);
}

function business(code: number, reason: string | null = null): ApiResult {
  const data: Record<string, Object> = {};
  if (reason !== null) {
    data['reason'] = reason;
  }
  return new ApiResult(ApiOutcome.BUSINESS_ERROR, code, '', data, 'trace-err-9f8e7d', 400, TransportFailure.NONE, null, null,
    null);
}

function lost(): ApiResult {
  return new ApiResult(ApiOutcome.NETWORK_ERROR, -1, '', {}, '', 0, TransportFailure.TIMEOUT, null, null, null);
}

/** 网络端口替身：记下每个请求，回答由用例逐个放出（可模拟迟到）。 */
class FakePort implements SearchApiPort {
  readonly requests: ApiRequest[] = [];
  private readonly resolvers: ((r: ApiResult) => void)[] = [];
  cancelled: number = 0;

  request(request: ApiRequest): Promise<ApiResult> {
    this.requests.push(request);
    return new Promise<ApiResult>((resolve: (r: ApiResult) => void): void => {
      this.resolvers.push(resolve);
    });
  }

  cancelOwned(_owner: () => boolean): number {
    this.cancelled++;
    return 0;
  }

  answer(index: number, result: ApiResult): void {
    this.resolvers[index](result);
  }
}

class Keys {
  private n: number = 0;

  next(): string {
    this.n++;
    return 'key-' + this.n;
  }
}

class Rig {
  readonly port: FakePort = new FakePort();
  readonly keys: Keys = new Keys();
  account: string = 'account-a';
  changes: number = 0;

  controller(productKey: string = 'tb:milk'): ProductShareController {
    const c: ProductShareController = new ProductShareController(
      new ShareRequestParams('taobao', productKey, 'v1.ref.sig', '0199a3b4-5c6d-7e8f-9a0b-1c2d3e4f5a70'), this.port,
      (): string => this.keys.next(), (): string => this.account);
    c.onChange = (): void => {
      this.changes++;
    };
    return c;
  }
}

/** 进页并拿到内容。 */
async function opened(rig: Rig, suffix: string = '000000000001', poster: boolean = false): Promise<ProductShareController> {
  const c: ProductShareController = rig.controller();
  c.start();
  rig.port.answer(rig.port.requests.length - 1, ok(materialsJson(suffix, poster)));
  await flush();
  return c;
}

class FakeImagePort implements ShareImagePort {
  readonly fetched: string[] = [];
  readonly stored: string[] = [];
  private readonly resolvers: ((b: ArrayBuffer | null) => void)[] = [];

  fetch(url: string): Promise<ArrayBuffer | null> {
    this.fetched.push(url);
    return new Promise<ArrayBuffer | null>((resolve: (b: ArrayBuffer | null) => void): void => {
      this.resolvers.push(resolve);
    });
  }

  store(index: number, _bytes: ArrayBuffer, ext: string): string | null {
    const path: string = '/cache/share/' + index + '.' + ext;
    this.stored.push(path);
    return path;
  }

  answer(i: number, bytes: ArrayBuffer | null): void {
    this.resolvers[i](bytes);
  }
}

function png(): ArrayBuffer {
  return new Uint8Array([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13]).buffer;
}

export default function productShareTest() {
  describe('ProductShareHM10s', () => {
    // ---------------------------------------------------------------- 选图与序号（F5）
    it('s01_selection_order_follows_tick_order', 0, () => {
      const s: ShareSelection = new ShareSelection(4);
      expect(s.toggle(2)).assertTrue();
      expect(s.toggle(0)).assertTrue();
      expect(s.ordered().join(',')).assertEqual('2,0');
      expect(s.orderOf(2)).assertEqual(1);
      expect(s.orderOf(0)).assertEqual(2);
      expect(s.orderOf(1)).assertEqual(0);
      expect(s.count).assertEqual(2);
    });

    it('s02_untick_moves_later_orders_forward', 0, () => {
      const s: ShareSelection = new ShareSelection(4);
      s.toggle(0);
      s.toggle(1);
      s.toggle(3);
      expect(s.toggle(1)).assertFalse();
      expect(s.ordered().join(',')).assertEqual('0,3');
      expect(s.orderOf(3)).assertEqual(2);
      expect(s.isSelected(1)).assertFalse();
    });

    it('s03_select_all_appends_unticked_in_grid_order_keeping_existing_orders', 0, () => {
      const s: ShareSelection = new ShareSelection(4);
      s.toggle(2);
      s.selectAll();
      expect(s.ordered().join(',')).assertEqual('2,0,1,3');
      expect(s.orderOf(2)).assertEqual(1);
      expect(s.allSelected()).assertTrue();
      s.selectAll();
      expect(s.ordered().join(',')).assertEqual('2,0,1,3');
    });

    it('s03b_select_all_skips_images_not_ready_and_can_be_cleared', 0, () => {
      const s: ShareSelection = new ShareSelection(3);
      const ready = (index: number): boolean => index !== 1;
      expect(s.allSelected((_i: number): boolean => false)).assertFalse();
      s.selectAll(ready);
      expect(s.ordered().join(',')).assertEqual('0,2');
      expect(s.allSelected(ready)).assertTrue();
      expect(s.allSelected()).assertFalse();
      s.clear();
      expect(s.count).assertEqual(0);
      expect(s.allSelected(ready)).assertFalse();
    });

    it('s04b_controller_refuses_images_not_ready_but_can_untick', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig, '000000000001', true);
      expect(c.toggleImage(1)).assertTrue();
      c.imageReady = (index: number): boolean => index === 0;
      expect(c.toggleImage(2)).assertFalse();
      expect(c.selection.isSelected(2)).assertFalse();
      expect(c.toggleImage(1)).assertFalse();
      expect(c.selection.count).assertEqual(0);
      c.selectAll();
      expect(c.selection.ordered().join(',')).assertEqual('0');
      c.deselectAll();
      expect(c.selection.count).assertEqual(0);
    });

    it('s04_out_of_range_index_is_ignored', 0, () => {
      const s: ShareSelection = new ShareSelection(2);
      expect(s.toggle(2)).assertFalse();
      expect(s.toggle(-1)).assertFalse();
      expect(s.count).assertEqual(0);
    });

    it('s05_controller_grid_and_preview_share_one_selection', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig, '000000000001', true);
      expect(c.selection.total).assertEqual(3);
      expect(c.selection.count).assertEqual(0);
      c.toggleImage(2);
      c.openPreview(1);
      c.togglePreviewImage();
      expect(c.selection.ordered().join(',')).assertEqual('2,1');
      c.toggleImage(2);
      expect(c.selection.orderOf(1)).assertEqual(1);
    });

    // ---------------------------------------------------------------- 幂等键与迟到回包（F2）
    it('k01_first_open_sends_create_share_with_page_key_and_body', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      c.start();
      expect(rig.port.requests.length).assertEqual(1);
      const r: ApiRequest = rig.port.requests[0];
      expect(r.operationId).assertEqual('createShare');
      expect(r.idempotencyKey).assertEqual('key-1');
      const body: Record<string, Object> = JSON.parse(r.body as string) as Record<string, Object>;
      expect(body['platform'] as string).assertEqual('taobao');
      expect(body['product_key'] as string).assertEqual('tb:milk');
      expect(body['item_ref'] as string).assertEqual('v1.ref.sig');
      expect(body['source_link_id'] as string).assertEqual('0199a3b4-5c6d-7e8f-9a0b-1c2d3e4f5a70');
      expect(c.snapshot.phase).assertEqual(SharePhase.LOADING);
    });

    it('k02_retry_after_lost_response_reuses_the_same_key', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      rig.port.answer(0, lost());
      await flush();
      expect(c.snapshot.phase).assertEqual(SharePhase.ERROR);
      expect(c.snapshot.errorKind).assertEqual(ShareErrorKind.RETRY);
      expect(c.retry()).assertTrue();
      expect(rig.port.requests.length).assertEqual(2);
      expect(rig.port.requests[1].idempotencyKey).assertEqual('key-1');
      rig.port.answer(1, ok(materialsJson('000000000001')));
      await flush();
      expect(c.snapshot.phase).assertEqual(SharePhase.CONTENT);
      expect((c.snapshot.materials as ShareMaterials).linkId).assertEqual('0199a3b4-5c6d-7e8f-9a0b-000000000001');
      expect(c.sentKeys.join(',')).assertEqual('key-1,key-1');
    });

    it('k03_retry_after_temporary_business_failure_reuses_the_key', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      rig.port.answer(0, business(50303));
      await flush();
      expect(c.snapshot.errorKind).assertEqual(ShareErrorKind.RETRY);
      c.retry();
      expect(rig.port.requests[1].idempotencyKey).assertEqual('key-1');
    });

    it('k04_reopening_the_page_uses_a_new_key', 0, async () => {
      const rig: Rig = new Rig();
      const first: ProductShareController = await opened(rig);
      first.leave();
      const second: ProductShareController = rig.controller();
      second.start();
      expect(rig.port.requests.length).assertEqual(2);
      expect(rig.port.requests[0].idempotencyKey).assertEqual('key-1');
      expect(rig.port.requests[1].idempotencyKey).assertEqual('key-2');
      expect(second.idempotencyKey === first.idempotencyKey).assertFalse();
    });

    it('k05_late_response_after_leaving_is_dropped', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      const before: number = rig.changes;
      c.leave();
      expect(rig.port.cancelled).assertEqual(1);
      expect(rig.port.requests[0].owner !== null && (rig.port.requests[0].owner as () => boolean)()).assertFalse();
      rig.port.answer(0, ok(materialsJson('000000000001')));
      await flush();
      expect(c.snapshot.phase).assertEqual(SharePhase.LOADING);
      expect(c.snapshot.materials === null).assertTrue();
      expect(rig.changes).assertEqual(before);
    });

    it('k06_old_page_late_response_does_not_touch_the_new_page', 0, async () => {
      const rig: Rig = new Rig();
      const old: ProductShareController = rig.controller();
      old.start();
      old.leave();
      const fresh: ProductShareController = rig.controller();
      fresh.start();
      rig.port.answer(1, ok(materialsJson('000000000002')));
      await flush();
      rig.port.answer(0, ok(materialsJson('000000000001')));
      await flush();
      expect((fresh.snapshot.materials as ShareMaterials).linkId).assertEqual('0199a3b4-5c6d-7e8f-9a0b-000000000002');
      expect(old.snapshot.materials === null).assertTrue();
    });

    it('k07_response_for_another_account_is_dropped_and_retry_uses_a_new_key', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      expect((rig.port.requests[0].owner as () => boolean)()).assertTrue();
      rig.account = 'account-b';
      expect((rig.port.requests[0].owner as () => boolean)()).assertFalse();
      rig.port.answer(0, ok(materialsJson('000000000001')));
      await flush();
      expect(c.snapshot.materials === null).assertTrue();
      expect(c.snapshot.phase).assertEqual(SharePhase.ERROR);
      c.retry();
      expect(rig.port.requests[1].idempotencyKey).assertEqual('key-2');
    });

    it('k08_tapping_retry_while_in_flight_is_merged', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      rig.port.answer(0, lost());
      await flush();
      expect(c.retry()).assertTrue();
      expect(c.retry()).assertFalse();
      expect(rig.port.requests.length).assertEqual(2);
    });

    it('k09_after_auth_required_the_new_request_uses_a_new_key', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      rig.port.answer(0, business(30101));
      await flush();
      expect(c.snapshot.errorKind).assertEqual(ShareErrorKind.AUTH);
      expect(c.snapshot.errorTextKey).assertEqual('error.30101');
      c.retry();
      expect(rig.port.requests[1].idempotencyKey).assertEqual('key-2');
    });

    it('k10_final_errors_offer_no_retry_kind', 0, () => {
      expect(ProductShareController.kindOf(30141, null)).assertEqual(ShareErrorKind.FINAL);
      expect(ProductShareController.kindOf(30413, 'self_minor')).assertEqual(ShareErrorKind.FINAL);
      expect(ProductShareController.kindOf(50301, 'not_launched')).assertEqual(ShareErrorKind.FINAL);
      expect(ProductShareController.kindOf(50301, 'maintenance')).assertEqual(ShareErrorKind.RETRY);
      expect(ProductShareController.kindOf(30111, null)).assertEqual(ShareErrorKind.AUTH);
      expect(ProductShareController.kindOf(50303, null)).assertEqual(ShareErrorKind.RETRY);
    });

    // ---------------------------------------------------------------- 预览（F4）
    it('p01_preview_open_and_close_keep_selection_order_and_edited_copy', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.toggleImage(1);
      c.toggleImage(0);
      c.beginEdit();
      c.updateDraft('我的推荐语');
      c.finishEdit();
      const text: string = c.currentText();
      const sent: number = rig.port.requests.length;
      expect(c.openPreview(1)).assertTrue();
      expect(c.previewOpen).assertTrue();
      expect(c.previewIndex).assertEqual(1);
      c.previewMoved(0);
      expect(c.previewIndex).assertEqual(0);
      c.closePreview();
      expect(c.previewOpen).assertFalse();
      expect(c.selection.ordered().join(',')).assertEqual('1,0');
      expect(c.currentText()).assertEqual(text);
      expect((c.copy as ShareCopyState).edited).assertTrue();
      expect(rig.port.requests.length).assertEqual(sent);
    });

    it('p02_preview_toggle_changes_only_the_current_image', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.openPreview(1);
      expect(c.togglePreviewImage()).assertTrue();
      expect(c.selection.orderOf(1)).assertEqual(1);
      c.previewMoved(0);
      c.togglePreviewImage();
      expect(c.selection.ordered().join(',')).assertEqual('1,0');
      c.closePreview();
      expect(c.togglePreviewImage()).assertFalse();
    });

    it('p03_preview_cannot_open_out_of_range_or_before_content', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      expect(c.openPreview(0)).assertFalse();
      rig.port.answer(0, ok(materialsJson('000000000001')));
      await flush();
      expect(c.openPreview(2)).assertFalse();
      expect(c.previewOpen).assertFalse();
    });

    // ---------------------------------------------------------------- 文案（F3）
    it('c01_default_copy_is_ticked_parts_then_fixed_token_and_basis_lines', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      const copy: ShareCopyState = c.copy as ShareCopyState;
      expect(copy.requiredPart).assertEqual(ShareCopyPart.TPWD_LINE);
      expect(copy.options.length).assertEqual(5);
      expect(copy.body()).assertEqual('测试商品 A\n券后 ¥46.78 · 10-12 取价\n券前价 ¥56.78\n券面额 ¥10');
      expect(copy.tail()).assertEqual('复制 ₤T000000000001₤ 打开淘宝\n券后价按单件计算，不含运费及会员价等优惠，以下单页为准');
      expect(c.currentText()).assertEqual(copy.body() + '\n' + copy.tail());
      expect(copy.options[1].labelKey).assertEqual('share.include.price');
    });

    it('c02_untick_removes_the_line_and_required_line_cannot_be_unticked', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      expect(c.toggleCopyPart(ShareCopyPart.PRE_COUPON_LINE)).assertEqual(ShareToggle.APPLIED);
      expect(c.currentText().indexOf('券前价')).assertEqual(-1);
      expect(c.toggleCopyPart(ShareCopyPart.TPWD_LINE)).assertEqual(ShareToggle.IGNORED);
      expect(c.toggleCopyPart(ShareCopyPart.LINK_LINE)).assertEqual(ShareToggle.IGNORED);
      expect(c.currentText().indexOf('₤T000000000001₤') >= 0).assertTrue();
    });

    it('c03_after_edit_a_tick_change_needs_confirm_and_cancel_keeps_the_edit', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.beginEdit();
      c.updateDraft('早餐常备');
      c.finishEdit();
      expect(c.toggleCopyPart(ShareCopyPart.TITLE)).assertEqual(ShareToggle.NEEDS_CONFIRM);
      expect((c.copy as ShareCopyState).isChecked(ShareCopyPart.TITLE)).assertTrue();
      expect(c.currentText().startsWith('早餐常备\n复制 ₤T')).assertTrue();
      c.confirmCopyPart(ShareCopyPart.TITLE);
      expect((c.copy as ShareCopyState).edited).assertFalse();
      expect((c.copy as ShareCopyState).isChecked(ShareCopyPart.TITLE)).assertFalse();
      expect(c.currentText().startsWith('券后 ¥46.78')).assertTrue();
    });

    it('c04_editing_blocks_ticks_and_actions_and_cancel_restores', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      const before: string = c.currentText();
      c.beginEdit();
      expect(c.actionsEnabled()).assertFalse();
      expect(c.handoff() === null).assertTrue();
      expect(c.toggleCopyPart(ShareCopyPart.TITLE)).assertEqual(ShareToggle.IGNORED);
      c.updateDraft('不保存的输入');
      c.cancelEdit();
      expect(c.currentText()).assertEqual(before);
      expect((c.copy as ShareCopyState).edited).assertFalse();
      expect(c.actionsEnabled()).assertTrue();
    });

    it('c05_saving_an_unchanged_body_is_not_an_edit', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.beginEdit();
      c.finishEdit();
      expect((c.copy as ShareCopyState).edited).assertFalse();
      expect(c.toggleCopyPart(ShareCopyPart.TITLE)).assertEqual(ShareToggle.APPLIED);
    });

    // ---------------------------------------------------------------- 交接载荷（F6）
    it('h01_handoff_images_in_tick_order_and_text_is_current_copy', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.toggleImage(1);
      c.toggleImage(0);
      c.beginEdit();
      c.updateDraft('早餐常备');
      c.finishEdit();
      const p: ShareHandoffPayload = c.handoff() as ShareHandoffPayload;
      expect(p.images.join(',')).assertEqual('1,0');
      expect(p.textOnly).assertFalse();
      expect(p.text).assertEqual(c.currentText());
      expect(p.text.startsWith('早餐常备\n')).assertTrue();
    });

    it('h02_no_image_selected_hands_off_text_only', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      const p: ShareHandoffPayload = c.handoff() as ShareHandoffPayload;
      expect(p.textOnly).assertTrue();
      expect(p.images.length).assertEqual(0);
      expect(p.text.length > 0).assertTrue();
    });

    it('h03_building_the_payload_and_a_cancelled_panel_change_nothing', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.toggleImage(1);
      const changes: number = rig.changes;
      const sent: number = rig.port.requests.length;
      c.handoff();
      const again: ShareHandoffPayload = c.handoff() as ShareHandoffPayload;
      expect(again.images.join(',')).assertEqual('1');
      again.images.push(0);
      expect(c.selection.ordered().join(',')).assertEqual('1');
      expect(rig.changes).assertEqual(changes);
      expect(rig.port.requests.length).assertEqual(sent);
      expect(c.snapshot.phase).assertEqual(SharePhase.CONTENT);
    });

    // ---------------------------------------------------------------- 回包解析与图片格式
    it('m01_parse_keeps_only_returned_parts_and_known_defaults', 0, () => {
      const m: ShareMaterials = ShareMaterials.parse(dataOf(materialsJson('000000000001', true))) as ShareMaterials;
      expect(m.parts.has(ShareCopyPart.LINK_LINE)).assertFalse();
      expect(m.includeDefault.indexOf('unknown_part')).assertEqual(-1);
      expect(m.materialUrls().join(',')).assertEqual(
        'https://img.example.test/poster.png,https://img.example.test/1.png,https://img.example.test/2.png');
      expect(m.isPoster(0)).assertTrue();
      expect(m.tokenText()).assertEqual('₤T000000000001₤');
      expect(m.hasCoupon()).assertTrue();
    });

    it('m02_parse_rejects_missing_required_fields', 0, () => {
      const data: Record<string, Object> = dataOf(materialsJson('000000000001'));
      data['link_id'] = '';
      expect(ShareMaterials.parse(data) === null).assertTrue();
      const noCopy: Record<string, Object> = dataOf(materialsJson('000000000001'));
      noCopy['copy'] = 'x';
      expect(ShareMaterials.parse(noCopy) === null).assertTrue();
    });

    it('m03_bad_success_payload_becomes_a_retryable_error', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = rig.controller();
      c.start();
      rig.port.answer(0, ok('{"link_id":"x"}'));
      await flush();
      expect(c.snapshot.phase).assertEqual(SharePhase.ERROR);
      expect(c.snapshot.errorKind).assertEqual(ShareErrorKind.RETRY);
    });

    it('m04_image_kind_from_magic_bytes', 0, () => {
      expect(ShareImageKind.extOf(new Uint8Array(png()))).assertEqual('png');
      expect(ShareImageKind.extOf(new Uint8Array([0xFF, 0xD8, 0xFF, 0xE0]))).assertEqual('jpg');
      expect(ShareImageKind.extOf(new Uint8Array([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])))
        .assertEqual('webp');
      expect(ShareImageKind.extOf(new Uint8Array([0x3C, 0x68, 0x74, 0x6D]))).assertEqual('');
    });

    // ---------------------------------------------------------------- 素材图（同一份字节）
    it('i01_loader_stores_each_image_once_and_retries_only_the_failed_one', 0, async () => {
      const port: FakeImagePort = new FakeImagePort();
      const loader: ShareImageLoader = new ShareImageLoader(['u1', 'u2'], port);
      loader.loadAll();
      expect(loader.status(0)).assertEqual(ShareImageStatus.LOADING);
      port.answer(0, png());
      port.answer(1, null);
      await flush();
      expect(loader.status(0)).assertEqual(ShareImageStatus.READY);
      expect(loader.path(0)).assertEqual('/cache/share/0.png');
      expect(loader.ext(0)).assertEqual('png');
      expect(loader.status(1)).assertEqual(ShareImageStatus.FAILED);
      expect(loader.allReady([0, 1])).assertFalse();
      expect(loader.retry(0)).assertFalse();
      expect(loader.retry(1)).assertTrue();
      port.answer(2, png());
      await flush();
      expect(loader.allReady([1, 0])).assertTrue();
      expect(port.fetched.join(',')).assertEqual('u1,u2,u2');
    });

    // ---------------------------------------------------------------- 预览顶栏（第 3 轮 H2）
    it('v01_viewer_top_inset_has_a_floor_when_the_avoid_area_reads_zero', 0, () => {
      expect(ShareViewerLayout.MIN_TOP_INSET >= 48).assertTrue();
      expect(ShareViewerLayout.topInset(0, 0)).assertEqual(ShareViewerLayout.MIN_TOP_INSET);
      expect(ShareViewerLayout.topInset(Number.NaN, -10)).assertEqual(ShareViewerLayout.MIN_TOP_INSET);
      expect(ShareViewerLayout.topInset(39, 0)).assertEqual(ShareViewerLayout.MIN_TOP_INSET);
      expect(ShareViewerLayout.topInset(0, 39)).assertEqual(ShareViewerLayout.MIN_TOP_INSET);
      expect(ShareViewerLayout.topInset(60, 0)).assertEqual(60);
      expect(ShareViewerLayout.topInset(0, 72)).assertEqual(72);
    });

    it('v02_viewer_badge_slot_always_resolves_a_current_image_when_there_are_images', 0, () => {
      expect(ShareViewerLayout.currentIndex(2, 1)).assertEqual(1);
      expect(ShareViewerLayout.currentIndex(2, 5)).assertEqual(1);
      expect(ShareViewerLayout.currentIndex(2, -1)).assertEqual(0);
      expect(ShareViewerLayout.currentIndex(2, Number.NaN)).assertEqual(0);
      expect(ShareViewerLayout.currentIndex(0, 0)).assertEqual(-1);
    });

    it('v03_viewer_badge_shows_the_order_when_selected_and_an_empty_ring_otherwise', 0, () => {
      expect(ShareViewerLayout.badgeText(true, 1)).assertEqual('1');
      expect(ShareViewerLayout.badgeFilled(true, 1)).assertTrue();
      expect(ShareViewerLayout.badgeText(true, 2)).assertEqual('2');
      expect(ShareViewerLayout.badgeText(false, 0)).assertEqual('');
      expect(ShareViewerLayout.badgeFilled(false, 0)).assertFalse();
      expect(ShareViewerLayout.badgeFilled(true, 0)).assertFalse();
      expect(ShareViewerLayout.badgeFilled(false, 3)).assertFalse();
    });

    it('v04_viewer_badge_follows_the_controller_preview_toggle', 0, async () => {
      const rig: Rig = new Rig();
      const c: ProductShareController = await opened(rig);
      c.toggleImage(1);
      c.openPreview(1);
      const i: number = ShareViewerLayout.currentIndex(c.selection.total, c.previewIndex);
      expect(i).assertEqual(1);
      expect(ShareViewerLayout.badgeText(c.selection.isSelected(i), c.selection.orderOf(i))).assertEqual('1');
      c.togglePreviewImage();
      expect(ShareViewerLayout.badgeText(c.selection.isSelected(i), c.selection.orderOf(i))).assertEqual('');
      expect(ShareViewerLayout.badgeFilled(c.selection.isSelected(i), c.selection.orderOf(i))).assertFalse();
    });

    it('i02_loader_ignores_bytes_after_dispose', 0, async () => {
      const port: FakeImagePort = new FakeImagePort();
      const loader: ShareImageLoader = new ShareImageLoader(['u1'], port);
      loader.loadAll();
      loader.dispose();
      port.answer(0, png());
      await flush();
      expect(port.stored.length).assertEqual(0);
      expect(loader.status(0)).assertEqual(ShareImageStatus.LOADING);
    });
  });
}
