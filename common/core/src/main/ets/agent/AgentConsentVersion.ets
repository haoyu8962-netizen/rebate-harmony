import { ConfigSourceRaw, ConfigStore } from '../clientcore/ConfigStore';
import { LegalBundle } from '../privacy/LegalBundle';

/** BR-AI-13④。只使用此环境服务端下发的有效版本。缺失时等一次拉取，不能代用户同意新版本。 */
export class AgentConsentVersion {
  static readonly MISSING: string = 'agent.draft.consent.config_missing';
  static readonly CHANGED: string = 'agent.draft.consent.config_changed';
  readonly version: number | null;
  readonly hint: string;

  private constructor(version: number | null, hint: string = '') {
    this.version = version;
    this.hint = hint;
  }

  static current(store: ConfigStore | null): number | null {
    if (store === null) {
      return null;
    }
    const previous = LegalBundle.deployed('ai_third_party', store.layerValue(ConfigSourceRaw.LKG, 'legal'));
    if (store.sourceRaw !== ConfigSourceRaw.CURRENT) {
      return previous;
    }
    const version = LegalBundle.deployed('ai_third_party', store.layerValue(ConfigSourceRaw.CURRENT, 'legal'));
    return previous !== null && version !== null && version < previous ? null : version;
  }

  static async resolve(store: ConfigStore | null, accepted: boolean, shown: number | null,
    current: () => boolean): Promise<AgentConsentVersion> {
    if (!current()) {
      return new AgentConsentVersion(null);
    }
    let version = AgentConsentVersion.current(store);
    if (version === null && store !== null && await store.fetchAndWait()) {
      version = AgentConsentVersion.current(store);
    }
    if (!current()) {
      return new AgentConsentVersion(null);
    }
    if (version === null) {
      return new AgentConsentVersion(null, AgentConsentVersion.MISSING);
    }
    if (accepted && version !== shown) {
      return new AgentConsentVersion(null, AgentConsentVersion.CHANGED);
    }
    return new AgentConsentVersion(version);
  }
}
