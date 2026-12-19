/**
 * 03 §8.3。只对自有 SPA 的 #root 判空。脚本固定，不拼接网址、用户数据或令牌。
 * 0 代表没有渲染内容，1 代表有内容，2 代表无法判定。只允许明确的 0 触发重试。
 */
export class H5Screen {
  static readonly DELAY_MS: number = 3000;
  static readonly PROBE: string =
    '(function(){try{if(document.readyState==="loading"||document.hidden)return 2;' +
    'var root=document.getElementById("root");if(!root)return 0;' +
    'var count=0;function shown(el,depth){if(depth>128||++count>4096)throw 0;' +
    'var tag=el.tagName.toUpperCase();if(/^(SCRIPT|STYLE|TEMPLATE|NOSCRIPT|HEAD|META|LINK)$/.test(tag)' +
    '||el.hasAttribute("hidden"))return false;var style=window.getComputedStyle(el);' +
    'if(style.display==="none")return false;var visible=!/^(hidden|collapse)$/.test(style.visibility);' +
    'if(visible&&/^(IMG|SVG|CANVAS|PICTURE|VIDEO)$/.test(tag))return true;' +
    'for(var n=el.firstChild;n;n=n.nextSibling){if(++count>4096)throw 0;' +
    'if(n.nodeType===3&&visible&&(n.nodeValue||"").trim().length>0)return true;' +
    'if(n.nodeType===1&&shown(n,depth+1))return true;}return false;}' +
    'for(var e=root.firstElementChild;e;e=e.nextElementSibling){if(shown(e,0))return 1;}return 0;' +
    '}catch(err){return 2;}})()';

  private job: number = -1;
  private epoch: number = 0;
  private started: number = -1;
  private finished: number = -1;
  private readonly schedule: (work: () => void, delay: number) => number;
  private readonly cancel: (id: number) => void;

  constructor(schedule: (work: () => void, delay: number) => number =
    (work: () => void, delay: number): number => setTimeout(work, delay),
    cancel: (id: number) => void = (id: number): void => clearTimeout(id)) {
    this.schedule = schedule;
    this.cancel = cancel;
  }

  pause(): void {
    this.epoch++;
    this.started = -1;
    if (this.job >= 0) {
      this.cancel(this.job);
      this.job = -1;
    }
  }

  watch(generation: number, current: () => boolean, evaluate: () => Promise<string>, blank: () => void): void {
    if (generation < 0 || generation === this.finished || generation === this.started || !current()) {
      return;
    }
    this.pause();
    this.started = generation;
    const token: number = this.epoch;
    this.job = this.schedule((): void => {
      if (token !== this.epoch) {
        return;
      }
      this.job = -1;
      this.inspect(generation, token, current, evaluate, blank);
    }, H5Screen.DELAY_MS);
  }

  private async inspect(generation: number, token: number, current: () => boolean,
    evaluate: () => Promise<string>, blank: () => void): Promise<void> {
    try {
      if (current()) {
        const result: string = await evaluate();
        if (token === this.epoch && current() && (result === '0' || result === '1')) {
          this.finished = generation;
          if (result === '0') {
            blank();
          }
        }
      }
    } catch (_) {
      // Web 载体切换、JS 禁用或渲染进程退出时无法判断，不能据此中断页面。
    } finally {
      if (token === this.epoch) {
        this.started = -1;
      }
    }
  }
}
