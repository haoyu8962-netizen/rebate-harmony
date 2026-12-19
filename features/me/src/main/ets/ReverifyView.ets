import { MeDraftTexts, Reverify } from 'core';
import {
  CouliButton, CouliColors, CouliInteraction, CouliRadius, CouliSpacing, CouliTextModifier, CouliTypography
} from 'designsystem';
import { MeCard, MeLink, MePageFrame } from './MeKit';

@ComponentV2
export struct ReverifyView {
  @Param @Require flow: Reverify;
  @Event contact: () => void = (): void => {};
  @Event goBack: () => void = (): void => {};
  @Local private input: string = '';

  aboutToDisappear(): void {
    this.input = '';
  }

  private providerText(key: string, name: string): string {
    return MeDraftTexts.format1(key, 'provider_name', MeDraftTexts.text('reverify.provider.' + name));
  }

  @Builder
  idForm() {
    Text(MeDraftTexts.text('reverify.id.label'))
      .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
    TextInput({ text: this.input, placeholder: MeDraftTexts.text('reverify.id.placeholder') })
      .id('reverify_id')
      .type(InputType.Password)
      .showPasswordIcon(false)
      .enableAutoFill(false)
      .copyOption(CopyOptions.None)
      .onPaste((_content: string, event: PasteEvent) => event.preventDefault?.())
      .maxLength(18)
      .inputFilter('[0-9Xx]')
      .constraintSize({ minHeight: CouliInteraction.minTouchTarget })
      .borderRadius(CouliRadius.button)
      .border({ width: 1, color: CouliColors.borderControl })
      .backgroundColor(CouliColors.backgroundSurface)
      .enabled(!this.flow.busy)
      .accessibilityText(MeDraftTexts.text('reverify.id.label'))
      .onChange((value: string) => {
        this.input = value;
      })
    Text(MeDraftTexts.text('reverify.id.note'))
      .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
    Text(MeDraftTexts.format1('reverify.id.fail_limit', 'fail_limit', String(this.flow.limit)))
      .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
    CouliButton({
      text: MeDraftTexts.text('reverify.id.submit'), buttonId: 'reverify_submit', fullWidth: true,
      disabled: this.flow.busy || !Reverify.validId(this.input), loading: this.flow.busy,
      onTap: () => {
        const value = this.input;
        this.input = '';
        this.flow.submitId(value);
      }
    })
  }

  @Builder
  form() {
    Column({ space: CouliSpacing.space3 }) {
      if (this.flow.mode === 'loading') {
        Text(MeDraftTexts.text('reverify.loading'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      } else if (this.flow.mode === 'passed') {
        Text(MeDraftTexts.text('reverify.done'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
        CouliButton({
          text: MeDraftTexts.text('reverify.return'), buttonId: 'reverify_back', fullWidth: true, onTap: this.goBack
        })
      } else if (this.flow.mode === 'failed') {
        Text(MeDraftTexts.text('me.load_failed'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
        CouliButton({
          text: MeDraftTexts.text('me.retry'), buttonId: 'reverify_retry', fullWidth: true,
          onTap: () => { this.flow.load(); }
        })
      } else if (this.flow.mode === 'manual') {
        Text(MeDraftTexts.text('reverify.manual.title'))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
        Text(MeDraftTexts.text('reverify.manual.desc'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      } else {
        Text(MeDraftTexts.text('reverify.heading'))
          .attributeModifier(new CouliTextModifier(CouliTypography.title, CouliColors.textPrimary))
        Text(MeDraftTexts.text('reverify.desc'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
        if (this.flow.mode === 'id_number') {
          this.idForm()
        } else if (this.flow.mode === 'oauth') {
          ForEach(this.flow.providers, (name: string) => {
            Text(this.providerText('reverify.oauth.desc', name))
              .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
            CouliButton({
              text: this.providerText('reverify.oauth.action', name), buttonId: 'reverify_' + name, fullWidth: true,
              disabled: this.flow.busy, onTap: () => { this.flow.authorize(name); }
            })
          }, (name: string): string => name)
        }
      }
      if (this.flow.message.length > 0) {
        Text(this.flow.message)
          .id('reverify_message')
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.statusErrorText))
      }
      if (!this.flow.busy && this.flow.mode !== 'passed') {
        MeLink({
          text: MeDraftTexts.text('reverify.manual.action'), linkId: 'reverify_contact',
          onTap: () => {
            this.input = '';
            this.contact();
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    MePageFrame({
      title: MeDraftTexts.text('reverify.title'), backLabel: MeDraftTexts.text('me.back'), scrollId: 'reverify_scroll',
      content: () => {
        MeCard({ cardId: 'reverify_card', vertical: CouliSpacing.space4, content: () => { this.form() } })
      }
    })
  }
}
