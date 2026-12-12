# App 复用、保活与共享组件生命周期的行业对齐

> 行业核查日期：2026-09-15；本项目状态更新：2026-10-28。
>
> 范围：以微信公开契约为主要基准，使用抖音及支付宝中国版官方文档交叉验证。支付宝引用 `AlipayDocs/open-docs` 官方源仓库，不以 IAP 英文产品线代替中国版契约。微信网页读取失败后，通过只读 HTTP 请求核验了官网正文。没有重新搜索 DDM 官方代码，也没有修改 SDK。
>
> 本文区分已公开的共同模式、微信特定规则，以及保持现有 `MiniApp.componentFactory` 协议时的映射建议。后者不是声称各平台内部采用相同的类或缓存键。
>
> 2026-09-16 本项目范围更新：暂不考虑 reLaunch 及隐式清栈，以下相关内容仅保留为行业事实；SDK、页面映射与验收要求的设计记录集中于 [SDK 契约草案](mini-app-sdk-contract-draft.md)，相关契约已确认并迁移。现行接入与实现范围见 [SDK README](../../pkgs/mini_app_sdk/README.md)，当前工具与独立服务端的实现和命令见 [mini_app_tool README](../../pkgs/mini_app_tool/README.md)。

## 1. 可以直接采用的共同模式：复用存活运行，而不是每次打开都创建 App

