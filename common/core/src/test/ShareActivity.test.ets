import { describe, expect, it } from '@ohos/hypium';
import { ClientEvent, PhotoResult, PhotoSummary, ShareActivity } from '../../Index';

class ActivityRig {
  current: boolean = true;
  events: ClientEvent[] = [];
  activity = new ShareActivity((): boolean => this.current, (event: ClientEvent): void => {
    this.events.push(event);
  });
}

export default function shareActivityTest(): void {
  describe('ShareActivity', () => {
    it('generation_only_records_its_outcome', 0, () => {
      const r = new ActivityRig();
      r.activity.generated(false);
      r.activity.generated(true);
      expect(r.events[0].name).assertEqual('share_generate');
      expect(r.events[0].page).assertEqual('ProductShare');
      expect(r.events[0].fields.size).assertEqual(1);
      expect(r.events[0].fields.get('result')).assertEqual('failed');
      expect(r.events[1].fields.get('result')).assertEqual('success');
    });
    it('copy_records_only_a_kind', 0, () => {
      const r = new ActivityRig();
      r.activity.copied(true, true);
      r.activity.copied(true, false);
      r.activity.copied(false, true);
      for (const event of r.events) {
        expect(event.name).assertEqual('share_copy');
        expect(event.fields.size).assertEqual(1);
        expect(event.traceId === null && event.spm === null).assertTrue();
      }
      expect(r.events[0].fields.get('kind')).assertEqual('tpwd_only');
      expect(r.events[1].fields.get('kind')).assertEqual('link_only');
      expect(r.events[2].fields.get('kind')).assertEqual('full_text');
    });
    it('photos_include_only_counts_and_explicit_cancellation', 0, () => {
      const r = new ActivityRig();
      r.activity.saved(new PhotoSummary([]));
      r.activity.saved(new PhotoSummary([new PhotoResult(0, 'saved'), new PhotoResult(1, 'cancelled'),
        new PhotoResult(2, 'failed', 'timeout')]));
      expect(r.events.length).assertEqual(2);
      expect(r.events[0].name).assertEqual('share_save_images');
      expect(r.events[0].fields.size).assertEqual(4);
      expect(r.events[0].fields.get('total')).assertEqual(3);
      expect(r.events[0].fields.get('succeeded')).assertEqual(1);
      expect(r.events[0].fields.get('failed')).assertEqual(1);
      expect(r.events[0].fields.get('cancelled')).assertEqual(1);
      expect(r.events[1].fields.get('stage')).assertEqual('save_images');
    });
    it('observes_system_handoff_no_recipient_or_delivery', 0, () => {
      const r = new ActivityRig();
      r.activity.handedOff(true);
      r.activity.handedOff(false);
      r.activity.cancelReview();
      r.activity.cancelGeneration();
      expect(r.events[0].fields.get('handoff_channel')).assertEqual('system');
      expect(r.events[0].fields.get('result')).assertEqual('handed_off');
      expect(r.events[0].fields.size).assertEqual(2);
      expect(r.events[1].fields.get('result')).assertEqual('failed');
      expect(r.events[2].name).assertEqual('share_cancel');
      expect(r.events[2].fields.get('stage')).assertEqual('handoff');
      expect(r.events[3].fields.get('stage')).assertEqual('generate');
    });
    it('late_callbacks_after_account_change_or_disposal_are_dropped', 0, () => {
      const r = new ActivityRig();
      r.current = false;
      r.activity.generated(true);
      r.activity.copied(true, false);
      r.activity.saved(new PhotoSummary([new PhotoResult(0, 'cancelled')]));
      r.activity.handedOff(false);
      r.activity.cancelReview();
      r.activity.cancelGeneration();
      expect(r.events.length).assertEqual(0);
    });
  });
}
