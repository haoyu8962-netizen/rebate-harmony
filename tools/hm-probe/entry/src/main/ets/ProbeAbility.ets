import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { ProbeInbox } from './ProbeInbox';

export default class ProbeAbility extends UIAbility {
  onCreate(want: Want, _launch: AbilityConstant.LaunchParam): void {
    ProbeInbox.shared.accept(want, 'cold');
  }

  onNewWant(want: Want, _launch: AbilityConstant.LaunchParam): void {
    ProbeInbox.shared.accept(want, 'warm');
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    try {
      stage.loadContent('pages/Index').catch((): void => this.finish());
    } catch (error) {
      this.finish();
    }
  }

  private finish(): void {
    try {
      this.context.terminateSelf().catch((): void => {});
    } catch (error) {
    }
  }
}
