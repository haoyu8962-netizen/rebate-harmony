// 生成物，禁止手改；来源 contract.lock（tools/codegen/gen.py 生成）

// apps.json → 鸿蒙安装检测的查询项（FU-HM-PDD-INSTALLED；03 §4.5、BR-ATTR-27 ①）。
// 只收 status 为 verified 且鸿蒙 query_schemes 非空的目标；candidate 的值不进来（未核实的 scheme 不声明、不检测，
// 安装状态一律 unknown，G05）。同一份清单由 gen.py 写进 entry/src/main/module.json5 的 querySchemes（canOpenLink 前提）。

export class AppQueries {
  /** 鸿蒙：平台键 → 用于 bundleManager.canOpenLink 的 scheme（不含 ://）。没有的平台 = 无查询项。 */
  static readonly HARMONY_SCHEMES: Record<string, string[]> = {};
}
