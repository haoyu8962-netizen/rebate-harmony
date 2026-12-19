import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { systemShare } from '@kit.ShareKit';
import {
  ApiClient, ApiClientSearchPort, ApiOutcome, ApiRequest, ApiResult, ClipboardController, NativeRouteHosts,
  ProductShareController, RouteAvailability, RouteDestination, SearchApiPort, ShareHandoffPayload, ShareImageFetcher,
  ShareImageKind, ShareImageLoader, ShareImagePort, ShareRequestParams, TransportFailure
} from 'core';
import { CouliToast } from 'designsystem';
import { RouteSpec } from 'generated';
import { ProductShareConfig } from 'product';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { AppClipboard } from '../clipboard/AppClipboard';
import { ReadOnlyCardPresenter } from '../home/AppHome';
import { AppMe } from '../me/AppMe';
import { AppNetwork } from '../network/AppNetwork';
import { AppRouting } from '../routing/AppRouting';
import { NATIVE_ROUTE_HOSTS } from '../routing/NativeRouteHostNames';
import { ShareChoice } from './ShareChoices';
import { ShareDraftTexts, ShareTexts } from './ShareDraftTexts';

const DOMAIN: number = 0x0000;
const TAG: string = 'CouliShare';
/** 路由名（routes.json ProductShare）。 */
export const PRODUCT_SHARE_ROUTE: string = 'ProductShare';
const AUTH_MANAGE_ROUTE: string = 'AuthManage';
/** 本页显示用的素材图缓存（应用缓存目录下，按页面实例分子目录）。 */
const IMAGE_DIR: string = 'share_images';
/** 交给系统分享的临时文件（每次交接前清空重写，文件名按分享顺序 1、2…）。 */
const HANDOFF_DIR: string = 'share_handoff';
/** 单张图上限（字节）：超过按加载失败（联盟主图通常在几百 KB 内）。 */
const IMAGE_MAX_BYTES: number = 10 * 1024 * 1024;
const IMAGE_CONNECT_MS: number = 10000;
const IMAGE_TRANSFER_MS: number = 20000;
/** 【分享】连点合并：上一次调起后这段时间内的点击不再调起。 */
const HANDOFF_DEBOUNCE_MS: number = 1000;
/** 批量模式退路里的文案文件名（与图片同一个交接目录）。 */
const HANDOFF_TEXT_FILE: string = 'text.txt';
/** ShareController.show 的「记录类型不支持」（批量模式只认文件类记录）与参数错误：遇到时换下一种组织方式。 */
const SHARE_RECORD_TYPE_UNSUPPORTED: number = 1003702001;
const SHARE_PARAMETER_ERROR: number = 401;

/** 一种交给系统分享面板的组织方式。 */
class ShareAttempt {
  readonly mode: string;
  readonly records: systemShare.SharedRecord[];
  /** 批量模式（多条一起交出）；否则单选模式。 */
  readonly batch: boolean;
  /** 这种方式没带上文案（调起成功后提示用户可另行复制文案）。 */
  readonly textDropped: boolean;

  constructor(mode: string, records: systemShare.SharedRecord[], batch: boolean, textDropped: boolean) {
    this.mode = mode;
    this.records = records;
    this.batch = batch;
    this.textDropped = textDropped;
  }
}

/** 网络组合之前一律当网络失败（不发请求）；之后每次现取 ApiClient（同 AppSearch 的 CurrentClientPort）。 */
class ShareClientPort implements SearchApiPort {
  request(request: ApiRequest): Promise<ApiResult> {
    const client: ApiClient | null = AppNetwork.client;
    if (client === null) {
      return Promise.resolve(new ApiResult(ApiOutcome.NETWORK_ERROR, -1, '', {}, '', 0, TransportFailure.DISCONNECT, null,
        null, null));
    }
    return new ApiClientSearchPort(client).request(request);
  }

  cancelOwned(owner: () => boolean): number {
    const client: ApiClient | null = AppNetwork.client;
    return client === null ? 0 : client.cancelOwned(owner);
  }
}

