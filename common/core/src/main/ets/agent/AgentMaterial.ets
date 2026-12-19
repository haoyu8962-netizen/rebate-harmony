import { AgentJson, AgentJsonObject } from './AgentJson';
import { AgentDraftTexts } from './AgentDraftTexts';

/** BR-PRICE-10。只生成第二行纯文本，不读素材口令、标题或链接，不回写商品、排序、转链参数。 */
export class AgentMaterial {
  static enabled(features: string | null): boolean {
    if (features === null) {
      return true;
    }
    const config = AgentJson.objectOf(AgentJson.parse(features));
    if (config === null) {
      return false;
    }
    const flags = AgentJson.objectOf(config['flags']);
    return flags === null || !AgentJson.has(flags, 'material_ref.enabled') || flags['material_ref.enabled'] === true;
  }

  static line(data: AgentJsonObject, enabled: boolean, money: (fen: number) => string): string {
    if (!enabled) {
      return '';
    }
    const material = AgentJson.objectOf(data['material']);
    const product = AgentJson.objectOf(data['product']);
    if (material === null || product === null || !AgentJson.arrayOf(product['disclaimer_keys'])?.includes('material_ref')) {
      return '';
    }
    const fen = AgentJson.intOf(material['claimed_price_fen']);
    const conditions = AgentJson.arrayOf(material['conditions']);
    if (fen === null || fen < 0 || conditions === null) {
      return '';
    }
    const labels: string[] = [];
    for (const value of conditions) {
      const key: string = AgentJson.stringOf(value) ?? '';
      if (!['88vip', 'taojinbi', 'taolijin', 'plus', 'cross_store'].includes(key)) {
        // 不认识的条件不能静默省略，更不能把未校验的文字当作条件展示。
        return '';
      }
      const label = AgentDraftTexts.text('agent.draft.material.' + key);
      if (!labels.includes(label)) {
        labels.push(label);
      }
    }
    if (labels.length === 0) {
      const price = new Map<string, string>();
      price.set('amount', money(fen));
      return AgentDraftTexts.format('agent.draft.material.plain', price);
    }
    const variables: Map<string, string> = new Map<string, string>();
    variables.set('amount', money(fen));
    variables.set('conditions', labels.join(' + '));
    return AgentDraftTexts.format('agent.draft.material.conditional', variables);
  }
}
