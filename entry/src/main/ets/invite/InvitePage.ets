import {
  InviteBackfill, InviteCodeExtractor, InviteField, InviteLinkDecision, InviteOptions, InviteRoutes, MeLevel, RouteDestination
} from 'core';
import {
  CouliAnnounce, CouliButton, CouliButtonVariant, CouliColors, CouliDialog, CouliDialogOptions,
  CouliLayout, CouliPasteButton, CouliSpacing, CouliTextField, CouliTextModifier, CouliToast,
  CouliTypography
} from 'designsystem';
import { AppClipboard } from '../clipboard/AppClipboard';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppMe } from '../me/AppMe';
import { AppMeTexts } from '../me/AppMeTexts';
import { AppNetwork } from '../network/AppNetwork';
import { AppRouting } from '../routing/AppRouting';
import { AppPendingInvite, InvitePass } from './AppPendingInvite';

@ComponentV2
export struct InvitePage {
  @Param param: Object = new RouteDestination(InviteRoutes.BACKFILL);
  @Local private value: string = '';
  @Local private message: string = '';
  @Local private login: boolean = false;
  @Local private loading: boolean = true;
  @Local private sending: boolean = false;
  @Local private eligible: boolean = false;
  @Local private allowed: boolean = false;
  @Local private reading: boolean = false;
  @Local private hint: string = '';
  private readonly texts: AppMeTexts = new AppMeTexts();
  private controller: InviteBackfill | null = null;
  private pass: InvitePass | null = null;
  private visible: boolean = false;
  private guestCode: string | null = null;
  /** 链接带来、还没判定去向的邀请码；判定一次后清空，之后按普通补填页处理。 */
  private linkCode: string | null = null;
  private serial: number = 0;
  private closeConfirm: (() => void) | null = null;

  aboutToAppear(): void {
    const source = this.param instanceof RouteDestination ? (this.param as RouteDestination).params['source'] : undefined;
    this.login = source === 'login';
    const link = this.param instanceof RouteDestination && (this.param as RouteDestination).route === InviteRoutes.LINK
      ? (this.param as RouteDestination).params['code'] : undefined;
    const code = typeof link === 'string' ? InviteField.normalize(link) : '';
    if (link !== undefined && !InviteField.isValidCode(code)) {
      this.loading = false;
      this.message = this.t('error.30401');
      return;
    }
    if (code && AppMe.level() === MeLevel.GUEST) {
      this.guestCode = code;
      return;
    }
    const control = new InviteBackfill(AppMe.shared.deps(), (): number => AppNetwork.client?.serverNow() ?? NaN);
    this.controller = control;
    if (code) {
      this.linkCode = code;
      control.edit(code);
    } else {
      this.pass = AppPendingInvite.take(AppNetwork.client?.sessionGenerationId() ?? -1);
    }
    if (this.login) {
      const days = InviteOptions.parse(AppClientCore.shared.config?.value('invite') ?? null).backfillDays;
      this.hint = days === null ? this.t('backfill.optional') :
        this.t('invite.post_login.optional_hint').replace('{backfill_days}', String(days));
    }
    if (this.pass?.code) {
      control.edit(this.pass.code);
      AppPendingInvite.shared.clear();
    }
    control.onChange = (): void => this.renderState(control);
    control.onBound = (): void => {
      if (this.visible && control.active) {
        CouliToast.show(this.getUIContext(), this.t('invite.bound_toast'));
        this.pop();
      }
      AppMe.shared.tab().autoLoad();
    };
  }

  private t(key: string): string {
    return this.texts.text(key);
  }

  private renderState(control: InviteBackfill): void {
    if (this.controller !== control || this.leaveLink(control)) {
      return;
    }
    this.value = control.value;
    this.eligible = control.eligible;
    this.loading = control.loading;
    this.sending = control.sending;
    this.allowed = control.canSubmit;
    const message = control.error ? this.t(control.error) : '';
    if (this.visible && message && message !== this.message) {
      CouliAnnounce.say(this.getUIContext(), message);
    }
    this.message = message;
    if (!control.active) {
      this.dismiss();
    }
  }

  /** 已登录用户点开邀请链接：不可补填回首页，是自己的码就关掉本页，都不提示（BR-INV-04）。返回 true 表示已离开。 */
  private leaveLink(control: InviteBackfill): boolean {
    const decision = this.visible && this.linkCode !== null ? control.linkDecision(this.linkCode) : null;
    if (decision === null) {
      return false;
    }
    this.linkCode = null;
    if (decision === InviteLinkDecision.HOME) {
      AppRouting.shared.openInApp('Home');
      return true;
    }
    if (decision === InviteLinkDecision.DROP) {
      this.pop();
      return true;
    }
    return false;
  }

