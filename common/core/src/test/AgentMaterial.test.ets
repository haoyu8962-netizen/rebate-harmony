import { describe, expect, it } from '@ohos/hypium';
import { AgentDraftTexts, AgentJsonObject, AgentMaterial } from '../../Index';

function sample(conditions: string[], amount: number | null = 2800, ref: boolean = true): AgentJsonObject {
  const product: AgentJsonObject = {};
  product['disclaimer_keys'] = ref ? ['price_basis', 'material_ref'] : ['price_basis'];
  product['final_price_fen'] = 3590;
  const material: AgentJsonObject = {};
  material['conditions'] = conditions;
  material['claimed_price_fen'] = amount;
  material['claimed_unit_price_fen'] = 10;
  material['title_hint'] = 'https://invalid.example/secret';
  material['tpwd'] = 'private-code';
  const card: AgentJsonObject = {};
  card['product'] = product;
  card['material'] = material;
  return card;
}

function yuan(amount: number): string {
  expect(amount).assertEqual(2800);
  return '¥28';
}

export default function agentMaterialTest(): void {
  describe('AgentMaterial', () => {
    it('legacy_snapshot_and_accessibility_labels_resolve_only_to_published_keys', 0, () => {
      for (const suffix of ['context.order', 'context.product', 'report.title', 'report.reported']) {
        const key = 'agent.draft.' + suffix;
        expect(AgentDraftTexts.DRAFTS.has(key)).assertFalse();
        expect(AgentDraftTexts.has(key)).assertTrue();
        expect(AgentDraftTexts.text(key).length > 0).assertTrue();
        expect(AgentDraftTexts.text(key)).assertEqual(AgentDraftTexts.text('agent.' + suffix));
      }
    });
    it('price10_keeps_order_and_never_changes_product_or_includes_private_material', 0, () => {
      const card = sample(['88vip', 'taojinbi', 'taolijin']);
      const before = JSON.stringify(card);
      expect(AgentMaterial.line(card, true, yuan)).assertEqual(
        '素材参考价 ¥28（需 88VIP + 淘金币 + 淘礼金，仅供参考，以下单页为准）');
      expect(JSON.stringify(card)).assertEqual(before);
    });
    it('price10_rejects_missing_disclaimer_unsafe_numbers_and_no_claim', 0, () => {
      expect(AgentMaterial.line(sample([], 2800, false), true, yuan)).assertEqual('');
      for (const amount of [null, 0.1, -1, 9007199254740992]) {
        expect(AgentMaterial.line(sample([], amount), true, yuan)).assertEqual('');
      }
      expect(AgentMaterial.line(sample([]), true, yuan)).assertEqual('素材参考价 ¥28（仅供参考，以下单页为准）');
    });
    it('price10_does_not_render_unrecognized_conditions_or_prepend_fake_guarantee', 0, () => {
      expect(AgentMaterial.line(sample(['88vip', 'https://example.invalid']), true, yuan)).assertEqual('');
      expect(AgentMaterial.line(sample(['unknown']), true, yuan)).assertEqual('');
      expect(AgentMaterial.line(sample(['plus', 'cross_store', 'plus']), true, yuan)).assertEqual(
        '素材参考价 ¥28（需 京东 PLUS + 跨店满减，仅供参考，以下单页为准）');
    });
    it('price10_config_change_turns_off_without_rewriting_card', 0, () => {
      expect(AgentMaterial.enabled(null)).assertTrue();
      expect(AgentMaterial.enabled('{}')).assertTrue();
      expect(AgentMaterial.enabled('{"flags":{"material_ref.enabled":true}}')).assertTrue();
      expect(AgentMaterial.enabled('{"flags":{"material_ref.enabled":"true"}}')).assertFalse();
      const off = AgentMaterial.enabled('{"flags":{"material_ref.enabled":false}}');
      expect(AgentMaterial.line(sample(['plus']), off, yuan)).assertEqual('');
    });
  });
}
