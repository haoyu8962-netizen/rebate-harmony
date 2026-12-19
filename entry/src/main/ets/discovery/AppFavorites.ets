import {
  ApiClient, ApiClientSearchPort, FavoriteEditor, GuardDecisionKind, MeLevel, MeSessionAware, ProductRef,
  RetryAfterGate
} from 'core';
import { ProductPageConfig } from 'product';
import { AppHome } from '../home/AppHome';
import { AppLogin } from '../login/AppLogin';
import { AppMe } from '../me/AppMe';
import { AppNetwork } from '../network/AppNetwork';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { AppUpdate } from '../update/AppUpdate';
import { SearchDraftTexts } from '../search/SearchDraftTexts';

const ADD: string = 'favorite_add';

/** 同一会话里的详情、收藏夹、分享选品共用一个写入结果。退出、换号与撤回时清空。 */
export class AppFavorites implements MeSessionAware {
  private static instance: AppFavorites | null = null;
  private readonly client: ApiClient;
  private readonly scope: string;
  private readonly cycle: number;
  readonly editor: FavoriteEditor;

  private constructor(client: ApiClient, scope: string) {
    this.client = client;
    this.scope = scope;
    this.cycle = AppPrivacy.shared.consentCycle();
    const gate = new RetryAfterGate(Date.now, (): string => AppMe.scopeKey());
    this.editor = new FavoriteEditor(new ApiClientSearchPort(client), (): boolean => this.current(), gate,
      (): void => AppUpdate.shared.onServerForced());
    AppMe.shared.session.add(this);
  }

  static enabled(): boolean {
    return AppMe.routeAvailable('Favorites') && !AppUpdate.shared.belowMin;
  }

  static editorForSession(): FavoriteEditor | null {
    const client = AppNetwork.client;
    const scope = AppMe.scopeKey();
    if (!client || !scope || !AppFavorites.enabled() || AppMe.level() !== MeLevel.MEMBER || !AppMe.sessionFull()
      || !AppNetwork.sessionIdentity().known || !client.sessionAccount()) {
      return null;
    }
    const previous = AppFavorites.instance;
    if (previous?.current()) {
      return previous.editor;
    }
    previous?.resetForSession();
    const created = new AppFavorites(client, scope);
    AppFavorites.instance = created;
    return created.editor;
  }

  private current(): boolean {
    return this.client === AppNetwork.client && this.scope === AppMe.scopeKey()
      && this.cycle === AppPrivacy.shared.consentCycle() && AppMe.level() === MeLevel.MEMBER
      && AppNetwork.sessionIdentity().known && AppMe.sessionFull() && AppFavorites.enabled();
  }

  resetForSession(): void {
    if (AppFavorites.instance === this) {
      AppFavorites.instance = null;
    }
    AppMe.shared.session.remove(this);
    this.editor.leave();
  }

  /** 基本模式时先走现有隐私闸门；登记内容只有平台和商品引用。 */
  static loginToAdd(ref: ProductRef): boolean {
    const router = AppRouting.shared.router;
    const fields: Record<string, Object> = {};
    fields['platform'] = ref.platform;
    fields['product_key'] = ref.key;
    if (!AppFavorites.enabled() || !ref.valid || !router.registerAction(ADD, fields)) {
      return false;
    }
    if (AppMe.level() === MeLevel.BASIC) {
      AppPrivacy.favoriteDecision = (consent: boolean): void => {
        if (consent && AppFavorites.matches(ref) && AppFavorites.enabled()) {
          if (!AppRouting.shared.navigator.contains('ProductDetail')) {
            AppRouting.shared.openInApp('ProductDetail', fields);
          }
          if (AppMe.level() === MeLevel.GUEST) {
            AppFavorites.openLogin(ref);
          }
        } else if (AppFavorites.matches(ref)) {
          router.clearAction(ADD);
        }
      };
      AppRouting.shared.navigator.requestConsent();
      return true;
    }
    return AppFavorites.openLogin(ref);
  }

  private static openLogin(ref: ProductRef): boolean {
    if (AppRouting.shared.openInApp('Login').kind === GuardDecisionKind.OPEN) {
      return true;
    }
    AppFavorites.cancel(ref);
    return false;
  }

  static matches(ref: ProductRef): boolean {
    const action = AppRouting.shared.router.pendingAction(ADD);
    return action !== null && ref.matches(action);
  }

  static cancel(ref: ProductRef): void {
    if (AppFavorites.matches(ref)) {
      AppRouting.shared.router.clearAction(ADD);
    }
  }

  static toast(key: string): void {
    AppMe.shared.toast(SearchDraftTexts.text(key));
  }
}

