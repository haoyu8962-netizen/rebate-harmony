import { describe, expect, it } from '@ohos/hypium';
import { AgentController, AgentDeps, ClientEvent } from '../../Index';
import { AgentStreamDiagnostics } from '../main/ets/agent/AgentStreamDiagnostics';
import { TRig, META, SESSION, delta, done, guideCard } from './AgentTransportIntegration.test';

class StreamRig extends TRig {
  allowedToRecord: boolean = true;

  async begin(): Promise<AgentController> {
    this.rec.manual = true;
    this.fake.currentSessionId = SESSION;
    const deps = new AgentDeps(this.identity, (): string => this.identity.key, this.gates.send);
    deps.contract = this.port;
    deps.conversation = this.port;
    deps.readGate = this.gates.read;
    deps.actionGate = this.gates.action;
    deps.timer = this.timer;
    deps.clock = (): number => this.timer.now;
    deps.cancelLedger = this.ledger;
    deps.allowed = (): boolean => true;
    deps.foreground = (): boolean => true;
    deps.streamDiagnosticVersion = (): string | null => this.allowedToRecord ? 'c4' : null;
    deps.track = (event: ClientEvent): void => {
      this.events.push(event);
    };
    const controller = new AgentController(deps);
    controller.setVisible(true);
    controller.start();
    await this.pump(Math.max(50, this.fake.delayMs * 3 + 50));
    controller.send(controller.snapshot().page, 'private-question');
    await this.pump(50);
    this.rec.lastManual.headers();
    return controller;
  }
}

export default function agentStreamDiagnosticsTest(): void {
  describe('AgentStreamDiagnostics', () => {
    it('gap_reports_only_the_first_missing_sequence_with_meta_and_no_text', 0, async () => {
      const rig = new StreamRig();
      const controller = await rig.begin();
      rig.rec.lastManual.text(META + delta(3, 'private-output') + delta(4, 'more-output'));
      await rig.pump();
      expect(rig.state(controller).status).assertEqual('incomplete');
      expect(rig.events.length).assertEqual(1);
      const event = rig.events[0];
      expect(event.name).assertEqual('agent_stream_seq_gap');
      expect(event.fields.get('config_version')).assertEqual('c4');
      expect(event.fields.get('expected')).assertEqual(2);
      expect(event.fields.get('received')).assertEqual(3);
      expect(event.fields.get('run_id')).assertEqual('019a0000-0000-7000-8000-000000000121');
      expect(event.fields.get('message_id')).assertEqual('019a0000-0000-7000-8000-000000000222');
      expect(event.fields.size).assertEqual(8);
    });
    it('oversize_before_meta_is_limited_and_has_no_invented_run', 0, async () => {
      const rig = new StreamRig();
      const c = await rig.begin();
      rig.rec.lastManual.text('event: card\nid: 1\ndata: ' + 'x'.repeat(71680) + '\n\n', [4096]);
      await rig.pump();
      expect(rig.state(c).status).assertEqual('limited');
      expect(rig.events.length).assertEqual(1);
      expect(rig.events[0].name).assertEqual('agent_stream_frame_too_large');
      expect(rig.events[0].fields.has('run_id')).assertFalse();
      expect(rig.events[0].fields.has('message_id')).assertFalse();
    });
    it('unknown_type_is_bounded_no_data_and_stream_continues', 0, async () => {
      const rig = new StreamRig();
      const c = await rig.begin();
      const type = 'new.type.' + 't'.repeat(70);
      rig.rec.lastManual.text(META + 'event: ' + type + '\nid: 2\ndata: {"secret":"private"}\n\n' +
        delta(3, 'visible') + done(4));
      await rig.pump();
      expect(rig.state(c).text).assertEqual('visible');
      expect(rig.events.length).assertEqual(1);
      expect(rig.events[0].name).assertEqual('agent_stream_unknown_event');
      expect(rig.events[0].fields.get('type')).assertEqual(type.substring(0, 64));
      expect(rig.events[0].fields.size).assertEqual(7);
    });
    it('limits_report_frames_cards_and_text_separately_without_changing_quota', 0, async () => {
      for (const reason of ['frames', 'cards', 'text']) {
        const rig = new StreamRig();
        const c = await rig.begin();
        let contents = META;
        if (reason === 'text') {
          contents += delta(2, 'a'.repeat(20001));
        } else if (reason === 'cards') {
          for (let i = 2; i <= 14; i++) {
            contents += guideCard(i, 'c' + String(i - 1));
          }
        } else {
          for (let i = 2; i <= 402; i++) {
            contents += delta(i, 'a');
          }
        }
        rig.rec.lastManual.text(contents, [8192]);
        await rig.pump();
        expect(rig.state(c).status).assertEqual('limited');
        if (reason === 'cards') {
          expect(rig.state(c).cards.length).assertEqual(12);
        } else if (reason === 'frames') {
          expect(rig.state(c).text.length).assertEqual(400);
        } else {
          expect(rig.state(c).text.length).assertEqual(0);
        }
        expect(rig.events.length).assertEqual(1);
        expect(rig.events[0].name).assertEqual('agent_stream_limit');
        expect(rig.events[0].fields.get('kind')).assertEqual(reason);
        expect(c.snapshot().quotaLeft === null).assertTrue();
      }
    });
    it('invalid_or_sensitive_event_name_and_bad_gap_are_never_forwarded', 0, () => {
      const d = new AgentStreamDiagnostics('', null, null);
      expect(d.unknown('https://untrusted.example/link?token=key').fields.get('type')).assertEqual('unknown');
      expect(d.gap(1, 1) === null).assertTrue();
      expect(d.gap(-1, 0) === null).assertTrue();
    });
    it('privacy_closed_while_streaming_drops_diagnostics', 0, async () => {
      const rig = new StreamRig();
      await rig.begin();
      rig.allowedToRecord = false;
      rig.rec.lastManual.text(META + delta(4, 'message'));
      await rig.pump();
      expect(rig.events.length).assertEqual(0);
    });
  });
}
