import { PhotoSummary } from '../share/PhotoBatch';
import { BridgeCall, BridgeResult } from './BridgeHost';
import { BridgeCode } from './BridgeProtocol';
import { BridgeJson } from './BridgeSchema';

/** 原生回执只回答本次调用的结果。BridgeHost 已在此之前校验 schema、权限、手势与目标限制。 */
export class BridgeDevice {
  static flag(name: string, value: boolean): BridgeResult {
    const out: BridgeJson = {};
    out[name] = value;
    return BridgeResult.okObject(out);
  }

  static images(result: PhotoSummary | null): BridgeResult {
    if (result === null || result.total < 1 || result.total > 9) {
      return BridgeResult.fail(BridgeCode.NATIVE_ERROR);
    }
    const code = result.succeeded > 0 ? BridgeCode.OK :
      (result.cancelled === result.total ? BridgeCode.CANCELLED : BridgeCode.NATIVE_ERROR);
    return new BridgeResult(code, JSON.stringify(result));
  }

  static previewIndex(call: BridgeCall): number {
    const urls = call.params['urls'] as string[];
    const index = (call.params['index'] as number | undefined) ?? 0;
    return Number.isInteger(index) && index >= 0 && index < urls.length ? index : -1;
  }

  /** 调用者不可以自行指定另一款应用。目标没有已验证的 scheme 时禁止猜测。 */
  static declaredScheme(url: string, schemes: string[] | undefined): boolean {
    const match = /^([a-z][a-z0-9+.-]*):\/\/[^\s\\]+$/i.exec(url);
    if (schemes === undefined || match === null || /[\s\\\u0000-\u001F]/.test(url)) {
      return false;
    }
    const scheme = match[1].toLowerCase();
    return !['file', 'data', 'javascript', 'http', 'https', 'intent', 'couli'].includes(scheme)
      && schemes.includes(scheme);
  }

  static app(opened: boolean, installed: string): BridgeResult {
    const data: BridgeJson = {};
    data['opened'] = opened;
    data['installed'] = installed;
    return BridgeResult.okObject(data);
  }
}
