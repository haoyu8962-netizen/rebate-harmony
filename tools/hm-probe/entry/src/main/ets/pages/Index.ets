import { common } from '@kit.AbilityKit';
import { PrivacyGate } from '../PrivacyGate';
import { ProbeInbox } from '../ProbeInbox';
import { ProbeJump } from '../ProbeJump';
import { ProbeRules } from '../ProbeRules';
import { ProbeText } from '../ProbeText';

@Entry
@ComponentV2
struct Index {
  @Local inbox: ProbeInbox = ProbeInbox.shared;
  @Local jump: ProbeJump = new ProbeJump();
  private visible: boolean = false;

  onPageShow(): void {
    this.visible = true;
  }

  onPageHide(): void {
    this.visible = false;
  }

  aboutToDisappear(): void {
    this.visible = false;
    this.jump.clear();
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  @Builder
  intro(title: string, note: string) {
    Text(title)
      .fontSize(23)
      .fontWeight(FontWeight.Bold)
    Text(note)
      .fontSize(15)
      .opacity(0.78)
  }

  @Builder
  output(raw: string) {
    Text(raw || ProbeText.noSample)
      .fontFamily('monospace')
      .fontSize(14)
      .padding(14)
      .backgroundColor('#168094A8')
      .borderRadius(12)
      .width('100%')
  }

  @Builder
  samples(share: boolean) {
    Scroll() {
      Column({ space: 16 }) {
        if (share) {
          this.intro(ProbeText.shareTitle, ProbeText.shareNote)
          Button(ProbeText.receive)
            .id('probe_receive')
            .enabled(this.inbox.ready && !this.inbox.busy)
            .onClick(() => this.inbox.read())
          this.output(this.inbox.sample)
        } else {
          this.intro(ProbeText.pasteTitle, ProbeText.pasteNote)
          PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
            .id('probe_paste')
            .padding({ top: 12, bottom: 12, left: 24, right: 24 })
            .enabled(!this.inbox.busy)
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              this.inbox.paste(result === PasteButtonOnClickResult.SUCCESS);
            })
          this.output(this.inbox.pasted)
        }
        Button(ProbeText.save)
          .enabled(!this.inbox.busy && (share ? !!this.inbox.sample : !!this.inbox.pasted))
          .onClick(() => this.inbox.local(this.context(), false))
      }
      .padding(20)
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .align(Alignment.Top)
    .height('100%')
    .width('100%')
  }

  @Builder
  jumpTest() {
    Scroll() {
      Column({ space: 14 }) {
        this.intro(ProbeText.jumpTitle, ProbeText.jumpNote)
        Text(PrivacyGate.linked ? ProbeText.sdk : ProbeText.inactive).fontSize(14)
        if (!this.jump.pending && !this.jump.busy) {
          TextArea({ placeholder: ProbeText.placeholder, text: this.jump.input })
            .height(120)
            .id('probe_input')
            .maxLength(ProbeRules.MAX_TEXT)
            .onChange((value: string) => this.jump.edit(value))
          Button(ProbeText.review)
            .id('probe_review')
            .enabled(!!this.jump.input)
            .onClick(() => this.jump.review())
        }
        if (this.jump.summary) {
          this.output(this.jump.summary)
        }
        if (this.jump.ready) {
          Row({ space: 8 }) {
            Checkbox()
              .id('probe_permission')
              .accessibilityText(ProbeText.consent)
              .select(this.jump.allowed)
              .onChange((on: boolean) => { this.jump.allowed = on; })
            Text(ProbeText.consent)
              .layoutWeight(1)
          }
          .width('100%')
          Button(ProbeText.start)
            .id('probe_jump')
            .enabled(this.jump.allowed && !this.jump.busy)
            .onClick(() => {
              this.jump.start(this.context(), (): boolean => this.visible && this.inbox.index === 3);
            })
        }
        if (this.jump.busy) {
          LoadingProgress().width(32).height(32)
        }
        if (this.jump.message) {
          Text(this.jump.message)
        }
        if (this.jump.preview) {
          if (this.jump.pending) {
            Text(ProbeText.progress)
          }
          this.output(this.jump.preview)
          if (this.jump.pending) {
            Button(ProbeText.send)
              .id('probe_send')
              .enabled(!this.jump.busy)
              .onClick(() => this.jump.send())
          }
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(20)
    }
    .align(Alignment.Top)
    .height('100%')
    .width('100%')
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Text(ProbeText.title).fontWeight(FontWeight.Bold).fontSize(18)
        Text(ProbeText.subtitle).fontSize(12).opacity(0.75).layoutWeight(1)
      }
      .padding({ left: 20, right: 20, top: 14 })
      .width('100%')
      Tabs({ index: this.inbox.index }) {
        TabContent() {
          this.samples(true)
        }.tabBar(ProbeText.share)
        TabContent() {
          this.samples(false)
        }.tabBar(ProbeText.paste)
        TabContent() {
          Column({ space: 16 }) {
            this.intro(ProbeText.incomingTitle, ProbeText.incomingNote)
            this.output(this.inbox.incoming)
          }
          .width('100%')
          .height('100%')
          .padding(20)
          .alignItems(HorizontalAlign.Start)
        }.tabBar(ProbeText.incoming)
        TabContent() {
          this.jumpTest()
        }.tabBar(ProbeText.launch)
      }
      .onChange((index: number) => {
        this.inbox.index = index;
        this.inbox.message = '';
        if (index !== 3) {
          this.jump.allowed = false;
        }
      })
      .layoutWeight(1)
      if (this.inbox.message) {
        Text(this.inbox.message).fontSize(14)
      }
      Button(ProbeText.clear, { buttonStyle: ButtonStyleMode.TEXTUAL })
        .id('probe_clear')
        .enabled(!this.inbox.busy)
        .onClick(() => {
          this.jump.clear();
          this.inbox.local(this.context(), true);
        })
        .margin({ bottom: 10 })
    }
    .width('100%')
    .height('100%')
  }
}
