import { describe, expect, it } from '@ohos/hypium';
import { ClientEvent, ClientUsage } from '../../Index';

class UsageRig {
  pages: string[] = ['Home'];
  reads: number = 0;
  accepted: boolean = true;
  calls: string[] = [];
  readonly source: () => string[] = (): string[] => {
    this.reads++;
    return this.pages;
  };
  readonly usage = new ClientUsage((event: ClientEvent): boolean => {
    if (this.accepted) {
      this.calls.push(event.name + '/' + event.page);
    }
    return this.accepted;
  });

  start(): void {
    this.usage.attach(this.source);
    this.usage.foreground(true);
    this.usage.privacy(true);
    this.usage.deviceReady();
  }
}

export default function clientUsageTest(): void {
  describe('ClientUsage', () => {
    it('consent_and_registration_are_required_before_reading_the_stack', 0, () => {
      const r = new UsageRig();
      r.usage.attach(r.source);
      r.usage.foreground(true);
      r.usage.deviceReady();
      r.usage.shown();
      r.usage.privacy(true);
      r.usage.shown();
      expect(r.reads).assertEqual(0);
      r.pages = ['Me'];
      r.usage.deviceReady();
      expect(r.calls.join(',')).assertEqual('app_launch/Me,page_view/Me');
    });
    it('foreground_and_duplicate_stack_notifications_do_not_count_more_visits', 0, () => {
      const r = new UsageRig();
      r.start();
      r.usage.deviceReady();
      r.usage.shown();
      r.usage.foreground(false);
      const reads = r.reads;
      r.usage.shown();
      expect(r.reads).assertEqual(reads);
      r.usage.foreground(true);
      expect(r.calls.length).assertEqual(2);
    });
    it('tracks_tabs_push_and_pop_including_same_route_at_a_different_depth', 0, () => {
      const r = new UsageRig();
      r.start();
      r.pages = ['Me'];
      r.usage.shown();
      r.pages.push('ProductDetail');
      r.usage.shown();
      r.pages.push('ProductDetail');
      r.usage.shown();
      r.pages.pop();
      r.usage.shown();
      r.pages.pop();
      r.usage.shown();
      expect(r.calls.slice(2).join(',')).assertEqual('page_view/Me,page_view/ProductDetail,' +
        'page_view/ProductDetail,page_view/ProductDetail,page_view/Me');
    });
    it('unknown_route_and_params_never_become_event_fields', 0, () => {
      const r = new UsageRig();
      r.pages = ['Home?token=private'];
      r.start();
      r.pages = [];
      r.usage.shown();
      expect(r.calls.length).assertEqual(0);
    });
    it('withdrawal_forgets_the_visible_page_until_fresh_registration', 0, () => {
      const r = new UsageRig();
      r.start();
      const reads = r.reads;
      r.usage.privacy(false);
      r.pages = ['Search'];
      r.usage.shown();
      r.usage.deviceReady();
      r.usage.privacy(true);
      r.usage.shown();
      expect(r.reads).assertEqual(reads);
      r.pages = ['Home'];
      r.usage.deviceReady();
      expect(r.calls.slice(2).join(',')).assertEqual('app_launch/Home,page_view/Home');
    });
    it('late_detach_and_failed_queue_write_do_not_swallow_the_next_page', 0, () => {
      const r = new UsageRig();
      r.accepted = false;
      r.start();
      r.usage.attach((): string[] => ['OrderList']);
      r.usage.detach(r.source);
      r.accepted = true;
      r.usage.shown();
      expect(r.calls.join(',')).assertEqual('app_launch/OrderList,page_view/OrderList');
    });
  });
}
