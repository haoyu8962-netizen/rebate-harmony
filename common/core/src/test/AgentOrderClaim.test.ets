import { describe, expect, it } from '@ohos/hypium';
import { AgentClaimView, AgentController, AgentDeps, AgentDraftTexts, ApiRequest, ApiResult, ClaimCalendar,
  TransportFailure, TransportRequest, TransportResponse } from '../../Index';
import { TRig, META, SESSION, done, Wire } from './AgentTransportIntegration.test';

const TODAY: number = Date.parse('2026-12-20T00:10:00+08:00');
const DATE: string = '2026-12-17';
const CLAIMS: string = '/v1/orders/claims';
const ORDER: string = '{"claim_id":"test-claim","platform":"pdd","order_no":"112233","paid_date":"2026-12-17",'
  + '"status":"submitted","created_at":"2026-12-20T00:01:00+08:00","items":[]}';
const CARD: string = 'event: card\nid: 2\ndata: {"seq":2,"card_id":"c1","type":"claim_draft","schema_version":1,'
  + '"data":{"platform":"pdd","order_no":"11-2233","click_times":["2026-12-19T10:25:00+08:00"],'
  + '"evidence_summary":null,"submit_action":{"text_key":"agent.card.claim_draft.submit","action":"submit_claim"}},'
  + '"fallback_text":"order claim"}\n\n';

function claimResult(code: number, data: string = '{}'): TransportResponse {
  return TransportResponse.ok(code === 0 ? 200 : 422, {}, '{"code":' + code.toString()
    + ',"msg":"never-render-raw","data":' + data + ',"trace_id":"trace-test-claim000001"}');
}

class ClaimRig extends TRig {
  nowValue: number = TODAY;
  allowedPlatform: boolean = true;
  allowedOwner: boolean = true;
  rights: boolean = true;
  replies: TransportResponse[] = [];
  routes: string[] = [];

  async open(card: string = CARD, finish: boolean = true): Promise<AgentController> {
    this.rec.manual = true;
    this.fake.currentSessionId = SESSION;
    this.rec.respond = (request: TransportRequest): Promise<TransportResponse> | null => {
      if (!request.url.includes(CLAIMS)) {
        return null;
      }
      return Promise.resolve(this.replies.shift() ?? claimResult(0, ORDER));
    };
    const deps = new AgentDeps(this.identity, (): string => this.allowedOwner ? this.identity.key : 'other', this.gates.send);
    deps.contract = this.port;
    deps.conversation = this.port;
    deps.readGate = this.gates.read;
    deps.actionGate = this.gates.action;
    deps.timer = this.timer;
    const start = this.timer.now;
    deps.clock = (): number => this.nowValue + (this.timer.now - start);
    deps.cancelLedger = this.ledger;
    deps.allowed = (): boolean => this.rights;
    deps.claimPlatform = (platform: string): boolean => this.allowedPlatform && platform === 'pdd';
    deps.claimRequest = (request: ApiRequest): Promise<ApiResult> => this.client.request(request);
    deps.listTime = (_a: number, _b: number): string => 'at-1025';
    deps.open = (route: string): void => {
      this.routes.push(route);
    };
    const c = new AgentController(deps);
    c.setVisible(true);
    c.start();
    await this.pump(Math.max(50, this.fake.delayMs * 3 + 50));
    c.send(c.snapshot().page, 'private-order-message');
    await this.pump(50);
    this.rec.lastManual.headers();
    this.rec.lastManual.text(META + card + (finish ? done(3) : ''));
    await this.pump(50);
    return c;
  }

  view(c: AgentController): AgentClaimView {
    return c.snapshot().turns[0].cards[0].claim as AgentClaimView;
  }

  async submit(c: AgentController, view: AgentClaimView): Promise<void> {
    const pending = c.submitClaim(view);
    await this.pump(60);
    await pending;
  }
}

