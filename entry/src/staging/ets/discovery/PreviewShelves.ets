/** 仅保存样例商品引用。每个预览实例与账号有独立的足迹和收藏，不连接登录态、磁盘、埋点或服务。 */
class Shelf {
  favorites: string[] = [];
  viewed: string[] = [];
}

export class ShelfConfirmation {
  readonly kind: string;
  readonly targets: string[];

  constructor(kind: string, targets: string[]) {
    this.kind = kind;
    this.targets = targets.slice();
  }
}

export class PreviewShelves {
  private readonly accounts: Map<string, Shelf> = new Map<string, Shelf>();
  private readonly references: string[];
  private current: Shelf | null = null;
  private pending: ShelfConfirmation | null = null;
  private checked: string[] = [];
  private editing: boolean = false;
  private disposed: boolean = false;

  constructor(references: string[]) {
    this.references = references.slice();
  }

  selectAccount(sample: string, favorites: string[], viewed: string[]): void {
    if (this.disposed) {
      return;
    }
    this.finish();
    this.current = null;
    if (!sample) {
      return;
    }
    let shelf: Shelf | undefined = this.accounts.get(sample);
    if (!shelf) {
      shelf = new Shelf();
      shelf.favorites = this.allowed(favorites);
      shelf.viewed = this.allowed(viewed);
      this.accounts.set(sample, shelf);
    }
    this.current = shelf;
  }

  private allowed(refs: string[]): string[] {
    return refs.filter((ref: string, index: number): boolean => this.references.includes(ref) && refs.indexOf(ref) === index);
  }

  get history(): string[] {
    return this.current?.viewed.slice() ?? [];
  }

  get saved(): string[] {
    return this.current?.favorites.slice() ?? [];
  }

  get selected(): string[] {
    return this.checked.slice();
  }

  get managing(): boolean {
    return this.editing;
  }

  get confirmation(): ShelfConfirmation | null {
    return this.pending;
  }

  visit(ref: string): void {
    if (this.current && this.references.includes(ref) && !this.pending) {
      this.current.viewed = [ref].concat(this.current.viewed.filter(r => r !== ref));
    }
  }

  save(ref: string): void {
    if (this.current && !this.editing && !this.pending && this.references.includes(ref)
      && !this.current.favorites.includes(ref)) {
      this.current.favorites.unshift(ref);
    }
  }

  manage(): void {
    if (this.current && !this.pending && this.current.favorites.length > 0) {
      this.editing = true;
    }
  }

  toggle(ref: string): void {
    if (this.editing && !this.pending && this.saved.includes(ref)) {
      this.checked = this.checked.includes(ref) ? this.checked.filter(r => r !== ref) : this.checked.concat([ref]);
    }
  }

  toggleAll(): void {
    if (this.editing && !this.pending) {
      this.checked = this.checked.length === this.saved.length ? [] : this.saved;
    }
  }

  ask(kind: string, invalid: string[] = []): void {
    if (!this.current || this.pending) {
      return;
    }
    let targets: string[] = [];
    if (kind === 'clear') {
      targets = this.history;
    } else if (kind === 'invalid') {
      targets = this.saved.filter(ref => invalid.includes(ref));
    } else if (kind === 'remove' && this.editing) {
      targets = this.saved.filter(ref => this.checked.includes(ref));
    }
    if (targets.length) {
      this.pending = new ShelfConfirmation(kind, targets);
    }
  }

  cancel(): void {
    this.pending = null;
  }

  confirm(ticket: ShelfConfirmation, invalidNow: string[]): boolean {
    if (!this.current || ticket !== this.pending) {
      return false;
    }
    this.pending = null;
    if (ticket.kind === 'invalid' && ticket.targets.some(ref => !invalidNow.includes(ref))) {
      return false;
    }
    if (ticket.kind === 'clear') {
      this.current.viewed = [];
    } else {
      this.current.favorites = this.current.favorites.filter(ref => !ticket.targets.includes(ref));
    }
    this.finish();
    return true;
  }

  finish(): void {
    this.checked = [];
    this.editing = false;
    this.cancel();
  }

  dispose(): void {
    this.finish();
    this.current = null;
    this.accounts.clear();
    this.disposed = true;
  }
}
