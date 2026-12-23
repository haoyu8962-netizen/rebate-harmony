/**
 * SearchRows 和持久化锚点仍以商品为单位，List 以物理行计数。
 * 通知、缓存提示、空态、推荐标题和页脚永远各占一行。奇数尾行没有虚拟商品。
 */
export class SearchResultLayout {
  readonly leading: number;
  readonly count: number;
  readonly columns: number;
  readonly placementRows: number;

  constructor(leading: number, count: number, columns: number, placementRows: number = 0) {
    this.placementRows = placementRows;
    this.leading = leading;
    this.count = count;
    this.columns = columns;
  }

  physical(logical: number): number {
    if (logical < this.leading) {
      return logical + this.placementRows;
    }
    const index: number = logical - this.leading;
    return this.placementRows + (index < this.count ? this.leading + Math.floor(index / this.columns)
      : this.leading + Math.ceil(this.count / this.columns) + index - this.count);
  }

  /** 置顶位是独立物理行，不参与商品编号、滚动锚点、比价和返利说明计算。 */
  logical(physical: number, end: boolean = false): number {
    const row = physical - this.placementRows;
    if (row < this.leading) {
      return row;
    }
    const index: number = row - this.leading;
    if (index >= Math.ceil(this.count / this.columns)) {
      return this.leading + this.count + index - Math.ceil(this.count / this.columns);
    }
    return this.leading + Math.min(this.count - 1, index * this.columns + (end ? this.columns - 1 : 0));
  }
}
