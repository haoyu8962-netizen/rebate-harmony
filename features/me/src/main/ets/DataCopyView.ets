import { DataCopies, DataCopyItem, MeDraftTexts } from 'core';
import {
  CouliButton, CouliColors, CouliFormat, CouliSpacing, CouliTextModifier, CouliTypography
} from 'designsystem';
import { MeCard, MeLink, MePageFrame } from './MeKit';

@ComponentV2
export struct DataCopyView {
  @Param @Require flow: DataCopies;
  @Event contact: () => void = (): void => {};

  @Builder
  row(copy: DataCopyItem) {
    Column({ space: CouliSpacing.space2 }) {
      Text(MeDraftTexts.format1('data_copy.generated', 'date', CouliFormat.timeMinute(copy.generated)))
        .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textPrimary))
      Text(MeDraftTexts.format1('data_copy.expires', 'date', CouliFormat.timeMinute(copy.expires)))
        .attributeModifier(new CouliTextModifier(CouliTypography.footnote, CouliColors.textSecondary))
      CouliButton({
        text: MeDraftTexts.text('data_copy.save'), fullWidth: true, buttonId: 'data_copy_save',
        disabled: this.flow.downloading !== '', loading: this.flow.downloading === copy.id,
        onTap: () => { this.flow.download(copy); }
      })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  content() {
    Column({ space: CouliSpacing.space3 }) {
      if (this.flow.phase === 'loading') {
        Text(MeDraftTexts.text('data_copy.loading'))
          .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
      } else {
        if (this.flow.messageKey !== '') {
          Text(MeDraftTexts.text(this.flow.messageKey))
            .id('data_copy_result')
            .attributeModifier(new CouliTextModifier(CouliTypography.body,
              this.flow.messageKey === 'data_copy.saved' ? CouliColors.textPrimary : CouliColors.statusErrorText))
        }
        if (this.flow.phase === 'failed' || this.flow.items.length === 0) {
          Text(MeDraftTexts.text(this.flow.phase === 'failed' ? 'me.load_failed' : 'data_copy.empty'))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
          CouliButton({
            text: MeDraftTexts.text('me.retry'), fullWidth: true, buttonId: 'data_copy_retry',
            disabled: this.flow.downloading !== '', onTap: () => { this.flow.load(); }
          })
        } else {
          Text(MeDraftTexts.text('data_copy.note'))
            .attributeModifier(new CouliTextModifier(CouliTypography.body, CouliColors.textSecondary))
          ForEach(this.flow.items, (copy: DataCopyItem) => {
            MeCard({
              vertical: CouliSpacing.space4, content: () => {
                this.row(copy)
              }
            })
          }, (copy: DataCopyItem): string => copy.id + '_' + String(copy.expires))
        }
        if (!this.flow.downloading) {
          MeLink({ text: MeDraftTexts.text('risk.contact_cs'), linkId: 'data_copy_contact', onTap: this.contact })
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    MePageFrame({
      title: MeDraftTexts.text('data_copy.title'), backLabel: MeDraftTexts.text('me.back'), scrollId: 'data_copy_scroll',
      content: () => { this.content() }
    })
  }
}