  private async refresh(): Promise<void> {
    const control = this.controller;
    if (this.guestCode !== null && AppMe.level() === MeLevel.GUEST) {
      const value = this.guestCode;
      this.guestCode = null;
      if (AppPendingInvite.shared.set(value)) {
        this.pop();
        AppRouting.shared.openInApp('Login');
        return;
      }
    }
    if (control === null && this.message) {
      return;
    }
    if (control === null || !control.active) {
      this.loading = false;
      this.eligible = false;
      this.message = this.t('backfill.unavailable');
      return;
    }
    if (control.done || control.sending) {
      this.renderState(control);
      if (control.done) {
        this.pop();
      }
      return;
    }
    const seq = ++this.serial;
    const available = await control.load();
    if (!this.visible || seq !== this.serial || !available || !control.active) {
      return;
    }
    const failed = this.pass?.failed ?? null;
    if (failed !== null && !this.message) {
      const reason = this.t('error.' + String(failed)) || this.t('backfill.failed');
      this.message = this.t('invite.auto_bind_failed').replace('{reason}', reason);
    }
  }

  private pop(): void {
    if (this.visible) {
      this.queryNavigationInfo()?.pathStack.pop();
    }
  }

  private dismiss(): void {
    const close = this.closeConfirm;
    this.closeConfirm = null;
    if (close !== null) {
      close();
    }
  }

  private hidden(): void {
    this.visible = false;
    this.serial++;
    this.reading = false;
    this.dismiss();
  }

  private leave(): void {
    this.hidden();
    const control = this.controller;
    this.controller = null;
    control?.leave();
    this.value = '';
    this.pass?.finish();
    this.guestCode = null;
    this.linkCode = null;
    this.pass = null;
  }

  private async paste(success: boolean): Promise<void> {
    const control = this.controller;
    if (!success || !this.visible || !control?.eligible || this.sending || this.reading) {
      return;
    }
    const seq = this.serial;
    const before = control.value;
    this.reading = true;
    try {
      const raw = await AppClipboard.shared.readAfterPasteButton(success);
      if (seq !== this.serial || !this.visible || !control.eligible || before !== control.value) {
        return;
      }
      const found = raw === null ? null : InviteCodeExtractor.extract(raw);
      if (found === null) {
        this.message = this.t('backfill.paste_failed');
      } else {
        control.edit(found);
      }
    } finally {
      if (seq === this.serial) {
        this.reading = false;
      }
    }
  }

  private confirm(): void {
    const control = this.controller;
    if (!this.visible || control === null || this.reading || this.closeConfirm !== null) {
      return;
    }
    const input = this.value;
    const code = InviteField.normalize(input);
    if (!control.canSubmit || !InviteField.isValidCode(code)) {
      control.submit(input);
      return;
    }
    const seq = this.serial;
    const options = new CouliDialogOptions();
    options.title = this.t('backfill.review');
    options.message = this.t('backfill.note').replace('{code}', code);
    options.primaryText = this.t('backfill.confirm');
    options.secondaryText = this.t('backfill.cancel');
    options.returnFocusId = 'invite_confirm';
    options.dismissOnMask = false;
    options.backDismisses = true;
    options.onPrimary = (): void => {
      this.closeConfirm = null;
      if (this.visible && seq === this.serial && this.controller === control && control.active) {
        control.submit(input);
      }
    };
    options.onSecondary = (): void => {
      this.closeConfirm = null;
    };
    options.onDismissed = (): void => {
      this.closeConfirm = null;
    };
    this.closeConfirm = CouliDialog.open(this.getUIContext(), options);
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: CouliSpacing.space4 }) {
          if (this.loading) {
            LoadingProgress()
              .width(CouliSpacing.space8)
              .height(CouliSpacing.space8)
              .accessibilityText(this.t('me.loading'))
          }
          if (this.message) {
            Text(this.message)
              .id('invite_feedback')
              .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.statusErrorText))
          }
          if (!this.loading && this.eligible) {
            Row({ space: CouliSpacing.space2 }) {
              Column() {
                CouliTextField({
                  fieldId: 'invite_code', text: this.value, placeholder: this.t('invite.backfill.placeholder'),
                  accessibilityName: this.t('me.backfill'), clearable: true, maxLength: 64,
                  onChange: (value: string) => this.controller?.edit(value)
                })
              }
              .layoutWeight(1)
              .enabled(!this.sending && !this.reading)
              CouliPasteButton({ buttonId: 'invite_paste', disabled: this.reading || this.sending,
                onResult: (ok: boolean) => this.paste(ok) })
            }
            .width('100%')
            if (this.login) {
              Text(this.hint)
                .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
            }
            CouliButton({
              text: this.t('backfill.confirm'), buttonId: 'invite_confirm', fullWidth: true,
              loading: this.sending, disabled: !this.allowed || this.reading, onTap: () => this.confirm()
            })
          } else if (!this.loading && this.controller?.active) {
            CouliButton({ text: this.t('backfill.retry'), buttonId: 'invite_retry', fullWidth: true,
              onTap: () => this.refresh() })
          }
          if (this.login) {
            CouliButton({ text: this.t('invite.post_login.skip'), buttonId: 'invite_skip', fullWidth: true,
              disabled: this.sending, variant: CouliButtonVariant.TEXT, onTap: () => this.pop() })
          }
        }
        .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(CouliSpacing.space4)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
    }
    .title(this.t(this.login ? 'invite.post_login.title' : 'me.backfill'))
    .backgroundColor(CouliColors.backgroundCanvas)
    .onShown(() => {
      this.visible = true;
      this.refresh();
    })
    .onHidden(() => this.hidden())
    .onWillDisappear(() => this.leave())
  }
}