/**
 * 生产取图：RCP GET（只认 https，200 且有 body，不超过上限）。不带任何凭据与 Cookie（图片地址是联盟商品接口原样给的公开地址）。
 */
export class RcpShareImageFetcher implements ShareImageFetcher {
  private session: rcp.Session | null = null;

  fetch(url: string): Promise<ArrayBuffer | null> {
    if (!/^https:\/\//i.test(url)) {
      return Promise.resolve<ArrayBuffer | null>(null);
    }
    try {
      if (this.session === null) {
        const timeout: rcp.Timeout = {
          connectMs: IMAGE_CONNECT_MS,
          transferMs: IMAGE_TRANSFER_MS
        };
        const transfer: rcp.TransferConfiguration = {
          timeout: timeout
        };
        const configuration: rcp.Configuration = {
          transfer: transfer
        };
        const sessionConfig: rcp.SessionConfiguration = {
          requestConfiguration: configuration
        };
        this.session = rcp.createSession(sessionConfig);
      }
      return this.session.get(url).then((response: rcp.Response): ArrayBuffer | null => {
        const body: ArrayBuffer | undefined = response.body;
        if (response.statusCode !== 200 || body === undefined || body.byteLength === 0 || body.byteLength > IMAGE_MAX_BYTES) {
          return null;
        }
        return body;
      }, (_e: BusinessError): ArrayBuffer | null => null);
    } catch (e) {
      return Promise.resolve<ArrayBuffer | null>(null);
    }
  }

  close(): void {
    try {
      this.session?.close();
    } catch (e) {
      // 关闭失败不影响页面离开。
    }
    this.session = null;
  }
}

/** 取图 + 写进本页的图片缓存目录（ShareImageLoader 的端口）。 */
class FileShareImagePort implements ShareImagePort {
  private readonly fetcher: ShareImageFetcher;
  private readonly dir: string;

  constructor(fetcher: ShareImageFetcher, dir: string) {
    this.fetcher = fetcher;
    this.dir = dir;
  }

  fetch(url: string): Promise<ArrayBuffer | null> {
    return this.fetcher.fetch(url);
  }

  store(index: number, bytes: ArrayBuffer, ext: string): string | null {
    try {
      ShareFiles.ensureDir(this.dir);
      const path: string = this.dir + '/' + index + '.' + ext;
      ShareFiles.write(path, bytes);
      return path;
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'share image store failed %{public}d', (e as BusinessError).code);
      return null;
    }
  }
}

/** 文件小工具（fileIo 同步接口，API 20 以内）。 */
class ShareFiles {
  static exists(path: string): boolean {
    try {
      return fileIo.accessSync(path);
    } catch (e) {
      return false;
    }
  }

  static ensureDir(dir: string): void {
    if (!ShareFiles.exists(dir)) {
      fileIo.mkdirSync(dir, true);
    }
  }

  static removeDir(dir: string): void {
    try {
      if (ShareFiles.exists(dir)) {
        fileIo.rmdirSync(dir);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, '%{public}s', 'share cache cleanup failed');
    }
  }

