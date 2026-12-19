// APP-13s / HM-10s：分享页用到的新增业务组件取用入口——带分享序号的选择圈、素材大图预览。
// 单独成文件、不从 Index.ets 导出：Index.ets 的导出名集合由 l2skeleton K2 冻结（同 Brand.ets 的做法）。
// 页面用：import { ShareImageViewer, ShareViewerItem } from 'designsystem/Share'。
export { ShareOrderBadge } from './src/main/ets/components/Business';
export { ShareImageViewer, ShareViewerItem } from './src/main/ets/components/ShareViewer';
