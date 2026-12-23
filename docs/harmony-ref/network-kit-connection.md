# Network Kit：默认网络监听（`@kit.NetworkKit` 的 `connection`）

只在 `entry/src/main/ets/network/NetworkRecoveryMonitor.ets` 用，目的是网络恢复时提前补一次设备注册（BR-ID-11）。
出处：DevEco 自带 SDK `sdk/default/openharmony/ets/api/@ohos.net.connection.d.ts`。

| 接口 | 最低 API | 权限 | 说明 |
| --- | --- | --- | --- |
| `getDefaultNetSync(): NetHandle` | 9 | `ohos.permission.GET_NETWORK_INFO` | `netId` 为 0 表示没有默认网络 |
| `createNetConnection(): NetConnection` | 8 | 无 | 不传参数即默认网络 |
| `getNetCapabilitiesSync(NetHandle): NetCapabilities` | 11 | `ohos.permission.GET_NETWORK_INFO` | 只看 `networkCap` 里有没有 `NET_CAPABILITY_VALIDATED`（系统确认能上网） |
| `NetConnection.on('netAvailable' / 'netLost' / 'netCapabilitiesChange', …)` | 8 | 无 | 在 `register` 之前挂上 |
| `NetConnection.register(AsyncCallback<void>)` | 8 | `ohos.permission.GET_NETWORK_INFO` | 同一个对象只能注册一次（2101008 已存在） |
| `NetConnection.unregister(AsyncCallback<void>)` | 8 | 无 | 撤回同意时停止监听；再开始要新建对象 |

- 错误码：201 没有权限，2100002 连不上服务，2100003 系统内部错误，2101008 回调已存在，2101022 请求数超限。任何一种都只记日志，设备注册照常按退避重试。
- `GET_NETWORK_INFO` 为 normal、system_grant：安装时授予，不弹窗。
- 注册后系统会不会立刻回调一次当前网络，接口定义没有写明；实现按两种情况都成立来写（起始值取 `getDefaultNetSync`，已联网时的首次回调不算恢复）。真机未测。
