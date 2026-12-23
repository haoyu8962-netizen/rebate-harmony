import { describe, expect, it } from '@ohos/hypium';
import { H5Screen } from '../../Index';
import { flush } from './NetworkTestRig';

class ScreenRig {
  active: boolean = true;
  jobs: (() => void)[] = [];
  stops: number[] = [];
  probes: number = 0;
  blanks: number = 0;
  delay: number = 0;
  readonly screen = new H5Screen((work: () => void, ms: number): number => {
    this.jobs.push(work);
    this.delay = ms;
    return this.jobs.length;
  }, (id: number): void => {
    this.stops.push(id);
  });

  start(id: number, reply: string = '0', wait: Promise<string> | null = null): void {
    this.screen.watch(id, (): boolean => this.active, (): Promise<string> => {
      this.probes++;
      return wait ?? Promise.resolve(reply);
    }, (): void => {
      this.blanks++;
    });
  }
}

export default function h5ScreenTest(): void {
  describe('H5Screen', () => {
    it('only_a_confirmed_blank_opens_retry_once_per_document', 0, async () => {
      const r = new ScreenRig();
      r.start(2);
      r.start(2);
      expect(r.delay).assertEqual(3000);
      expect(r.jobs.length).assertEqual(1);
      expect(r.probes).assertEqual(0);
      r.jobs[0]();
      await flush();
      r.start(2);
      expect(r.jobs.length).assertEqual(1);
      expect(r.blanks).assertEqual(1);
      r.start(3, '1');
      r.jobs[1]();
      await flush();
      expect(r.blanks).assertEqual(1);
      expect(r.probes).assertEqual(2);
    });
    it('hidden_covered_or_untrusted_pages_cannot_run_the_probe', 0, async () => {
      const r = new ScreenRig();
      r.active = false;
      r.start(1);
      expect(r.jobs.length).assertEqual(0);
      r.active = true;
      r.start(1);
      r.active = false;
      r.jobs[0]();
      await flush();
      expect(r.probes).assertEqual(0);
      expect(r.blanks).assertEqual(0);
    });
    it('late_old_document_cannot_override_a_new_document_or_account', 0, async () => {
      const r = new ScreenRig();
      r.start(1, '0', Promise.resolve('0'));
      r.jobs[0]();
      r.start(2, '1');
      r.jobs[1]();
      await flush();
      expect(r.blanks).assertEqual(0);
      expect(r.probes).assertEqual(2);
    });
    it('pause_cancels_the_timer_and_resume_gets_a_new_chance', 0, async () => {
      const r = new ScreenRig();
      r.start(2);
      r.screen.pause();
      r.jobs[0]();
      r.start(2);
      r.jobs[1]();
      await flush();
      expect(r.stops.join(',')).assertEqual('1');
      expect(r.probes).assertEqual(1);
      expect(r.blanks).assertEqual(1);
    });
    it('only_numeric_zero_can_report_white_screen', 0, async () => {
      const r = new ScreenRig();
      for (const value of ['2', 'null', '', '"0"', 'false', '{"code":0}']) {
        r.start(1, value);
        r.jobs[r.jobs.length - 1]();
        await flush();
      }
      expect(r.probes).assertEqual(6);
      expect(r.blanks).assertEqual(0);
    });
  });
}
