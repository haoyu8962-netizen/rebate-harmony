import { describe, expect, it } from '@ohos/hypium';
import { AgentConsentVersion, ConfigReply, ConfigStore } from '../../Index';

function record(version: string): string {
  return '{"legal":{"ai_third_party":{"version":' + version + '}}}';
}

class VersionRig {
  requests: ((reply: ConfigReply) => void)[] = [];
  cache: string | null = null;
  current: boolean = true;
  readonly active = (): boolean => this.current;
  readonly store = new ConfigStore((): string | null => this.cache, (value: string | null): void => {
    this.cache = value;
  }, (_etag: string | null, done: (reply: ConfigReply) => void): void => {
    this.requests.push(done);
  }, (): number => 1700000000000, record('1'));

  complete(version: string): void {
    this.requests[this.requests.length - 1](new ConfigReply(ConfigReply.OK, record(version), 'revision'));
  }
}

export default function agentConsentVersionTest(): void {
  describe('AgentConsentVersion', () => {
    it('never_uses_the_packaged_example_when_config_cannot_load', 0, async () => {
      const r = new VersionRig();
      const waiting = AgentConsentVersion.resolve(r.store, true, null, r.active);
      expect(r.requests.length).assertEqual(1);
      r.requests[0](new ConfigReply(ConfigReply.FAILURE, null, null));
      const result = await waiting;
      expect(result.version === null).assertTrue();
      expect(result.hint).assertEqual(AgentConsentVersion.MISSING);
    });
    it('only_the_displayed_version_can_authorize', 0, async () => {
      const r = new VersionRig();
      r.store.onColdStart();
      r.complete('17');
      expect((await AgentConsentVersion.resolve(r.store, true, 17, r.active)).version).assertEqual(17);
      r.store.onForeground();
      r.complete('18');
      const changed = await AgentConsentVersion.resolve(r.store, true, 17, r.active);
      expect(changed.version === null).assertTrue();
      expect(changed.hint).assertEqual(AgentConsentVersion.CHANGED);
      expect((await AgentConsentVersion.resolve(r.store, false, 17, r.active)).version).assertEqual(18);
    });
    it('cached_config_is_allowed_after_restart_but_packaged_value_is_not', 0, () => {
      const first = new VersionRig();
      first.store.onColdStart();
      first.complete('12');
      const second = new VersionRig();
      second.cache = first.cache;
      second.store.onColdStart();
      expect(AgentConsentVersion.current(second.store)).assertEqual(12);
      second.complete('10');
      expect(AgentConsentVersion.current(second.store) === null).assertTrue();
    });
    it('coalesces_with_in_flight_fetch_and_requires_a_fresh_choice', 0, async () => {
      const r = new VersionRig();
      r.store.onColdStart();
      const waiting = AgentConsentVersion.resolve(r.store, true, null, r.active);
      const decline = AgentConsentVersion.resolve(r.store, false, null, r.active);
      expect(r.requests.length).assertEqual(1);
      r.complete('20');
      expect((await waiting).hint).assertEqual(AgentConsentVersion.CHANGED);
      expect((await decline).version).assertEqual(20);
    });
    it('identity_and_environment_changes_cancel_the_choice', 0, async () => {
      const r = new VersionRig();
      const waiting = AgentConsentVersion.resolve(r.store, false, null, r.active);
      r.current = false;
      r.complete('2');
      expect((await waiting).version === null).assertTrue();
      const fresh = r.store.fetchAndWait();
      r.store.clearForEnvironmentSwitch();
      expect(await fresh).assertFalse();
      r.complete('3');
      expect(AgentConsentVersion.current(r.store) === null).assertTrue();
    });
    it('rejects_non_int32_versions_and_does_not_fall_back_to_a_previous_field', 0, () => {
      for (const version of ['"1"', '0', '-1', '1.5', '2147483648', 'null', 'false']) {
        const r = new VersionRig();
        r.store.onColdStart();
        r.complete('2147483647');
        expect(AgentConsentVersion.current(r.store)).assertEqual(2147483647);
        r.store.onForeground();
        r.complete(version);
        expect(AgentConsentVersion.current(r.store) === null).assertTrue();
      }
    });
    it('synchronous_fetch_does_not_drop_the_waiter', 0, async () => {
      const store = new ConfigStore((): string | null => null, (_s: string | null): void => {},
        (_etag: string | null, done: (reply: ConfigReply) => void): void => {
          done(new ConfigReply(ConfigReply.OK, record('4'), null));
        }, (): number => 1700000000000, '{}');
      const result = await AgentConsentVersion.resolve(store, false, null, (): boolean => true);
      expect(result.version).assertEqual(4);
    });
  });
}