三个平台都将未销毁运行从后台回到前台称为热启动；冷启动才重新初始化。支付宝明确热启动触发 `onShow`、不再次触发 `onLaunch`，微信与抖音的 App 文档给出同类生命周期区分。[微信运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[微信 App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html)、[抖音运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[支付宝运行机制](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E8%BF%90%E8%A1%8C%E6%9C%BA%E5%88%B6.md)

这提供了可直接沿用的运行模型：

| 情况 | 行业公开行为 | 本项目可采用的语义 |
| --- | --- | --- |
| 目标运行仍存活 | 恢复已有运行，不重新初始化 App | 复用原 App / session 及其业务状态 |
| 目标运行已销毁 | 冷启动，重新初始化 | 创建新的 App / session，不复用已关闭对象 |
| 只有代码包缓存，没有运行实例 | 包缓存与运行状态是不同层次 | 可以无网络下载地冷启动，不将 `.fma` 命中误判为 App 已存在 |

前两行依据上述冷热启动定义；包缓存与运行初始化的区别也由支付宝将下载缓存与冷热启动分开说明直接支持。[支付宝运行机制](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E8%BF%90%E8%A1%8C%E6%9C%BA%E5%88%B6.md)

微信 `getApp()` 的唯一性和抖音“页面共享 App”的说明，限定的是该小程序运行内部的 App。它们不是“整个宿主中，无论账号、运行版本、插件上下文，都共用一个对象”的保证。框架可以在自己的运行范围内维护可恢复 App；具体索引结构是实现，不应包装成厂商公开算法。[微信 getApp](https://developers.weixin.qq.com/miniprogram/dev/reference/api/getApp.html)、[抖音 App](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/miniapp-framework/logic-layer/start-app)

## 2. 复用 App 不等于无条件恢复旧页面

微信的默认规则是：热进入不带 `path` 时恢复原浏览状态；带 `path` 时通过 `autoReLaunch` 重建目标页。其路由文档特别说明，`reLaunch/autoReLaunch` 销毁 Page，但不重新启动 AppService，也不重置 JS 全局状态。因此完全可以同时发生“复用 App/globalData”和“销毁旧页面栈”。这是行业资料，不是所有入口的跨平台保证；2026-09-16 已确认不将这种清栈行为纳入本期。[微信运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[微信页面路由](https://developers.weixin.qq.com/miniprogram/dev/framework/app-service/route.html)

支付宝的 App 文档说明：后台实例被 scheme 或二维码唤起时，应在 `onShow` 接收新的入口参数；其跨小程序打开文档进一步明确，A → B → 已存在的 A 会回到 A，提供 `path` 会清理 A 的旧页面后打开目标页。这支持“运行复用”和“页面处理”分开，而非证明所有平台、所有入口都采用完全相同的恢复算法。[支付宝 App](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E5%85%A8%E5%B1%80%E9%85%8D%E7%BD%AE/app.js%20%E6%B3%A8%E5%86%8C%E5%B0%8F%E7%A8%8B%E5%BA%8F.md)、[支付宝 navigateToMiniProgram](https://github.com/AlipayDocs/open-docs/blob/main/mini/api/%E5%BC%80%E6%94%BE%E8%83%BD%E5%8A%9BAPI/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E7%9B%B8%E4%BA%92%E8%B7%B3%E8%BD%AC/my.navigateToMiniProgram.md)

微信更新机制还将缓存更新与运行版本切换分开：冷启动可能先使用旧缓存并异步准备新包，准备完成后可在下次冷启动或通过重启更新应用。不能因发现新 release 就把存活 App 的状态、工厂和资源悄悄换成另一版本。[微信更新机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/update-mechanism.html)

本项目保持“热恢复沿用当前 session 的版本；新运行才进入选版流程”，但不因此采用隐式清栈。无 reLaunch 时的 push、显式相同 appId 与根页返回分别记录于 [SDK 草案 B1、B2](mini-app-sdk-contract-draft.md#9-设计确认清单与下一阶段门槛)，两组已确认并迁移；App 复用与具体页面契约仍是不同层次。

## 3. 关闭界面先隐藏，资源回收由平台控制

微信、抖音和支付宝都说明：用户关闭小程序界面，通常先进入后台，而不是当场销毁运行；后台时长或资源压力会促使后续回收。可以直接采用这一共同分层，不必把“最后一个可见页面消失”定义为必须立即 `close()`。[微信运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[抖音运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[支付宝运行机制](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E8%BF%90%E8%A1%8C%E6%9C%BA%E5%88%B6.md)

具体时间并不统一：微信当前说明后台约 5 秒进入挂起、长时间未返回（当前写 30 分钟）可销毁；抖音当前写后台 5 分钟后回收，支付宝 App 文档也给出 5 分钟及资源条件。它们是各宿主策略，不是自研协议必须复制的 TTL；微信停止 JS 执行的挂起机制，也不能直接当作 Flutter DDM 已具备的能力。[微信运行机制](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)、[抖音运行时](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/tutorial/runtime)、[支付宝 App](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/framework/%E5%B0%8F%E7%A8%8B%E5%BA%8F%E5%85%A8%E5%B1%80%E9%85%8D%E7%BD%AE/app.js%20%E6%B3%A8%E5%86%8C%E5%B0%8F%E7%A8%8B%E5%BA%8F.md)

`onHide` 是前台转后台事件，不是析构回调。微信还明确指出，宿主被系统直接杀死等情况下，连保存退出状态的 `onSaveExitState` 都可能不调用。因此不能把可靠持久化只放在隐藏或销毁回调中，也不能承诺系统终止前一定运行或等待 `MiniApp.close()`。[微信 App](https://developers.weixin.qq.com/miniprogram/dev/reference/api/App.html)、[微信运行机制：退出状态](https://developers.weixin.qq.com/miniprogram/dev/framework/runtime/operating-mechanism.html)

对应项目的最小适配建议：

- 界面隐藏产生应用隐藏事件；runtime 可以保留 App 与内存状态供热恢复。
- runtime 决定结束某次运行时，在仍有执行机会的正常路径调用 `close()` 并释放该运行的引用；系统终止不作回调保证。
- 无引用仅表示可回收，不等于业务必须立即关闭；内存预算、闲置时间和缓存淘汰由宿主内部控制。
- 保留隐藏页面也意味着保留其资源引用。若要回收整个运行，应先结束其页面和操作；仍被其他有效消费者使用的组件资源不能被错误释放。
- App 内存保活、安装包磁盘缓存和持久化用户数据是不同的存储层；结束 App 不要求删除所有缓存。

这些是对上述行业模式的项目映射，不是新增业务手动 active/inactive 或引用计数接口；内部回收顺序和资源所有权仍由框架负责。

## 4. 插件不等于“独立打开的提供方 App 的同一个实例”

三家的可嵌入 UI 能力支持以下公开边界：

- 微信插件不能独立运行，代码随使用者小程序下载并运行；开发者公开组件、页面和 JS 接口。插件与小程序之间有独立的数据边界，可通过明确导出通信，并不默认共享任意业务状态。[微信插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/)、[微信开发插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html)
- 支付宝插件有独立业务上下文，与使用者的上下文隔离；它可以公开嵌入组件、页面和接口。“独立应用”同时描述其发布与业务边界，不代表它与另一份独立打开的小程序天然共用内存对象。[支付宝插件介绍](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md)
- 抖音行业插件也必须嵌入小程序，不能独立运行。该能力当前主要承载平台提供的行业服务，不应泛化为任意业务 App 相互借出其运行对象。[抖音行业插件介绍](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro)

因此，不能用“普通 App 热启动复用”推导“所有使用方中的 A 组件，都共享用户独立打开的 A App”。现有 `MiniApp.componentFactory` 将独立页面与可嵌入 UI 放进同一个业务协议，是本项目扩展；行业没有一个可原样照搬的同名对象规则。[现有 UI 复用调研](mini-app-cross-app-ui-reuse.md)、[框架 App 协议](flutter-ddm-mini-app-framework-design.md#7-简化的-app-与共享组件协议)

最接近插件边界、又不新增公共协议的默认映射是：

1. 独立打开 A 时，复用该独立运行范围内尚存活的 A App。
2. B 消费 A 组件时，在 B 的 session 范围内取得 A 的组件提供方 App；同一 B session、同一 A 不可变版本的多个组件复用这份 App，但每个组件仍是独立 Widget / State 挂载。
3. 不同使用方 session 不自动合并提供方业务状态；组件提供方 App 不自动与 A 的独立运行 App 合并。数据共享走明确的数据服务或通信协议。
4. 继续遵守已确认的导航规则：A 组件默认在它所属的 A 会话解析路由；该绑定不因默认隔离策略而改成 B。

这里的“使用方 session + 提供方不可变版本”是本项目内部的作用域选择，不是微信公开的缓存键；它对齐的是使用者场景中的插件运行与隔离边界，而非宣称复制了厂商内部实现。

## 5. 组件挂载事件与 App 显隐不能混用

微信组件有各自的创建、挂载与移除事件；`pageLifetimes.show/hide` 则描述组件所在页面的显示与隐藏，而不是组件在滚动区域中露出了多少像素。页面退出时，仍挂在该页面的组件会移除。这说明组件资源应随有效挂载存活，页面隐藏不等于组件已被卸载。[微信组件生命周期](https://developers.weixin.qq.com/miniprogram/dev/framework/custom-component/lifetimes.html)

但微信公开的组件协议并不要求创建一个额外的提供方业务 App，资料也没有给出“多个组件如何聚合该对象 onShow/onHide”的同构规则。本项目可在 runtime 内采用如下桥接规则，不要求业务处理它：

- 提供方运行是否展示，以框架认定的展示页面 / 组件承载面加宿主前后台状态判断；不是 `build()` 次数或逐像素可见性。
- 同一提供方运行从没有任何展示面到至少一个展示面时产生一次显示事件；最后一个展示面隐藏时产生一次隐藏事件。第二个组件出现、一个组件离开而另一个仍显示，不重复启动或提前隐藏该 App。
- 显隐与存活引用分别跟踪：隐藏但仍挂载的组件仍持有资源；仅有准备任务不等于已有展示面。原地页面替换应在一次路由提交后聚合状态，避免把瞬时空集合误报成完整的退出再启动。
- 不从上述聚合规则推出跨使用方全局共享状态；聚合仍在第 4 节限定的提供方运行范围内发生。

这是为已有四方法 App 协议补齐的内部适配建议；共同业界原则是区分应用、页面和组件的生命周期，而不是存在一个统一的多组件 App 聚合算法。

## 6. 对齐范围与证据边界

可以直接采用：**存活运行复用、回收后重新创建；入口页面处理与 App 复用分离；关闭通常先隐藏，运行由宿主保活和回收；插件式消费不等于跨应用内存对象自动共享。**

不应声称统一行业规则的部分：所有平台相同的保活时长、所有入口相同的页面栈恢复算法、所有版本与使用者共享一个 App、系统销毁前必有业务回调，以及 `MiniApp.componentFactory` 的具体实例键和显隐聚合算法。这些不妨碍采用微信为主要基准；只需将框架适配清楚地标为本项目默认，而非重新交给业务选择。
