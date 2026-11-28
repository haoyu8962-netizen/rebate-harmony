// 放行样例（HM-17，D10-3742 Q2）：HM-LINT-4 只放行这个完整仓库相对路径里的 Alibc 初始化，本文件不报。
// tools/ci/hm17/test_hm17.py 核对：本目录 lint 的报告里没有本文件；本文件单独放进空目录时 lint 以 0 退出。
declare class Alibc {
  static init(option: object): Promise<boolean>;
}

declare class AlibcModule {
  readonly Alibc: typeof Alibc;
}

export async function initQualified(ns: AlibcModule): Promise<boolean> {
  return await ns.Alibc.init({});
}

export function initBare(): Promise<boolean> {
  return Alibc.init({});
}