export default function agentOrderClaimTest(): void {
  describe('AgentOrderClaim', () => {
    it('claim_date_is_local_calendar_not_utc_or_a_guessed_default', 0, () => {
      expect(ClaimCalendar.day(TODAY)).assertEqual('2026-12-20');
      expect(ClaimCalendar.day(TODAY - 660000)).assertEqual('2026-12-19');
      expect(ClaimCalendar.valid('2026-02-29', '2026-12-20')).assertFalse();
      expect(ClaimCalendar.valid('2024-02-29', '2026-12-20')).assertTrue();
      expect(ClaimCalendar.valid('2026-12-21', '2026-12-20')).assertFalse();
      expect(ClaimCalendar.valid('2026-2-3', '2026-12-20')).assertFalse();
      expect(ClaimCalendar.selected(ClaimCalendar.picker(DATE))).assertEqual(DATE);
    });
    it('claim_sse_card_user_acceptance_signed_login_only_three_fields_one_write', 0, async () => {
      const rig = new ClaimRig();
      const c = await rig.open();
      const empty = rig.view(c);
      expect(empty.date).assertEqual('');
      expect(empty.today).assertEqual('2026-12-20');
      expect(empty.canSend).assertFalse();
      const card = c.snapshot().turns[0].cards[0];
      expect(card.lines[2].includes('at-1025')).assertTrue();
      expect(card.lines[2].includes('{')).assertFalse();
      expect(card.title).assertEqual(AgentDraftTexts.text('agent.card.claim_draft.title'));
      c.chooseClaimDate(empty, '2026-12-21');
      await c.submitClaim(empty);
      c.chooseClaimDate(empty, DATE);
      const ready = rig.view(c);
      expect(ready.canSend).assertTrue();
      expect(rig.rec.count(CLAIMS)).assertEqual(0);
      const first = c.submitClaim(ready);
      await c.submitClaim(ready);
      await rig.pump(60);
      await first;
      const wire = rig.rec.last(CLAIMS) as Wire;
      expect(wire.method).assertEqual('POST');
      expect(wire.body).assertEqual('{"platform":"pdd","order_no":"11-2233","paid_date":"2026-12-17"}');
      expect(wire.headers['Idempotency-Key'].length > 0).assertTrue();
      expect(wire.headers['Authorization'].startsWith('Bearer ')).assertTrue();
      expect(wire.headers['X-Sign'].length > 0).assertTrue();
      const saved = rig.view(c);
      expect(saved.record).assertEqual(AgentDraftTexts.text('claim.records.status.pending'));
      expect(saved.finished).assertTrue();
      await c.submitClaim(ready);
      await c.submitClaim(saved);
      expect(rig.rec.count(CLAIMS)).assertEqual(1);
      c.openClaimRecord(saved);
      expect(rig.routes[0]).assertEqual('FindOrder');
    });
    it('claim_card_rejects_unknown_action_and_server_prefilled_date', 0, async () => {
      const rig = new ClaimRig();
      const c = await rig.open(CARD.replace('agent.card.claim_draft.submit', 'agent.new_chat'));
      expect(rig.view(c) === null).assertTrue();
      const rig2 = new ClaimRig();
      const c2 = await rig2.open(CARD.replace('"evidence_summary":', '"paid_date":"2026-12-17","evidence_summary":'));
      expect(rig2.view(c2) === null).assertTrue();
      expect(rig2.rec.count(CLAIMS)).assertEqual(0);
    });
    it('claim_requires_member_and_finished_assistant_reply', 0, async () => {
      const guest = new ClaimRig(null);
      const c = await guest.open();
      expect(guest.view(c) === null).assertTrue();
      const rig = new ClaimRig();
      const streaming = await rig.open(CARD, false);
      expect(rig.view(streaming) === null).assertTrue();
      expect(rig.rec.count(CLAIMS)).assertEqual(0);
    });
    it('claim_stale_picker_hidden_tab_account_change_and_maintenance_are_inert', 0, async () => {
      const rig = new ClaimRig();
      const c = await rig.open();
      const view = rig.view(c);
      c.setVisible(false);
      c.setVisible(true);
      c.chooseClaimDate(view, DATE);
      expect(rig.view(c).date).assertEqual('');
      c.chooseClaimDate(rig.view(c), DATE);
      const ready = rig.view(c);
      rig.allowedPlatform = false;
      await c.submitClaim(ready);
      rig.allowedPlatform = true;
      rig.rights = false;
      await c.submitClaim(ready);
      rig.rights = true;
      rig.allowedOwner = false;
      await c.submitClaim(ready);
      expect(rig.rec.count(CLAIMS)).assertEqual(0);
    });
    it('claim_30202_reprompts_date_and_ignores_stale_submit_and_server_message', 0, async () => {
      const rig = new ClaimRig();
      rig.replies.push(claimResult(30202, '{"reason":"FACTOR_MISMATCH"}'));
      const c = await rig.open();
      c.chooseClaimDate(rig.view(c), '2026-12-18');
      const old = rig.view(c);
      await rig.submit(c, old);
      const retry = rig.view(c);
      expect(retry.message).assertEqual(AgentDraftTexts.text('error.30202.FACTOR_MISMATCH'));
      expect(retry.canPick).assertTrue();
      const key = (rig.rec.last(CLAIMS) as Wire).headers['Idempotency-Key'];
      c.chooseClaimDate(retry, DATE);
      await c.submitClaim(old);
      await rig.submit(c, rig.view(c));
      expect(rig.view(c).finished).assertTrue();
      expect((rig.rec.last(CLAIMS) as Wire).headers['Idempotency-Key'] !== key).assertTrue();
      expect(rig.rec.count(CLAIMS)).assertEqual(2);
    });
    it('claim_30205_loads_only_the_matching_record_and_never_resubmits', 0, async () => {
      const rig = new ClaimRig();
      rig.replies.push(claimResult(30205), claimResult(0, '{"items":['
        + ORDER.replace('112233', 'other').replace('submitted', 'approved') + ',' + ORDER + '],"next_cursor":null}'));
      const c = await rig.open();
      c.chooseClaimDate(rig.view(c), DATE);
      await rig.submit(c, rig.view(c));
      const saved = rig.view(c);
      expect(saved.finished && !saved.busy).assertTrue();
      expect(saved.message).assertEqual(AgentDraftTexts.text('error.30205'));
      expect(saved.record).assertEqual(AgentDraftTexts.text('claim.records.status.pending'));
      expect((rig.rec.last(CLAIMS) as Wire).method).assertEqual('GET');
      expect(rig.rec.count(CLAIMS)).assertEqual(2);
    });
    it('claim_daily_risk_and_closed_state_reset_on_next_shanghai_day', 0, async () => {
      for (const code of [30203, 30206]) {
        const rig = new ClaimRig();
        rig.replies.push(claimResult(code, '{"reason":"RISK_BLOCKED"}'));
        const c = await rig.open();
        c.chooseClaimDate(rig.view(c), DATE);
        await rig.submit(c, rig.view(c));
        const locked = rig.view(c);
        expect(locked.message).assertEqual(AgentDraftTexts.text(code === 30203 ?
          'error.30203.RISK_BLOCKED' : 'error.30206'));
        expect(locked.canSend || locked.canPick).assertFalse();
        rig.nowValue += 86400000;
        expect(rig.view(c).canSend).assertTrue();
        expect(rig.view(c).message).assertEqual('');
      }
    });
    it('claim_timeout_manual_same_key_retry_without_date_mutation', 0, async () => {
      const rig = new ClaimRig();
      rig.replies.push(TransportResponse.failed(TransportFailure.TIMEOUT));
      const c = await rig.open();
      c.chooseClaimDate(rig.view(c), DATE);
      await rig.submit(c, rig.view(c));
      const retry = rig.view(c);
      expect(retry.frozen && retry.canSend && !retry.canPick).assertTrue();
      const key = (rig.rec.last(CLAIMS) as Wire).headers['Idempotency-Key'];
      c.chooseClaimDate(retry, '2026-12-18');
      expect(rig.view(c).date).assertEqual(DATE);
      await rig.submit(c, retry);
      expect((rig.rec.last(CLAIMS) as Wire).headers['Idempotency-Key']).assertEqual(key);
      expect(rig.view(c).finished).assertTrue();
    });
    it('claim_mismatched_success_not_shown_as_claimed', 0, async () => {
      const rig = new ClaimRig();
      rig.replies.push(claimResult(0, ORDER.replace('112233', 'other-order')));
      const c = await rig.open();
      c.chooseClaimDate(rig.view(c), DATE);
      await rig.submit(c, rig.view(c));
      expect(rig.view(c).finished).assertFalse();
      expect(rig.view(c).record).assertEqual('');
    });
  });
}
