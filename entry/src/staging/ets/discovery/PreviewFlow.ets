import { DirectoryGroup, DiscoveryTheme, PreviewCatalog, PreviewQuote } from './PreviewCatalog';
import { PreviewShelves, ShelfConfirmation } from './PreviewShelves';
import { PreviewSamples } from './PreviewSamples';

export class PreviewTile {
  readonly word: string;
  readonly ref: string;

  constructor(word: string, ref: string) {
    this.word = word;
    this.ref = ref;
  }
}

export class PreviewRow {
  readonly ref: string;
  readonly quote: PreviewQuote | null;
  readonly invalid: boolean;
  readonly title: string;

  constructor(ref: string, quote: PreviewQuote | null, invalid: boolean, title: string) {
    this.ref = ref;
    this.quote = quote;
    this.invalid = invalid;
    this.title = title;
  }
}

/** 每次交互生成界面快照。组件只读取快照，操作时仍核对当前可见引用与待确认项。 */
export class PreviewSnapshot {
  serial: number = 0;
  pane: string = 'categories';
  account: string = '';
  changed: boolean = false;
  groups: DirectoryGroup[] = [];
  group: DirectoryGroup | null = null;
  tiles: PreviewTile[] = [];
  searching: boolean = false;
  keyword: string = '';
  themes: DiscoveryTheme[] = [];
  theme: DiscoveryTheme | null = null;
  ascending: boolean = false;
  coupons: boolean = false;
  themeCount: number = 0;
  viewed: string[] = [];
  saved: string[] = [];
  invalid: string[] = [];
  editing: boolean = false;
  checked: string[] = [];
  pending: ShelfConfirmation | null = null;
  rows: PreviewRow[] = [];
  focus: PreviewQuote | null = null;
}

export class PreviewFlow {
  private serial: number = 0;
  private pane: string = 'categories';
  private account: string = '';
  private catalog: PreviewCatalog;
  private readonly shelves: PreviewShelves;
  private groupIndex: number = 0;
  private themeIndex: number = 0;
  private searching: boolean = false;
  private keyword: string = '';
  private ascending: boolean = false;
  private coupons: boolean = false;
  private focus: string = '';
  private changed: boolean = false;

  constructor(catalog: PreviewCatalog, shelves: PreviewShelves) {
    this.catalog = catalog;
    this.shelves = shelves;
  }

  setAccount(account: string, favorites: string[], viewed: string[]): void {
    this.account = account;
    this.shelves.selectAccount(account, favorites, viewed);
    this.focus = '';
    this.searching = false;
    this.keyword = '';
    this.serial++;
  }

  update(catalog: PreviewCatalog, changed: boolean): void {
    this.shelves.cancel();
    this.catalog = catalog;
    this.changed = changed;
    this.focus = '';
    this.serial++;
  }

  findWord(group: DirectoryGroup, word: string): PreviewTile | null {
    const refs: string[] = this.catalog.results(group, word);
    return word.length > 0 && refs.length > 0 ? new PreviewTile(word, refs[0]) : null;
  }

  private invalid(): string[] {
    return this.shelves.saved.filter(ref => this.catalog.invalid(ref));
  }

  snapshot(): PreviewSnapshot {
    const state: PreviewSnapshot = new PreviewSnapshot();
    state.serial = this.serial;
    state.pane = this.pane;
    state.account = this.account;
    state.changed = this.changed;
    state.groups = this.catalog.directory();
    state.group = state.groups[this.groupIndex] ?? state.groups[0] ?? null;
    if (state.group) {
      const group: DirectoryGroup = state.group;
      state.tiles = this.catalog.activeWords(group).map((word: string): PreviewTile =>
        new PreviewTile(word, this.catalog.results(group, word)[0]));
    }
    state.searching = this.searching;
    state.keyword = this.keyword;
    state.themes = this.catalog.themes;
    state.theme = state.themes[this.themeIndex] ?? null;
    state.ascending = this.ascending;
    state.coupons = this.coupons;
    state.viewed = this.shelves.history.filter(ref => this.catalog.get(ref) !== null);
    state.saved = this.shelves.saved;
    state.invalid = this.invalid();
    state.editing = this.shelves.managing;
    state.checked = this.shelves.selected;
    state.pending = this.shelves.confirmation;
    let refs: string[] = [];
    if (this.pane === 'categories' && this.searching && state.group) {
      refs = this.catalog.results(state.group, this.keyword);
    } else if (this.pane === 'themes' && state.theme) {
      state.themeCount = this.catalog.items(state.theme, false, false).length;
      refs = this.catalog.items(state.theme, this.coupons, this.ascending);
    } else if (this.pane === 'history') {
      refs = state.viewed;
    } else if (this.pane === 'favorites') {
      refs = state.saved;
    }
    state.rows = refs.map((ref: string) => new PreviewRow(ref, this.catalog.get(ref), this.catalog.invalid(ref), this.catalog.title(ref)));
    state.focus = refs.includes(this.focus) ? this.catalog.get(this.focus) : null;
    return state;
  }

