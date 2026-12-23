import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import {
  AppConfig, AppEnvironment, ConfigSourceRaw, ConfigStore, LegalBundle, LegalPage, LegalVersions,
  PrivacyState, RouteDestination, RouteParamValidator, RouteTable
} from 'core';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { AppClientCore } from '../clientcore/AppClientCore';

export class BundledLegal {
  private static bundle: LegalBundle | null = null;

  static load(context: common.Context): void {
    BundledLegal.bundle = null;
    try {
      const data = context.resourceManager.getRawFileContentSync('legal_pages_v1.json');
      if (data.length <= LegalBundle.MAX_BYTES) {
        const text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(data);
        const env = BuildVariant.defaultEnvironment() === AppEnvironment.PROD ? 'prod' : 'staging';
        BundledLegal.bundle = LegalBundle.parse(text, env);
      }
    } catch (_) {
      // 法务发布前的内部构建不内置示例协议。正式交付由 tools/legal/bundle.py check 核对实际 HAP。
    }
  }

  private static available(): LegalBundle | null {
    const source = AppConfig.environment();
    if (source !== undefined && (BuildVariant.defaultEnvironment() === AppEnvironment.PROD) !==
      (source.current === AppEnvironment.PROD)) {
      return null;
    }
    return BundledLegal.bundle;
  }

  private static remote(): string | null {
    const store: ConfigStore | null = AppClientCore.shared.config;
    return store === null ? null : store.layerValue(ConfigSourceRaw.CURRENT, 'legal') ??
      store.layerValue(ConfigSourceRaw.LKG, 'legal');
  }

  static get PRIVACY_POLICY_VERSION(): string {
    return String(BundledLegal.available()?.get('privacy')?.version ?? LegalVersions.bundled().privacy);
  }

  static versions(): LegalVersions {
    return LegalBundle.versions(BundledLegal.available(), BundledLegal.remote(), LegalVersions.bundled());
  }

  static offline(name: string, dest: RouteDestination | null, privacy: PrivacyState): LegalPage | null {
    const route = RouteTable.spec(name);
    if (name !== 'Agreement' || !dest || dest.route !== name || !route ||
      !RouteParamValidator.isValid(dest.params, route)) {
      return null;
    }
    return BundledLegal.available()?.select(dest.params, privacy !== PrivacyState.CONSENTED, BundledLegal.remote()) ?? null;
  }
}
