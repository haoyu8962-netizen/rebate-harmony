import { CodePoints, ProductFeedback } from 'core';
import {
  CouliButton, CouliButtonVariant, CouliColors, CouliFocus, CouliFocusReturn, CouliFontWeight, CouliInteraction,
  CouliRadius, CouliSpacing, CouliTextModifier, CouliToast, CouliTypography
} from 'designsystem';

/** 商品反馈。选项和说明仅存在于本次半屏内。 */
@ComponentV2
export struct ProductFeedbackView {
  @Param @Require controller: ProductFeedback;
  @Param @Require text: (key: string) => string;
  @Local opened: boolean = false;
  @Local reason: string = '';
  @Local note: string = '';
  @Local busy: boolean = false;
  @Local limited: boolean = false;
  @Local message: string = '';
  private generation: number = 0;
  private focusTicket: number = 0;
  private active: boolean = false;

  aboutToAppear(): void {
    this.active = true;
    this.limited = this.controller.limited;
    this.controller.changed = (): void => {
      this.limited = this.controller.limited;
    };
  }

  aboutToDisappear(): void {
    this.active = false;
    CouliFocusReturn.cancel(this.focusTicket);
    this.controller.changed = (): void => {};
    this.close();
  }

  private close(): void {
    this.generation++;
    this.controller.dismiss();
    this.opened = false;
    this.reason = '';
    this.note = '';
    this.message = '';
    this.busy = false;
  }

  private async submit(): Promise<void> {
    if (!this.opened || !this.reason || this.busy || this.limited || !this.controller.visible) {
      return;
    }
    const generation = this.generation;
    this.busy = true;
    const result = await this.controller.submit(this.reason, this.note);
    if (!this.active || !this.opened || this.generation !== generation) {
      return;
    }
    this.busy = false;
    if (result === 'feedback.sent' || !this.controller.visible) {
      this.close();
      CouliToast.show(this.getUIContext(), this.text(result) || this.text('error.50001'));
      return;
    }
    this.message = this.text(result) || this.text('error.50001');
  }

  @Builder
  reasonRow(kind: string) {
    Row({ space: CouliSpacing.space2 }) {
      Radio({ group: 'product_feedback_reason', value: kind })
        .checked(this.reason === kind)
        .enabled(!this.busy)
        .hitTestBehavior(HitTestMode.None)
      Text(this.text('feedback.reason.' + kind))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
        .layoutWeight(1)
    }
    .id('feedback_reason_' + kind)
    .width('100%')
    .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.RADIO)
    .accessibilityChecked(this.reason === kind)
    .accessibilityText(this.text('feedback.reason.' + kind))
    .focusable(true)
    .focusBox(CouliFocus.box)
    .enabled(!this.busy)
    .clickEffect({ level: ClickEffectLevel.LIGHT })
    .onClick(() => {
      if (!this.busy) {
        this.reason = kind;
        this.message = '';
      }
    })
  }

  @Builder
  sheet() {
    Scroll() {
      Column({ space: CouliSpacing.space2 }) {
        Text(this.text('feedback.title'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
          .accessibilityRole(AccessibilityRoleType.TITLE_BAR)
        ForEach(ProductFeedback.reasons, (kind: string) => {
          this.reasonRow(kind)
        }, (kind: string): string => kind)
        Row() {
          Text(this.text('feedback.note.label'))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
            .layoutWeight(1)
          Text(this.text('feedback.note.count').replace('{count}', String(CodePoints.split(this.note).length)))
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        }
        .width('100%')
        TextArea({ text: this.note, placeholder: this.text('feedback.note.placeholder') })
          .id('feedback_note')
          .fontSize(CouliTypography.body.fontSize)
          .width('100%')
          .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
          .accessibilityText(this.text('feedback.note.label') + ' ' + this.text('feedback.note.placeholder'))
          .maxLength(ProductFeedback.limit * 2)
          .enabled(!this.busy)
          .onChange((value: string) => {
            this.note = ProductFeedback.note(value);
          })
        if (this.message || this.limited) {
          Text(this.limited ? this.text('error.42901') : this.message)
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        }
        CouliButton({
          text: this.text('feedback.submit'), buttonId: 'feedback_submit',
          disabled: this.busy || !this.reason || this.limited, onTap: () => this.submit()
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(CouliSpacing.space4)
    }
    .width('100%')
  }

  build() {
    Row({ space: CouliSpacing.space2 }) {
      Text(this.text('feedback.entry.question'))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        .layoutWeight(1)
      CouliButton({
        text: this.text('feedback.entry.action'), variant: CouliButtonVariant.SECONDARY, buttonId: 'product_feedback',
        onTap: () => {
          if (this.controller.visible && !this.opened) {
            this.generation++;
            this.opened = true;
          }
        }
      })
    }
    .width('100%')
    .padding(CouliSpacing.space2)
    .backgroundColor(CouliColors.backgroundSurface)
    .borderRadius(CouliRadius.button)
    .bindSheet(this.opened, this.sheet(), {
      height: SheetSize.FIT_CONTENT, dragBar: true, showClose: true, backgroundColor: CouliColors.backgroundSurface,
      onDisappear: () => {
        this.close();
        if (this.active) {
          CouliFocusReturn.cancel(this.focusTicket);
          this.focusTicket = CouliFocusReturn.to(this.getUIContext(), 'product_feedback');
        }
      }
    })
  }
}
