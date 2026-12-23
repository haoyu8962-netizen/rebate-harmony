import { SearchDraftTexts } from '../search/SearchDraftTexts';

/** B4-09 草稿。缺失文案需在提审前登记，涉及销售口径的键取自现有契约。 */
export class DiscoveryTexts {
  private static readonly drafts: Map<string, string> = new Map<string, string>([
    ['favorites.delete_confirm', '确认删除选中的 {n} 件收藏商品？'],
    ['favorites.clear_confirm', '确认清除这 {n} 件暂无返利的收藏商品？'],
    ['favorites.delete_note', '删除后，可在商品详情重新收藏。'],
    ['favorites.cancel', '取消'],
    ['favorites.unselect', '取消全选'],
    ['favorites.share', '分享赚'],
    ['favorites.partial', '部分收藏未能删除，请检查后重试'],
    ['discovery.rank', '热销榜'],
    ['discovery.favorites', '我的收藏'],
    ['discovery.all', '全部'],
    ['discovery.invalid', '已失效'],
    ['discovery.updated', '刷新'],
    ['discovery.unavailable', '暂无可用榜单'],
    ['discovery.empty', '当前分类暂无上榜商品'],
    ['discovery.error', '加载失败，请稍后重试'],
    ['discovery.changed', '列表已更新，请从头刷新'],
    ['discovery.blocked', '当前无法查看，请返回后重试'],
    ['discovery.retry', '重试'],
    ['discovery.end', '已经到底了'],
    ['discovery.no_rebate', '暂无返利'],
    ['discovery.fallback', '商品信息不可用'],
    ['discovery.filtered', '此筛选下暂无商品'],
    ['discovery.unavailable_item', '暂时无法查看该商品']
  ]);

  static text(key: string): string {
    return DiscoveryTexts.drafts.get(key) ?? SearchDraftTexts.text(key);
  }

  static format(key: string, variable: string, value: string): string {
    const vars: Map<string, string> = new Map<string, string>();
    vars.set(variable, value);
    const local = DiscoveryTexts.drafts.get(key);
    return local === undefined ? SearchDraftTexts.format(key, vars) : local.replace('{' + variable + '}', value);
  }
}