  static writeText(path: string, text: string): void {
    const file: fileIo.File = fileIo.openSync(path,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
    try {
      fileIo.writeSync(file.fd, text);
    } finally {
      fileIo.closeSync(file);
    }
  }

  static write(path: string, bytes: ArrayBuffer): void {
    const file: fileIo.File = fileIo.openSync(path,
      fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
    try {
      fileIo.writeSync(file.fd, bytes);
    } finally {
      fileIo.closeSync(file);
    }
  }
}

/** 从详情交给分享页的进程内种子（一次性，按 product_key 认领）：item_ref（路由契约里 ProductShare 没有这个参数）与商品卡（商品摘要）。 */
class ShareSeed {
  readonly scope: string = AppMe.scopeKey();
  readonly productKey: string;
  readonly itemRef: string | null;
  readonly card: Record<string, Object>;

  constructor(productKey: string, itemRef: string | null, card: Record<string, Object>) {
    this.productKey = productKey;
    this.itemRef = itemRef;
    this.card = card;
  }
}

function stringParam(param: Object, name: string): string | null {
  if (param instanceof RouteDestination) {
    const value: Object | undefined = (param as RouteDestination).params[name];
    return typeof value === 'string' ? value as string : null;
  }
  return null;
}

/** 一个分享页实例的组合结果（控制器 + 页面配置 + 本页图片目录）。 */
export class SharePageBinding {
  readonly controller: ProductShareController;
  readonly config: ProductShareConfig;
  readonly imageDir: string;
  /** 用户点过【去授权】、还没回到本页：回到本页时按新键重新生成（30101 / 30111 授权后重新请求）。 */
  authorizing: boolean = false;
  private readonly fetchers: RcpShareImageFetcher[] = [];
  private readonly loaders: ShareImageLoader[] = [];

  constructor(controller: ProductShareController, config: ProductShareConfig, imageDir: string) {
    this.controller = controller;
    this.config = config;
    this.imageDir = imageDir;
  }

  track(fetcher: RcpShareImageFetcher, loader: ShareImageLoader): void {
    this.fetchers.push(fetcher);
    this.loaders.push(loader);
  }

  /** 页面出栈：作废取图（之后到达的字节不再落盘），关掉取图会话。 */
  closeImages(): void {
    for (const l of this.loaders) {
      l.dispose();
    }
    for (const f of this.fetchers) {
      f.close();
    }
    this.loaders.splice(0, this.loaders.length);
    this.fetchers.splice(0, this.fetchers.length);
  }
}

/**
 * App 侧的分享页组合（APP-13s / HM-10s）：
 * - 路由可用性（F1）：【分享赚】只在本构建的 Router 能打开 ProductShare 时出现（与 Router 同一查表：NativeRouteHosts + BuildVariant.routeSpec）；
 * - 进页生成（F2）：页面实例一个控制器（core ProductShareController），幂等键用系统 UUID，归属按当前会话的作用域键（换账号即变）；
 * - 素材图（F6）：本页取一次字节写进缓存目录，网格与预览显示这份文件，交接时复制同一份文件；
 * - 系统分享（F6）：@kit.ShareKit systemShare.SharedData（图片记录按分享顺序 + 文本记录）+ ShareController.show；取消、关闭面板不改页面、
 *   不提示；不把「已交接」当成「已送达」；打开面板前不自动复制文案。
 */
export class AppShare {
  static readonly shared: AppShare = new AppShare();
  private readonly texts: ShareTexts = new ShareTexts();
  private seed: ShareSeed | null = null;
  private serial: number = 0;
  private livePages: number = 0;
  private lastHandoff: number = 0;

  /** 本构建的 Router 能打开 ProductShare（since 已到、本端有承载者）。Release 与内测包 since 为 null，恒为 false。 */
  available(): boolean {
    const lookup: (name: string) => RouteSpec | undefined =
      new NativeRouteHosts(NATIVE_ROUTE_HOSTS).guard((name: string): RouteSpec | undefined => BuildVariant.routeSpec(name));
    return RouteAvailability.available(lookup(PRODUCT_SHARE_ROUTE), AppRouting.shared.appVersionName)
      && AppMe.shared.session.snapshotFor(AppMe.account())?.['invite_blocked_reason'] !== 'self_minor';
  }

  /** 详情【分享赚】：经 Router 打开 ProductShare(platform, product_key, link_id?)；item_ref 与商品卡走进程内种子。 */
  openFromDetail(product: Record<string, Object>, platform: string, productKey: string, itemRef: string | null): void {
    if (!this.available() || product['rebate_basis'] === 'no_rebate' || product['availability'] === 'off_shelf') {
      return;
    }
    const params: Record<string, Object> = {};
    params['platform'] = platform;
    params['product_key'] = productKey;
    const link: Object | undefined = product['link_id'];
    if (typeof link === 'string' && (link as string).length > 0) {
      params['link_id'] = link as string;
    }
    this.seed = new ShareSeed(productKey, itemRef, product);
    AppRouting.shared.openInApp(PRODUCT_SHARE_ROUTE, params);
  }

  /** 入口只选商品。识别卡的 link_id 可作为来源，收藏只传平台与商品键。 */
  openChoice(choice: ShareChoice): void {
    if (!this.available() || !AppMe.promoRoute('ShareHub')) {
      return;
    }
    const ref: Object | undefined = choice.card['item_ref'];
    this.seed = new ShareSeed(choice.key, !choice.favorite && typeof ref === 'string' ? ref as string : null, choice.card);
    AppRouting.shared.openInApp(PRODUCT_SHARE_ROUTE, choice.params());
  }

  private takeSeed(platform: string, productKey: string): ShareSeed | null {
    const seed: ShareSeed | null = this.seed;
    this.seed = null;
    return seed !== null && seed.productKey === productKey && seed.card['platform'] === platform
      && seed.scope === AppMe.scopeKey() ? seed : null;
  }

  /** 当前会话的作用域键（登录、退出、换账号、撤回同意、切环境都会变）；网络没组合好为空串。 */
  private static identity(): string {
    const client: ApiClient | null = AppNetwork.client;
    return client === null ? '' : ClipboardController.scopeKey(client.captureScope());
  }

  private static newKey(): string {
    try {
      const key: string = util.generateRandomUUID(false);
      if (key.length > 0) {
        return key;
      }
    } catch (e) {
      // 系统接口不可用时退回下面的拼法。
    }
    return 'share-' + Date.now().toString(16) + '-' + Math.floor(Math.random() * 4294967296).toString(16);
  }

  /** 页面实例出现时组合（AppProductSharePage.aboutToAppear）。 */
  bind(param: Object, context: common.Context | null): SharePageBinding {
    const platform: string = stringParam(param, 'platform') ?? '';
    const productKey: string = stringParam(param, 'product_key') ?? '';
    const sourceLink: string | null = stringParam(param, 'link_id');
    const seed: ShareSeed | null = this.takeSeed(platform, productKey);
    const params: ShareRequestParams = new ShareRequestParams(platform, productKey, seed === null ? null : seed.itemRef,
      sourceLink);
    const controller: ProductShareController = new ProductShareController(params, new ShareClientPort(),
      (): string => AppShare.newKey(), (): string => AppShare.identity());
    const config: ProductShareConfig = new ProductShareConfig(controller, this.texts);
    config.summary = seed === null ? null : ReadOnlyCardPresenter.shared.productCard(seed.card);
    config.onOrders = (): void => {
      if (controller.actionsEnabled() && this.available()) {
        const params: Record<string, Object> = {};
        params['scope'] = 'share';
        AppRouting.shared.openInApp('OrderList', params);
      }
    };
    if (this.livePages === 0 && context !== null) {
      // 没有别的分享页在栈里：上次进程或已离开页面留下的图片缓存一并清掉。
      ShareFiles.removeDir(context.cacheDir + '/' + IMAGE_DIR);
    }
    this.livePages++;
    this.serial++;
    const dir: string = context === null ? '' : context.cacheDir + '/' + IMAGE_DIR + '/p' + this.serial + '-' + Date.now();
    const binding: SharePageBinding = new SharePageBinding(controller, config, dir);
    config.makeLoader = (urls: string[]): ShareImageLoader | null => {
      if (context === null) {
        return null;
      }
      const real: RcpShareImageFetcher = new RcpShareImageFetcher();
      const loader: ShareImageLoader = new ShareImageLoader(urls,
        new FileShareImagePort(BuildVariant.shareImageFetcher(context, real), dir));
      binding.track(real, loader);
      return loader;
    };
    config.uriOf = (path: string): string => {
      try {
        return fileUri.getUriFromPath(path);
      } catch (e) {
        return '';
      }
    };
    return binding;
  }

  /** 页面确定出栈：作废控制器、关掉取图会话、删本页图片缓存（交接用的临时文件另放，不受影响）。 */
  unbind(binding: SharePageBinding): void {
    binding.controller.leave();
    binding.closeImages();
    if (binding.imageDir.length > 0) {
      ShareFiles.removeDir(binding.imageDir);
    }
    this.livePages = Math.max(0, this.livePages - 1);
  }

  /** 去授权（30101 / 30111）：打开授权管理；回到本页时按新键重新生成。 */
  authorize(binding: SharePageBinding): void {
    binding.authorizing = true;
    AppRouting.shared.openInApp(AUTH_MANAGE_ROUTE);
  }

  /** 页面重新可见：从授权管理回来时重新生成（新幂等键）。 */
  shown(binding: SharePageBinding): void {
    if (!binding.authorizing) {
      return;
    }
    binding.authorizing = false;
    binding.controller.retry();
  }

  /** 复制（只复制口令 / 链接、复制文案）：经 App 唯一的剪贴板写入口；成功提示「已复制…」。 */
  copy(ui: UIContext, text: string): void {
    if (text.length === 0) {
      return;
    }
    AppClipboard.shared.write(text).then((ok: boolean): void => {
      CouliToast.show(ui, ShareDraftTexts.text(ok ? 'share.copied' : 'share.copy_failed'));
    });
  }

  /**
   * 【分享】：把本页当前显示的同一份图片文件按分享顺序复制成 1.ext、2.ext…（应用缓存目录），连同当前文案交给系统分享面板。
   * 有选图还没加载好时提示稍后再分享、不调起。
   */
  share(context: common.UIAbilityContext | null, ui: UIContext, payload: ShareHandoffPayload,
    loader: ShareImageLoader | null): void {
    const now: number = Date.now();
    if (context === null || now - this.lastHandoff < HANDOFF_DEBOUNCE_MS) {
      return;
    }
    if (!payload.textOnly && (loader === null || !loader.allReady(payload.images))) {
      CouliToast.show(ui, ShareDraftTexts.text('share.images.not_ready'));
      return;
    }
    const images: systemShare.SharedRecord[] = [];
    let textPath: string = '';
    try {
      const dir: string = context.cacheDir + '/' + HANDOFF_DIR;
      ShareFiles.removeDir(dir);
      ShareFiles.ensureDir(dir);
      for (let k: number = 0; k < payload.images.length; k++) {
        const index: number = payload.images[k];
        const ext: string = (loader as ShareImageLoader).ext(index);
        const target: string = dir + '/' + (k + 1) + '.' + ext;
        fileIo.copyFileSync((loader as ShareImageLoader).path(index), target);
        const record: systemShare.SharedRecord = {
          utd: AppShare.utdOf(ext),
          uri: fileUri.getUriFromPath(target)
        };
        images.push(record);
      }
      if (images.length > 0) {
        // 批量模式只收文件类记录时的退路：同一份文案另存成文本文件（排在图片之后）。
        textPath = dir + '/' + HANDOFF_TEXT_FILE;
        ShareFiles.writeText(textPath, payload.text);
      }
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'share handoff files failed %{public}d', (e as BusinessError).code);
      CouliToast.show(ui, ShareDraftTexts.text('share.share_failed'));
      return;
    }
    this.lastHandoff = now;
    this.present(context, ui, AppShare.attempts(images, payload.text, textPath), 0, payload);
  }

  /**
   * 交给系统分享面板的组织方式（第 2 轮 H3）。单选模式（SINGLE，缺省）只把用户在面板里选的一条交出去（第 1 轮设备上只交了第 1 张图）；
   * 多条一起交要用批量模式（BATCH，官方 ShareControllerOptions.selectionMode）。批量模式按 SDK 说明只认文件类记录
   * （1003702001「The batch and multiple selection modes support UDMF.File type records only」），文案能否作为文本记录一起交，SDK 没写死，
   * 所以按顺序试：① 图片（按分享顺序）+ 文本记录；② 图片 + 文本文件记录（同时带 content）；③ 图片 + 文本文件记录；④ 只交图片（提示文案没带上）。
   * 前一种被系统以记录类型不支持 / 参数错误拒绝时才退到下一种；用了哪一种打一行日志（share handoff mode=…）。没有选图：单选模式只交文本。
   */
  private static attempts(images: systemShare.SharedRecord[], text: string, textPath: string): ShareAttempt[] {
    const content: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
      content: text
    };
    if (images.length === 0) {
      return [new ShareAttempt('single_text', [content], false, false)];
    }
    const uri: string = fileUri.getUriFromPath(textPath);
    const fileWithContent: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
      uri: uri,
      content: text
    };
    const fileOnly: systemShare.SharedRecord = {
      utd: uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
      uri: uri
    };
    return [
      new ShareAttempt('batch_text', images.concat([content]), true, false),
      new ShareAttempt('batch_text_file', images.concat([fileWithContent]), true, false),
      new ShareAttempt('batch_text_file_only', images.concat([fileOnly]), true, false),
      new ShareAttempt('batch_images', images.slice(), true, true)
    ];
  }

  private present(context: common.UIAbilityContext, ui: UIContext, attempts: ShareAttempt[], i: number,
    payload: ShareHandoffPayload): void {
    const a: ShareAttempt = attempts[i];
    const next: (code: number) => boolean = (code: number): boolean => {
      if (i + 1 < attempts.length && (code === SHARE_RECORD_TYPE_UNSUPPORTED || code === SHARE_PARAMETER_ERROR)) {
        hilog.warn(DOMAIN, TAG, 'share handoff mode=%{public}s refused %{public}d, next', a.mode, code);
        this.present(context, ui, attempts, i + 1, payload);
        return true;
      }
      return false;
    };
    const failed: (code: number) => void = (code: number): void => {
      hilog.warn(DOMAIN, TAG, 'share panel failed mode=%{public}s %{public}d', a.mode, code);
      this.lastHandoff = 0;
      CouliToast.show(ui, ShareDraftTexts.text('share.share_failed'));
    };
    try {
      const data: systemShare.SharedData = new systemShare.SharedData(a.records[0]);
      for (let k: number = 1; k < a.records.length; k++) {
        data.addRecord(a.records[k]);
      }
      const controller: systemShare.ShareController = new systemShare.ShareController(data);
      controller.on('dismiss', (): void => {
        // 取消或关闭面板：页面不变、不提示（F6 推荐默认）；交接不等于送达。
        hilog.info(DOMAIN, TAG, '%{public}s', 'share panel dismissed');
      });
      const options: systemShare.ShareControllerOptions = {
        previewMode: a.batch ? systemShare.SharePreviewMode.DETAIL : systemShare.SharePreviewMode.DEFAULT,
        selectionMode: a.batch ? systemShare.SelectionMode.BATCH : systemShare.SelectionMode.SINGLE
      };
      hilog.info(DOMAIN, TAG, 'share handoff mode=%{public}s records=%{public}d images=%{public}d text=%{public}d', a.mode,
        a.records.length, payload.images.length, payload.text.length);
      controller.show(context, options).then((): void => {
        if (a.textDropped) {
          CouliToast.show(ui, ShareDraftTexts.text('share.text_not_attached'));
        }
      }).catch((e: BusinessError): void => {
        if (!next(e.code)) {
          failed(e.code);
        }
      });
    } catch (e) {
      const code: number = (e as BusinessError).code;
      if (!next(code)) {
        failed(code);
      }
    }
  }

  /** 扩展名 → UTD（统一类型描述符）。 */
  private static utdOf(ext: string): string {
    switch (ext) {
      case ShareImageKind.PNG:
        return uniformTypeDescriptor.UniformDataType.PNG;
      case ShareImageKind.JPEG:
        return uniformTypeDescriptor.UniformDataType.JPEG;
      case ShareImageKind.GIF:
        return uniformTypeDescriptor.UniformDataType.GIF;
      default:
        try {
          const utd: string = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension('.' + ext);
          return utd.length > 0 ? utd : uniformTypeDescriptor.UniformDataType.IMAGE;
        } catch (e) {
          return uniformTypeDescriptor.UniformDataType.IMAGE;
        }
    }
  }
}
