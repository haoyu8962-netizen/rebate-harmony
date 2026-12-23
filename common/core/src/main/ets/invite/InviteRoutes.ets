/** 同一个原生邀请页的两种受守卫入口。只有 Link 接收深链；Backfill 必须经 App 内路由及手机号校验。 */
export class InviteRoutes {
  static readonly LINK: string = 'InviteLink';
  static readonly BACKFILL: string = 'InviteBackfill';

  static names(): string[] {
    return [InviteRoutes.LINK, InviteRoutes.BACKFILL];
  }

  static handles(name: string): boolean {
    return InviteRoutes.names().indexOf(name) >= 0;
  }
}
