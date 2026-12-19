import { CashierPhase, CashierTexts, NativeCashier, PayChannel, PayOrder } from 'core';
import {
  CouliButton, CouliButtonVariant, CouliColors, CouliFontWeight, CouliFormat, CouliInteraction, CouliLayout,
  CouliSpacing, CouliTextModifier, CouliTypography
} from 'designsystem';

/** 由本端登记业务直接持有，不注册通用路由。用户明确核对服务端金额后才可调起。 */
@ComponentV2
export struct NativeCashierView {
  @Param @Require controller: NativeCashier;
  @Param @Require onExit: () => void;
  @Local phase: string = CashierPhase.CHOOSE;
  @Local message: string = '';
  @Local order: PayOrder | null = null;
  @Local wechat: boolean = false;
  @Local alipay: boolean = false;
  @Local canCancel: boolean = false;
  @Local canPrepare: boolean = false;

  aboutToAppear(): void {
    this.controller.changed = (): void => this.sync();
    this.controller.show();
    this.sync();
  }

  aboutToDisappear(): void {
    this.controller.changed = (): void => {};
    this.controller.leave();
  }

  private sync(): void {
    this.phase = this.controller.phase;
    this.order = this.controller.order;
    this.message = CashierTexts.text(this.controller.message);
    this.wechat = this.controller.canChoose(PayChannel.WECHAT);
    this.alipay = this.controller.canChoose(PayChannel.ALIPAY);
    this.canCancel = this.controller.canCancel();
    this.canPrepare = this.controller.canRefreshLaunch();
  }

  @Builder
  channel(code: string) {
    CouliButton({
      text: CashierTexts.text('cashier.' + code),
      fullWidth: true, buttonId: 'cashier_' + code, variant: CouliButtonVariant.SECONDARY,
      onTap: () => { this.controller.choose(code); }
    })
  }

  @Builder
  details(order: PayOrder) {
    Column({ space: CouliSpacing.space2 }) {
      Text(CashierTexts.text('cashier.' + order.channel))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      Text(CouliFormat.money(order.amountFen))
        .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
        .id('cashier_amount')
      if (order.refundedFen > 0) {
        Text(CashierTexts.text(order.refundedFen === order.amountFen ? 'cashier.refunded' : 'cashier.partial')
          + ' ' + CouliFormat.money(order.refundedFen))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      }
    }
    .width('100%')
    .accessibilityGroup(true)
  }

  @Builder
  actions() {
    if (this.phase === CashierPhase.CHOOSE || this.phase === CashierPhase.CLOSED) {
      if (this.wechat) {
        this.channel(PayChannel.WECHAT)
      }
      if (this.alipay) {
        this.channel(PayChannel.ALIPAY)
      }
      if (!this.wechat && !this.alipay) {
        Text(CashierTexts.text('cashier.unavailable'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      }
    } else if (this.phase === CashierPhase.REVIEW) {
      CouliButton({ text: CashierTexts.text('cashier.launch'), fullWidth: true, buttonId: 'cashier_launch',
        onTap: () => { this.controller.launch(); } })
    } else if (this.phase === CashierPhase.LAUNCHED) {
      CouliButton({ text: CashierTexts.text('cashier.returned'), fullWidth: true, buttonId: 'cashier_returned',
        onTap: () => { this.controller.returned(); } })
    } else if (this.phase === CashierPhase.PENDING) {
      CouliButton({ text: CashierTexts.text('cashier.refresh'), fullWidth: true, buttonId: 'cashier_check',
        onTap: () => { this.controller.refresh(); } })
      if (this.canPrepare) {
        CouliButton({ text: CashierTexts.text('cashier.prepare'), fullWidth: true, buttonId: 'cashier_renew',
          variant: CouliButtonVariant.SECONDARY, onTap: () => { this.controller.choose(this.controller.channel); } })
      }
    } else if (this.phase === CashierPhase.CREATING || this.phase === CashierPhase.CONFIRMING) {
      LoadingProgress()
        .width(CouliInteraction.minTouchTarget)
        .height(CouliInteraction.minTouchTarget)
        .accessibilityLevel('no')
    }
    if (this.canCancel) {
      CouliButton({ text: CashierTexts.text('cashier.cancel'), fullWidth: true, buttonId: 'cashier_cancel',
        variant: CouliButtonVariant.TEXT, onTap: () => { this.controller.cancel(); } })
    }
    CouliButton({ text: CashierTexts.text(this.phase === CashierPhase.PAID ? 'cashier.done' : 'cashier.back'),
      fullWidth: true, buttonId: 'cashier_exit', variant: CouliButtonVariant.TEXT, onTap: () => this.onExit() })
  }

  build() {
    Scroll() {
      Column({ space: CouliSpacing.space4 }) {
        Text(CashierTexts.text('cashier.' + this.phase))
          .attributeModifier(new CouliTextModifier(CouliTypography.heading, CouliColors.textPrimary, CouliFontWeight.bold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
          .accessibilityLevel('yes')
          .id('cashier_status')
        if (this.order !== null) {
          this.details(this.order as PayOrder)
        }
        if (this.message) {
          Text(this.message)
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
            .id('cashier_message')
        }
        this.actions()
      }
      .width('100%')
      .constraintSize({ maxWidth: CouliLayout.maxContentWidth })
      .padding(CouliSpacing.space4)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(CouliColors.backgroundCanvas)
  }
}
