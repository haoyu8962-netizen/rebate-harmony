import { describe, expect, it } from '@ohos/hypium';
import {
  LegalBundle, LegalVersions, MemoryPrivacyStore, PrivacyDecision, PrivacyGate, PrivacyPromptStage, RequestSigner
} from '../../Index';
import { ReferenceDigest } from './TestDigest';

function checksum(html: string): string {
  return new RequestSigner(new ReferenceDigest()).bodyHash(html);
}

const DOCUMENT: string = '<!doctype html><html><head><meta content="default-src \'none\'"></head><body>' +
  '<main>&lt;script&gt; #标题 %</main></body></html>';

function row(kind: string, html: string = DOCUMENT): Record<string, Object> {
  const data: Record<string, Object> = {};
  data['type'] = kind;
  data['version'] = 2;
  data['min_version'] = 2;
  data['article_version'] = 5;
  data['article_id'] = 'doc-id';
  data['title'] = 'Document ' + kind;
  data['text_sha256'] = checksum('body');
  data['html'] = html;
  data['html_sha256'] = checksum(html);
  return data;
}

function read(first: Record<string, Object> = row('privacy'), env: string = 'staging'): LegalBundle | null {
  const root: Record<string, Object> = {};
  root['schema'] = 1;
  root['env'] = 'staging';
  root['pages'] = [first, row('agreement'), row('sdk_list'), row('collect_list')];
  return LegalBundle.parse(JSON.stringify(root), env, checksum);
}

export default function legalBundleTest() {
  describe('LegalBundle', () => {
    it('bundle_four_and_only_four_offline_before_consent', 0, () => {
      const bundle = read();
      expect(bundle !== null).assertTrue();
      for (const kind of ['privacy', 'agreement', 'sdk_list', 'collect_list']) {
        const params: Record<string, Object> = {};
        params['type'] = kind;
        expect(bundle?.select(params, true, null)?.text).assertEqual('<script> #标题 %');
        expect(bundle?.select(params, false, null) === null).assertTrue();
      }
      expect(bundle?.get('labor_agreement') === null).assertTrue();
      expect(bundle?.select({}, true, null)?.kind).assertEqual('agreement');
    });
    it('bundle_decodes_entities_once_and_cannot_hide_extra_markup', 0, () => {
      const html = DOCUMENT.replace('#标题 %', '&amp;lt; &quot;&#x27;&amp;');
      const page = read(row('privacy', html))?.get('privacy');
      expect(page?.text).assertEqual("<script> &lt; \"'&");
      for (const value of ['<b>hidden</b>', '&bogus;', '</main><main>', '<br>']) {
        expect(read(row('privacy', DOCUMENT.replace('#标题 %', value))) === null).assertTrue();
      }
    });
    it('bundle_cross_environment_duplicate_and_incomplete_rejected', 0, () => {
      expect(read(row('privacy'), 'prod') === null).assertTrue();
      expect(read(row('sdk_list')) === null).assertTrue();
      expect(read(row('labor_agreement')) === null).assertTrue();
      expect(LegalBundle.parse('{"schema":1,"env":"prod","pages":[]}', 'prod', checksum) === null).assertTrue();
      expect(LegalBundle.parse('{', 'staging', checksum) === null).assertTrue();
    });
    it('bundle_mismatched_hash_active_html_and_invalid_metadata_rejected', 0, () => {
      const broken = row('privacy');
      broken['html'] = DOCUMENT.replace('标题', '替换');
      expect(read(broken) === null).assertTrue();
      expect(read(row('privacy', DOCUMENT.replace('#', '<img src="x">'))) === null).assertTrue();
      const invalid = row('privacy');
      invalid['min_version'] = 3;
      expect(read(invalid) === null).assertTrue();
      invalid['min_version'] = 2;
      invalid['text_sha256'] = 'short';
      expect(read(invalid) === null).assertTrue();
    });
    it('bundle_config_upgrades_only_the_affected_unpinned_document', 0, () => {
      const bundle = read();
      const params: Record<string, Object> = {};
      params['type'] = 'privacy';
      const newer: string = '{"privacy":{"version":3}}';
      expect(bundle?.select(params, true, newer) === null).assertTrue();
      expect(bundle?.select({}, true, newer)?.kind).assertEqual('agreement');
      expect(bundle?.select(params, true, '{"privacy":{"version":1}}')?.version).assertEqual(2);
      expect(bundle?.select(params, true, '{"privacy":{"version":"3"}}')?.version).assertEqual(2);
      params['version'] = 2;
      expect(bundle?.select(params, true, newer)?.version).assertEqual(2);
      params['version'] = 1;
      expect(bundle?.select(params, true, newer) === null).assertTrue();
      params['version'] = 2;
      params['extra'] = true;
      expect(bundle?.select(params, true, null) === null).assertTrue();
    });
    it('bundle_active_versions_exclude_example_config_and_reject_rollbacks', 0, () => {
      const fallback = new LegalVersions(9, 9);
      const live = '{"privacy":{"version":4},"agreement":{"version":1}}';
      const v = LegalBundle.versions(read(), live, fallback);
      expect(v.privacy).assertEqual(4);
      expect(v.agreement).assertEqual(2);
      expect(LegalBundle.versions(null, live, fallback).agreement).assertEqual(1);
      expect(LegalBundle.versions(null, null, fallback).privacy).assertEqual(9);
    });
    it('bundle_next_cold_start_uses_previous_online_version_before_initialization', 0, () => {
      const store = new MemoryPrivacyStore();
      const first = new PrivacyGate(store, (): number => 1234, '2');
      first.agree(1234, 2);
      first.onConsented();
      expect(first.reconcileVersion(3)).assertFalse();
      expect(first.state().decision).assertEqual(PrivacyDecision.CONSENTED);
      const next = new PrivacyGate(store, (): number => 5678, '2');
      expect(next.reconcileVersion(3)).assertTrue();
      expect(next.state().promptStage).assertEqual(PrivacyPromptStage.FIRST);
      expect(next.state().decision).assertEqual(PrivacyDecision.NOT_DECIDED);
      next.agree(5678, 3);
      expect(store.consentedAtMillis).assertEqual(5678);
      expect(store.consentedVersion).assertEqual('3');
    });
    it('bundle_does_not_accept_missing_or_invalid_presented_versions', 0, () => {
      const store = new MemoryPrivacyStore();
      const gate = new PrivacyGate(store, (): number => 100, '2');
      gate.agree(101, 0);
      expect(gate.state().mustPrompt).assertTrue();
      expect(store.consentedAtMillis === null).assertTrue();
      expect(gate.reconcileVersion(1.5)).assertFalse();
      gate.agree(105, 4);
      expect(gate.policyVersion).assertEqual('4');
      expect(store.consentedVersion).assertEqual('4');
    });
  });
}