/** 按渲染时的身份绑定按钮。收藏待办只在本商品回到前台、登录完成且守卫释放后取走一次。 */
export class DetailFavorites {
  private readonly config: ProductPageConfig;
  private readonly ref: ProductRef;
  private editor: FavoriteEditor | null = null;
  private offEditor: (() => void) | null = null;
  private readonly off: (() => void)[] = [];
  private shown: boolean = false;
  private left: boolean = false;
  private scope: string = '';
  private cardScope: string;
  private product: Record<string, Object> | null = null;
  private waiting: boolean = false;
  private afterLogin: number = -1;
  private pendingSync: boolean = false;

  constructor(config: ProductPageConfig) {
    this.config = config;
    this.ref = new ProductRef(config.platform, config.productKey);
    this.cardScope = AppMe.scopeKey();
    this.waiting = AppFavorites.matches(this.ref);
    const previous = config.onProduct;
    config.onProduct = (product: Record<string, Object>): void => {
      previous(product);
      if (product !== this.product) {
        this.product = product;
      }
      this.sync();
    };
    config.favorite.onTap = (revision: number): void => this.tap(revision);
    this.off.push(AppHome.shared.onSync((): void => this.sync()));
    const login = AppLogin.shared.loginService();
    if (login !== null) {
      this.off.push(login.onLoginCompleted((generation: number): void => {
        if (this.waiting && AppFavorites.matches(this.ref)) {
          this.afterLogin = generation;
        }
      }));
      this.off.push(login.onHoldReleased((): void => this.sync()));
    }
  }

  visible(value: boolean): void {
    this.shown = value;
    if (value) {
      if (this.waiting && AppMe.level() === MeLevel.GUEST && !AppRouting.shared.navigator.contains('Login')
        && AppPrivacy.favoriteDecision === null) {
        AppFavorites.cancel(this.ref);
        this.waiting = false;
      }
      this.sync();
    }
  }

  private sync(): void {
    if (this.left || this.pendingSync) {
      return;
    }
    this.pendingSync = true;
    try {
      this.update();
    } finally {
      this.pendingSync = false;
    }
  }

  private update(): void {
    const ui = this.config.favorite;
    const card = this.product;
    const scope = AppMe.scopeKey();
    const editor = AppFavorites.editorForSession();
    if (editor !== this.editor) {
      this.offEditor?.();
      this.editor = editor;
      this.offEditor = editor?.subscribe((): void => this.sync()) ?? null;
    }
    const baseline = this.cardScope === scope && card !== null && card['favorited'] === true;
    const selected = editor !== null && editor.state(this.ref, baseline);
    const visible = card !== null && this.ref.matches(card) && AppFavorites.enabled() && AppMe.sessionFull();
    const blocked = editor !== null ? editor.blocked : AppMe.level() === MeLevel.MEMBER;
    if (this.scope !== scope || selected !== ui.selected || visible !== ui.visible || blocked !== ui.blocked) {
      ui.revision++;
    }
    this.scope = scope;
    ui.visible = visible;
    ui.selected = selected;
    ui.blocked = blocked;
    if (!this.shown || !visible || blocked || !editor || !this.waiting || !AppFavorites.matches(this.ref)
      || AppRouting.shared.router.pendingHold() || AppRouting.shared.navigator.contains('Login')) {
      return;
    }
    this.waiting = false;
    AppFavorites.cancel(this.ref);
    if (!selected && this.afterLogin === AppNetwork.client?.sessionGenerationId()) {
      this.write(editor, true, scope);
    }
  }

  private tap(revision: number): void {
    const ui = this.config.favorite;
    if (!this.shown || this.left || !ui.visible || ui.blocked || this.scope !== AppMe.scopeKey()
      || revision !== ui.revision || this.config.controller.snapshot.product !== this.product) {
      return;
    }
    if (AppMe.level() !== MeLevel.MEMBER) {
      this.waiting = true;
      this.afterLogin = -1;
      if (!AppFavorites.loginToAdd(this.ref)) {
        this.waiting = false;
        AppFavorites.toast('favorite.login_failed');
      }
      return;
    }
    const editor = this.editor;
    if (editor && editor === AppFavorites.editorForSession()) {
      this.write(editor, !ui.selected, this.scope);
    }
  }

  private async write(editor: FavoriteEditor, add: boolean, scope: string): Promise<void> {
    const permit = (): boolean => this.shown && !this.left && AppMe.scopeKey() === scope && this.editor === editor
      && this.config.controller.snapshot.product === this.product && !this.config.controller.isLeft;
    const task = editor.set(this.ref, add, permit);
    this.sync();
    const error = await task;
    if (permit()) {
      this.sync();
      AppFavorites.toast(error || (add ? 'favorite.added' : 'favorite.removed'));
    }
  }

  leave(): void {
    this.left = true;
    if (this.waiting && AppPrivacy.favoriteDecision === null) {
      AppFavorites.cancel(this.ref);
    }
    this.offEditor?.();
    for (const off of this.off) {
      off();
    }
    this.editor = null;
    this.product = null;
  }
}
