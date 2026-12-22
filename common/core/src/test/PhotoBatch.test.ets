import { describe, expect, it } from '@ohos/hypium';
import { PublicPhotoUrl, PhotoAsset, PhotoBatch, PhotoBatchPort, PhotoResult, PhotoSummary, SavedPhotos } from '../../Index';
import { flush } from './NetworkTestRig';

class TestAlbum implements PhotoBatchPort {
  readonly source: string[] = [];
  readonly writes: string[] = [];
  readonly failures = new Map<number, string>();
  failedWrite: string = '';
  confirmed: number = 0;
  closed: number = 0;
  allowed: boolean = true;
  refuse: boolean = false;
  duplicate: boolean = false;
  hold: boolean = false;
  release: () => void = (): void => {};
  now: number = 0;
  duration: number = 0;

  prepare(index: number, _current: () => boolean): Promise<PhotoAsset> {
    this.now += this.duration;
    const failure = this.failures.get(index);
    return Promise.resolve(failure ? PhotoAsset.failed(failure) : new PhotoAsset('photo-' + index, 'png'));
  }

  async confirm(assets: PhotoAsset[]): Promise<string[]> {
    this.confirmed++;
    if (this.hold) {
      await new Promise<void>((done: () => void): void => { this.release = done; });
    }
    if (this.refuse) {
      return [];
    }
    const targets: string[] = [];
    for (const file of assets) {
      this.source.push(file.path);
      targets.push(this.duplicate ? 'duplicate' : 'album-' + file.path);
    }
    return targets;
  }

  write(asset: PhotoAsset, target: string, valid: () => boolean): Promise<boolean> {
    if (!valid()) {
      return Promise.resolve(false);
    }
    this.writes.push(target);
    return Promise.resolve(asset.path !== this.failedWrite);
  }

  close(): void {
    this.closed++;
  }

  batch(): PhotoBatch {
    return new PhotoBatch(this, (): boolean => this.allowed, (): number => this.now);
  }
}

