// HM-17（TB-APP-AUTH-HM）plan §4.7 / §7.2，D10-3742 Q5：EntryAbility 收到的 want 要不要先交给百川 SDK（纯函数 BaichuanWant）。
// - 热启动（onNewWant）：授权回跳、SDK 已就绪才交给 SDK；SDK 没就绪、别的 want 不交；
// - 冷启动（onCreate）：一律不交给 SDK（授权途中进程被回收后的回跳接不上），交现有路由；现有 DeepLinkParser 不认这个 scheme。
// 回跳前缀由调用方给（真绑定里才有这个串，core 编进 Release，见 BaichuanWant 注释）；这里用测试自己的常量。
// w04 钉的是现有路由行为（骨架上就绿），其余由断言变红。
import { describe, it, expect } from '@ohos/hypium';
import { BaichuanWant, DeepLinkConfig, DeepLinkParser } from '../../Index';

const PREFIX: string = 'taobaooauth';
const AUTH_BACK: string = 'taobaooauth12345678://oauth?top_auth_code=fixture-code&state=x';
const AUTH_BACK_UPPER: string = 'TaobaoOAuth12345678://oauth?top_auth_code=fixture-code';

export default function baichuanWantTest() {
  describe('BaichuanWant', () => {
    it('w01_auth_back_scheme_is_recognized_by_scheme_prefix_only', 0, () => {
      expect(BaichuanWant.isAuthBack(AUTH_BACK, PREFIX)).assertTrue();
      expect(BaichuanWant.isAuthBack(AUTH_BACK_UPPER, PREFIX)).assertTrue();
      expect(BaichuanWant.isAuthBack('couli-debug://r/Search?q=a', PREFIX)).assertFalse();
      expect(BaichuanWant.isAuthBack('https://l.example.test/r/Search', PREFIX)).assertFalse();
      // scheme 里只是包含、不是以它开头的不算
      expect(BaichuanWant.isAuthBack('xtaobaooauth1://oauth', PREFIX)).assertFalse();
      // query 里出现不算
      expect(BaichuanWant.isAuthBack('couli-debug://r/Search?q=taobaooauth1://x', PREFIX)).assertFalse();
      // 没有 scheme 分隔的不算
      expect(BaichuanWant.isAuthBack('taobaooauth12345678', PREFIX)).assertFalse();
      expect(BaichuanWant.isAuthBack('', PREFIX)).assertFalse();
      expect(BaichuanWant.isAuthBack(undefined, PREFIX)).assertFalse();
      // 前缀为空（桩没有回跳 scheme）：什么都不算
      expect(BaichuanWant.isAuthBack(AUTH_BACK, '')).assertFalse();
    });

    it('w02_hot_start_auth_back_goes_to_sdk_only_when_ready', 0, () => {
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, false, true)).assertTrue();
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, false, false)).assertFalse();
    });

    it('w03_cold_start_never_goes_to_sdk', 0, () => {
      // 冷启动：即使 SDK 已就绪（正常不会发生，防御）也不转
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, true, true)).assertFalse();
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, true, false)).assertFalse();
      // 热启动的对照（证明 w03 不是因为恒为 false 才绿）
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, false, true)).assertTrue();
    });

    it('w04_existing_router_ignores_auth_back_in_every_build', 0, () => {
      // 冷启动的回跳交现有路由：Release（couli）与 Debug / Staging（couli-debug）都解析不出路由，只打「deep link ignored」
      expect(DeepLinkParser.parse(AUTH_BACK, DeepLinkConfig.EMPTY) === null).assertTrue();
      expect(DeepLinkParser.parse(AUTH_BACK, new DeepLinkConfig(['couli'], [])) === null).assertTrue();
      expect(DeepLinkParser.parse(AUTH_BACK, new DeepLinkConfig(['couli-debug'], ['l.example.test'])) === null).assertTrue();
    });

    it('w05_hot_start_other_wants_are_not_given_to_sdk', 0, () => {
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, PREFIX, false, true)).assertTrue();
      expect(BaichuanWant.forwardToSdk('couli-debug://r/Search?q=a', PREFIX, false, true)).assertFalse();
      expect(BaichuanWant.forwardToSdk('', PREFIX, false, true)).assertFalse();
      expect(BaichuanWant.forwardToSdk(undefined, PREFIX, false, true)).assertFalse();
      expect(BaichuanWant.forwardToSdk(AUTH_BACK, '', false, true)).assertFalse();
    });
  });
}
