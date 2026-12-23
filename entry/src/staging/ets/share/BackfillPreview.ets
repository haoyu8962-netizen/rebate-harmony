// 只在 staging 调试面板 mock_data 内出现。没有路由、真实登录态、提交端口、剪贴板读取或数据持久化。
import { DebugMockGate, MeRecord } from 'core';
import {
  CouliButton, CouliButtonVariant, CouliColors, CouliFontWeight, CouliRadius, CouliSpacing,
  CouliTextField, CouliTextModifier, CouliTypography
} from 'designsystem';
import { ShareDraftTexts } from '../../../main/ets/share/ShareDraftTexts';
import { BackfillForm } from './InviteBackfill';

const SAMPLE_MEMBER: string = 'COULI_B4_BACKFILL_MOCK_ONLY';
const DRAFTS: Map<string, string> = new Map<string, string>([
  ['backfill.title', '补填好友的邀请码'],
  ['backfill.demo', '仅供演示，请使用示例码。不会绑定邀请人。'],
  ['backfill.sample', '填入示例码'],
  ['backfill.edit', '修改'],
  ['backfill.review', '核对邀请码'],
  ['backfill.confirm', '确认绑定'],
  ['backfill.note', '请确认下方邀请码。绑定后不能自行更改。'],
  ['backfill.unavailable', '当前无法补填邀请码'],
  ['backfill.failed', '未能确认绑定，请稍后再试']
]);

@ComponentV2
export struct BackfillPreview {
  @Local private expanded: boolean = false;
  @Local private value: string = '';
  @Local private reviewing: boolean = false;
  @Local private done: boolean = false;
  @Local private message: string = '';
  @Local private busy: boolean = false;
  private form: BackfillForm = new BackfillForm(SAMPLE_MEMBER);
  private timer: number = -1;

  private t(key: string): string {
    return DRAFTS.get(key) ?? ShareDraftTexts.text(key);
  }

  private simulateMember(): MeRecord {
    const demo: MeRecord = {};
    demo['user_id'] = SAMPLE_MEMBER;
    demo['invite_code'] = 'PQRSTU';
    demo['inviter_bound'] = false;
    demo['phone_bound'] = true;
    demo['need_reconsent'] = false;
    const backfill: MeRecord = {};
    backfill['eligible'] = true;
    backfill['deadline_at'] = new Date(Date.now() + 3600000).toISOString();
    demo['invite_backfill'] = backfill;
    return demo;
  }

  private update(): void {
    this.value = this.form.value;
    this.reviewing = this.form.reviewing;
    this.done = this.form.done;
    this.busy = this.form.busy;
    this.message = this.form.message;
  }

  private edit(value: string): void {
    this.form.edit(value);
    this.update();
  }

  private review(): void {
    this.form.review(this.simulateMember(), Date.now(), DebugMockGate.allowedNow(true));
    this.update();
  }

  private confirm(): void {
    const ticket: number = this.form.confirm(this.simulateMember(), Date.now(), DebugMockGate.allowedNow(true));
    this.update();
    if (ticket > 0) {
      this.timer = setTimeout((): void => {
        this.timer = -1;
        if (!DebugMockGate.allowedNow(true)) {
          this.cancel();
          return;
        }
        this.form.finish(ticket, SAMPLE_MEMBER, this.value === 'AB23CD' ? 0 : 30401);
        this.update();
      }, 360);
    }
  }

  private cancel(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
    this.form.close();
    this.update();
    this.expanded = false;
  }

  aboutToDisappear(): void {
    this.cancel();
  }

  build() {
    if (!this.expanded) {
      CouliButton({ text: this.t('backfill.title'), buttonId: 'backfill_preview', fullWidth: true,
        variant: CouliButtonVariant.SECONDARY, onTap: () => {
          if (DebugMockGate.allowedNow(true)) {
            this.form = new BackfillForm(SAMPLE_MEMBER);
            this.update();
            this.expanded = true;
          }
        } })
    } else {
      Column({ space: CouliSpacing.space3 }) {
        Text(this.t('backfill.title'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary, CouliFontWeight.semibold))
        Text(this.t('backfill.demo'))
          .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
        if (this.message) {
          Text(this.t(this.message))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
        }
        if (!this.done && !this.reviewing && !this.busy) {
          CouliTextField({ text: this.value, placeholder: this.t('invite.backfill.placeholder'),
            accessibilityName: this.t('backfill.title'), fieldId: 'backfill_code', clearable: true,
            maxLength: 24, onChange: (value: string) => this.edit(value) })
          CouliButton({ text: this.t('backfill.sample'), buttonId: 'backfill_example', variant: CouliButtonVariant.TEXT,
            onTap: () => this.edit('AB23CD') })
          CouliButton({ text: this.t('backfill.review'), buttonId: 'backfill_review', fullWidth: true,
            disabled: !this.value.trim(), onTap: () => this.review() })
        } else if (!this.done) {
          Text(this.t('backfill.note'))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
          Text(this.value)
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.brandEmphasis, CouliFontWeight.semibold))
          Text(this.t('invite.notice_inviter'))
            .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
          CouliButton({ text: this.t('backfill.confirm'), buttonId: 'backfill_confirm', fullWidth: true,
            loading: this.busy, disabled: this.busy, onTap: () => this.confirm() })
          CouliButton({ text: this.t('backfill.edit'), buttonId: 'backfill_edit', variant: CouliButtonVariant.SECONDARY,
            disabled: this.busy, onTap: () => this.edit(this.value) })
        }
        CouliButton({ text: this.t(this.done ? 'share.copy.done' : 'share.cancel'), buttonId: 'backfill_cancel',
          variant: CouliButtonVariant.TEXT, onTap: () => this.cancel() })
      }
      .width('100%')
      .padding(CouliSpacing.space4)
      .backgroundColor(CouliColors.backgroundSurface)
      .borderRadius(CouliRadius.card)
    }
  }
}
