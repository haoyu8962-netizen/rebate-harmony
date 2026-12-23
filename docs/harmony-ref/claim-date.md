# 订单找回的付款日期

本机 API 24，最低 API 20。核对了 DevEco Studio 随附的 `sdk/default/openharmony/ets/api/@ohos.arkui.UIContext.d.ts` 和 `ets/component/date_picker.d.ts`，参见华为 [日期滑动选择器弹窗](https://developer.huawei.com/consumer/cn/doc/harmonyOS-references/ts-methods-datepicker-dialog/) 与 [UIContext](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-apis-uicontext-uicontext)。

- 从当前组件的 `getUIContext().showDatePickerDialog(options)` 打开系统弹窗。使用 `end` 限定到按服务端时钟换算的上海当日，已有选择时按上次的日历日期定位。只使用公历日历。
- 只在 `onDateAccept(value: Date)` 取本地年月日。滑动、返回、取消、初次渲染都不采集日期。作为纯日期提交，不能把选中值转 UTC 后截断。显示后换号、会话变动、卡片重建要重新检查归属。
- 确定日期只更新卡片。另点提交按钮才调用已登记的 `createOrderClaim`，不向 AI 发送付款日。
