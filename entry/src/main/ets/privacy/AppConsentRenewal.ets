import { ApiClient, ConsentRenewal, PrivacyDecision } from 'core';
import { CouliDialog, CouliDialogOptions } from 'designsystem';
import { DefaultTexts } from 'generated';
import { AppNetwork } from '../network/AppNetwork';
import { AppUpdate } from '../update/AppUpdate';
import { AppPrivacy } from './AppPrivacy';

/** 10004 的用户级同意，独立于首启弹窗和设备级记录。旧页面、后台或切号均不得继续。 */
export class AppConsentRenewal {
  private static readonly service = new ConsentRenewal();

  static request(ui: UIContext | null, kind: string, generation: number, active: () => boolean): Promise<boolean> {
    const client = AppNetwork.client;
    if (ui === null || client === null) {
      return Promise.resolve(false);
    }
    const current: ApiClient = client;
    const context: UIContext = ui;
    const valid = (): boolean => active() && !AppUpdate.shared.belowMin && AppNetwork.client === current &&
      current.sessionGenerationId() === generation && AppPrivacy.shared.decision === PrivacyDecision.CONSENTED &&
      AppPrivacy.shared.credentialsReadable();
    return AppConsentRenewal.service.request(current, kind, valid,
      (title: string, text: string, owner: () => boolean): Promise<boolean> =>
        AppConsentRenewal.show(context, title, text, owner));
  }

  private static show(ui: UIContext, title: string, text: string, valid: () => boolean): Promise<boolean> {
    return new Promise<boolean>((resolve: (accepted: boolean) => void): void => {
      let done = false;
      let timer = -1;
      let close = (): void => {};
      const finish = (accepted: boolean): void => {
        if (done) {
          return;
        }
        done = true;
        clearInterval(timer);
        resolve(accepted && valid());
      };
      const options = new CouliDialogOptions();
      options.title = title;
      options.message = text;
      options.messageId = 'renew_policy_text';
      options.primaryId = 'renew_policy_accept';
      options.primaryText = DefaultTexts.text('privacy.btn.agree') ?? '';
      options.secondaryText = DefaultTexts.text('privacy.btn.disagree') ?? '';
      options.dismissOnMask = false;
      options.backDismisses = true;
      options.onPrimary = (): void => finish(true);
      options.onSecondary = (): void => finish(false);
      options.onDismissed = (): void => finish(false);
      try {
        close = CouliDialog.open(ui, options);
        const opened = Date.now();
        if (!done) {
          timer = setInterval((): void => {
            if (!valid() || Date.now() - opened >= 30 * 60 * 1000) {
              finish(false);
              close();
            }
          }, 300);
        }
      } catch (_) {
        finish(false);
      }
    });
  }
}
