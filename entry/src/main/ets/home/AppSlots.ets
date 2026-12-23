import { util } from '@kit.ArkTS';
import {
  ApiClient, ApiClientHomeContractPort, CardErrorDedupe, ClipboardController, CryptoKitDigest, EventDiagnostics,
  HomeAction, NativeRouteHosts, PrivacyState, RequestSigner, SlotItem, SlotReader, SlotRules
} from 'core';
import { ClientEvents, RouteSpec } from 'generated';
import { BuildVariant } from 'entry/ets/variant/BuildVariant';
import { AppClientCore } from '../clientcore/AppClientCore';
import { AppNetwork } from '../network/AppNetwork';
import { RcpShareImageFetcher } from '../network/PublicImages';
import { AppPrivacy } from '../privacy/AppPrivacy';
import { AppRouting } from '../routing/AppRouting';
import { NATIVE_ROUTE_HOSTS } from '../routing/NativeRouteHostNames';
import { AppUpdate } from '../update/AppUpdate';

/** HM-16 的页面资源。只在标记为可见且通过隐私闸门的窗口内访问。 */
export class AppSlots {
  private static readonly errors: CardErrorDedupe = new CardErrorDedupe();

  private static scope(): string {
    const client: ApiClient | null = AppNetwork.client;
    if (client === null || AppRouting.shared.privacyState !== PrivacyState.CONSENTED
      || !AppPrivacy.shared.credentialsReadable() || !AppNetwork.sessionIdentity().known
      || client.sessionScope() !== 'full' || AppUpdate.shared.belowMin) {
      return '';
    }
    return AppPrivacy.shared.consentCycle() + '|' + ClipboardController.scopeKey(client.captureScope());
  }

  private static report(page: string, kind: string, reason: string, schema: number, version: number): void {
    if (!AppSlots.errors.shouldSend(version, page, reason)) {
      return;
    }
    try {
      AppClientCore.shared.track(ClientEvents.sduiCardError(page === 'me' ? 'Me' : 'Search', kind, reason,
        EventDiagnostics.cardSchemaVersion(schema), EventDiagnostics.UNKNOWN,
        EventDiagnostics.configVersionOf(AppClientCore.shared.config), EventDiagnostics.UNKNOWN, schema, version));
    } catch (err) {
      // 诊断失败不影响其他入口。
    }
  }

  static make(page: string, visible: () => boolean): SlotReader {
    const hosts = new NativeRouteHosts(NATIVE_ROUTE_HOSTS);
    const rules = new SlotRules(AppRouting.shared.appVersionName, () => AppRouting.shared.placeholders.targets(),
      hosts.guard((name: string): RouteSpec | undefined => BuildVariant.routeSpec(name)));
    rules.report = AppSlots.report;
    const port = new ApiClientHomeContractPort((): ApiClient | null => AppNetwork.client);
    const reader = new SlotReader(page, port, rules, (): string => visible() ? AppSlots.scope() : '');
    reader.open = (action: HomeAction): void => {
      AppRouting.shared.openInApp(action.route, action.params);
    };
    let fetcher = new RcpShareImageFetcher();
    reader.cancelImages = (): void => {
      fetcher.close();
      fetcher = new RcpShareImageFetcher();
    };
    reader.image = async (item: SlotItem): Promise<string> => {
      const buffer = (await fetcher.read(item.picture, true)).body;
      if (buffer === null || buffer.byteLength > 512 * 1024) {
        return '';
      }
      const bytes = new Uint8Array(buffer);
      if (RequestSigner.hex(new CryptoKitDigest().sha256(bytes)) !== item.digest) {
        return '';
      }
      const type = item.picture.endsWith('.svg') ? 'svg+xml' : 'png';
      return 'data:image/' + type + ';base64,' + new util.Base64Helper().encodeToStringSync(bytes);
    };
    return reader;
  }
}