  perform(before: PreviewSnapshot, action: string, value: string = ''): PreviewSnapshot {
    if (before.serial !== this.serial || before.account !== this.account) {
      return this.snapshot();
    }
    this.serial++;
    if (before.pending) {
      if (action === 'yes') {
        this.shelves.confirm(before.pending, this.invalid());
      } else if (action === 'no') {
        this.shelves.cancel();
      }
      return this.snapshot();
    }
    const live: PreviewSnapshot = this.snapshot();
    if (action === 'tab' && ['categories', 'themes', 'history', 'favorites'].includes(value)) {
      this.focus = '';
      this.pane = value;
      this.shelves.finish();
    } else if (action === 'open' && !live.editing && live.rows.some(row => row.ref === value && !!row.quote)) {
      this.focus = value;
      this.shelves.visit(value);
    } else if (action === 'close') {
      this.focus = '';
    } else if (action === 'save' && live.focus) {
      this.shelves.save(live.focus.ref);
    } else if (this.pane === 'categories') {
      if (action === 'section') {
        const index: number = live.groups.findIndex(g => g.title === value);
        if (index >= 0) {
          this.groupIndex = index;
          this.searching = false;
          this.keyword = '';
        }
      } else if (action === 'word' && (!value || live.tiles.some(tile => tile.word === value))) {
        this.searching = true;
        this.keyword = value;
      } else if (action === 'directory') {
        this.searching = false;
        this.keyword = '';
      }
    } else if (this.pane === 'themes') {
      if (action === 'theme') {
        const index: number = live.themes.findIndex(t => t.title === value);
        if (index >= 0) {
          this.themeIndex = index;
          this.coupons = false;
          this.ascending = false;
        }
      } else if (action === 'coupon') {
        this.coupons = !this.coupons;
      } else if (action === 'sort') {
        this.ascending = value === 'asc';
      }
    } else if (this.pane === 'history' && action === 'clear') {
      this.shelves.ask('clear');
    } else if (this.pane === 'favorites') {
      if (action === 'manage') {
        this.shelves.manage();
      } else if (action === 'done') {
        this.shelves.finish();
      } else if (action === 'toggle') {
        this.shelves.toggle(value);
      } else if (action === 'all') {
        this.shelves.toggleAll();
      } else if (action === 'remove') {
        this.shelves.ask('remove');
      } else if (action === 'invalid') {
        this.shelves.ask('invalid', value ? live.invalid.filter(ref => ref === value) : live.invalid);
      }
    }
    return this.snapshot();
  }

  dispose(): void {
    this.focus = '';
    this.account = '';
    this.shelves.dispose();
    this.serial++;
  }
}

export class PreviewFixture {
  static make(): PreviewFlow {
    const flow: PreviewFlow = new PreviewFlow(PreviewSamples.make(false), new PreviewShelves(PreviewSamples.refs()));
    PreviewFixture.select(flow, 'A');
    return flow;
  }

  static select(flow: PreviewFlow, account: string): void {
    if (account === 'A') {
      flow.setAccount('A', ['cream', 'lamp', 'nuts', 'retired'], ['oats', 'speaker']);
    } else if (account === 'B') {
      flow.setAccount('B', ['basket', 'mug'], []);
    }
  }
}