export default function photoBatchTest(): void {
  describe('PhotoBatch', () => {
    it('photo_url_requires_public_domain_https_and_valid_labels', 0, () => {
      expect(PublicPhotoUrl.allowed('https://img.example.com:443/a.jpg?x=1')).assertTrue();
      expect(PublicPhotoUrl.allowed('https://a.b.cn/p.png')).assertTrue();
      for (const bad of ['http://bad.com', 'https://127.0.0.1/', 'https://[::1]/', 'https://localhost/',
        'https://x.localhost', 'https://x.localdomain/', 'https://x.internal/', 'https://x.local/img',
        'https://x.home.arpa', 'https://x.lan', 'https://x..com', 'https://-x.com', 'https://x.com\n',
        'https://x.com:8443', 'https://user:pass@cdn.example.com', 'https://cdn.example.com\\@x.com']) {
        expect(PublicPhotoUrl.allowed(bad)).assertFalse();
      }
    });

    it('photo_batch_select_order_one_prompt_partial_counts_and_status_contract', 0, async () => {
      const album = new TestAlbum();
      album.failures.set(1, 'decode_failed');
      album.failedWrite = 'photo-2';
      const result = await album.batch().save(4);
      expect(album.confirmed).assertEqual(1);
      expect(album.closed).assertEqual(1);
      expect(album.source.join(',')).assertEqual('photo-0,photo-2,photo-3');
      expect(result.succeeded).assertEqual(2);
      expect(result.failed).assertEqual(2);
      expect(result.cancelled).assertEqual(0);
      expect(result.key).assertEqual('share.save_images.partial');
      expect(result.vars().get('succeeded')).assertEqual('2');
      expect(result.items[1].reason).assertEqual('decode_failed');
      expect(result.items[2].index).assertEqual(2);
      expect(result.items[3].status).assertEqual('saved');
      const json = JSON.stringify(result);
      expect(json.includes('photo-')).assertFalse();
      expect(json.includes('album-')).assertFalse();
      expect(Object.keys(JSON.parse(json)).length).assertEqual(5);
    });

    it('photo_batch_zero_success_never_success_or_permission_if_all_downloads_failed', 0, async () => {
      const album = new TestAlbum();
      album.failures.set(0, 'too_large');
      album.failures.set(1, 'unsupported_type');
      const r = await album.batch().save(2);
      expect(album.confirmed + album.writes.length).assertEqual(0);
      expect(r.succeeded).assertEqual(0);
      expect(r.key).assertEqual('share.save_images.failed');
      expect(r.items[0].reason).assertEqual('too_large');
      expect(r.items[1].reason).assertEqual('unsupported_type');
    });

    it('photo_batch_user_cancels_or_system_returns_duplicate_destinations', 0, async () => {
      const album = new TestAlbum();
      album.refuse = true;
      const r = await album.batch().save(3);
      expect(r.cancelled).assertEqual(3);
      expect(r.succeeded).assertEqual(0);
      expect(album.writes.length).assertEqual(0);
      const broken = new TestAlbum();
      broken.duplicate = true;
      const bad = await broken.batch().save(2);
      expect(bad.failed).assertEqual(2);
      expect(broken.writes.length).assertEqual(0);
    });

    it('photo_batch_cancel_during_confirmation_drops_late_grants', 0, async () => {
      const album = new TestAlbum();
      album.hold = true;
      const batch = album.batch();
      const saving = batch.save(1);
      await flush();
      expect(album.confirmed).assertEqual(1);
      batch.cancel();
      const result = await saving;
      album.release();
      await flush();
      expect(result.cancelled).assertEqual(1);
      expect(album.closed).assertEqual(1);
      expect(album.writes.length).assertEqual(0);
    });

    it('photo_batch_rechecks_identity_and_overall_deadline', 0, async () => {
      const album = new TestAlbum();
      album.hold = true;
      const saving = album.batch().save(1);
      await flush();
      album.allowed = false;
      album.release();
      const r = await saving;
      expect(r.succeeded + album.writes.length).assertEqual(0);
      const slow = new TestAlbum();
      slow.duration = PhotoBatch.TOTAL_MS;
      const expired = await slow.batch().save(3);
      expect(expired.failed).assertEqual(3);
      expect(expired.items[0].reason).assertEqual('timeout');
      expect(slow.confirmed).assertEqual(0);
    });

    it('saved_photos_are_not_written_twice_and_failures_can_retry', 0, () => {
      const saved = new SavedPhotos();
      const urls = ['a', 'b', 'c'];
      expect(saved.pending(urls, [2, 0]).join(',')).assertEqual('2,0');
      saved.record(['c', 'a'], new PhotoSummary([new PhotoResult(0, 'saved'), new PhotoResult(1, 'failed', 'timeout')]));
      expect(saved.pending(urls, [2, 0, 1]).join(',')).assertEqual('0,1');
      saved.record(['a', 'b'], new PhotoSummary([new PhotoResult(0, 'saved'), new PhotoResult(1, 'cancelled')]));
      expect(saved.pending(urls, [0, 2]).length).assertEqual(0);
      expect(saved.pending(urls, [1]).length).assertEqual(1);
      expect(saved.pending(['x', 'b', 'x'], [2, 0, 1]).join(',')).assertEqual('2,1');
    });

    it('photo_batch_all_success_and_no_unbounded_work', 0, async () => {
      const album = new TestAlbum();
      const r: PhotoSummary = await album.batch().save(9);
      expect(r.succeeded).assertEqual(9);
      expect(r.key).assertEqual('share.saved');
      expect(r.vars().get('n')).assertEqual('9');
      expect((await album.batch().save(11)).total).assertEqual(0);
      expect(album.writes.length).assertEqual(9);
    });
  });
}
