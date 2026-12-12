# 主流小程序向其他小程序提供 UI 的能力

> 调研日期：2026-09-07。
>
> 范围：微信插件与跨小程序打开、支付宝插件、抖音行业插件及 npm 组件。仅依据官方文档；支付宝官网正文未能直接提取，使用 AlipayDocs 官方文档源仓库。没有重新搜索 Flutter DDM 官方代码，也没有修改 SDK。
>
> 文中“公开事实”和“对 DDM 的设计推论”分别标注；并不声称各平台有统一插件协议，或本项目已经实现这些能力。

> 文档状态（2026-10-28）：本文保留行业调研和早期 SDK 讨论记录，第 6 节的待讨论项对应当时时点。MiniApp 四方法协议与共享组件消费现已实现，当前复用、版本锁定和资源释放规则以 [SDK README](../../pkgs/mini_app_sdk/README.md) 为准；CLI 与独立服务端的职责和命令见 [构建工具文档](../../pkgs/mini_app_tool/README.md)。

## 1. 结论：有，但要区分复用的单位

主流小程序有把 UI 能力提供给别的小程序的机制，最接近“嵌入别人提供的 UI”的是插件公开组件；插件还可以提供整页服务。它不是默认允许从一个正在运行的小程序 App 对象中取出任意页面或组件实例。微信插件必须嵌入使用者小程序，不能独立运行；支付宝插件明确区分插件和使用者的上下文；抖音行业插件同样不能独立运行。[微信：小程序插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/)、[支付宝：插件介绍](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md)、[抖音：行业插件介绍](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro)

| 场景 | 使用者得到什么 | 不能等同于什么 |
|---|---|---|
| 插件公开组件 | 在自己的页面内声明并渲染提供者公开的组件 | 直接取得另一个存活 App 的任意 UI 子树 |
| 插件公开页面 | 导航进入插件公开的整页服务 | 把整页直接当作局部组件插入 |
| 普通跨小程序跳转 | 平台打开另一个小程序的目标页面 | 导入目标小程序的 UI 定义或运行对象 |
| 半屏打开另一个小程序 | 平台容器以半屏展示目标小程序 | 任意尺寸、任意层级的局部组件组合 |
| 源码 / npm 组件依赖 | 将可复用的组件或页面代码纳入使用者构建 | 运行时向另一个 App 实例借用 UI 对象 |

插件两行依据微信和抖音使用文档；跨 App 两行依据微信打开 API；npm 行依据抖音构建文档。这是对公开能力的分类，不是平台提供的一张统一能力表。[微信：使用插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html)、[抖音：使用行业插件](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use)、[微信：navigateToMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.navigateToMiniProgram.html)、[微信：openEmbeddedMiniProgram](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.openEmbeddedMiniProgram.html)、[抖音：npm 支持](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/development-assistance/npm)

## 2. 微信：独立插件产物，显式公开组件和页面

### 公开事实

插件开发有独立的插件代码目录；`plugin.json` 使用 `publicComponents`、`pages`、`main` 分别声明对外组件、页面和 JS 接口。未公开的内部组件和页面不能因为使用者知道文件路径就视为对外契约。插件由平台托管，其代码随使用者小程序一起下载和运行；不是先正常启动提供者的完整小程序，再从它的 App 实例取 UI。[微信：开发插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html)、[微信：小程序插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/)

下面是解释协议的自拟示例，假设插件已获准使用且已发布该版本：

```json
{
  "publicComponents": {
    "product-card": "components/product-card/index"
  },
  "pages": {
    "product-detail": "pages/product-detail/index"
  },
  "main": "index.js"
}
```

使用者的 `app.json` 声明插件身份和版本；使用者页面的配置再选择一个公开组件：

```json
{
  "plugins": {
    "catalog": {
      "provider": "wxPLUGIN_APPID",
      "version": "1.0.0"
    }
  }
}
```

```json
{
  "usingComponents": {
    "product-card": "plugin://catalog/product-card"
  }
}
```

随后可在 WXML 内使用 `<product-card />`；插件页面则通过 `plugin://catalog/product-detail` 导航打开。局部组件与整页路由是两个不同出口。使用前还需在管理后台添加插件，是否需要申请审核取决于插件设置；配置不是授权的替代品。[微信：使用插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html)

插件可以保留多个线上版本，由使用者小程序选择引用版本。通信有显式通道：插件导出的 JS 接口，以及 `requireMiniProgram` 获取使用者明确导出的内容；不应描述成“完全不能通信”。默认不能通过跨边界的 `selectComponent` / 节点选择任意访问对方内部，但可以按文档显式导出实例结果。使用者也可以通过抽象节点 / generics 向插件组件或插件页提供定制 UI。[微信：开发插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html)、[微信：使用插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html)

因此，公开契约是“提供定义、选择导出、创建使用者场景中的组件或页面”，并没有要求先创建一个提供者的完整业务 App。这里不推定微信内部具体的类名、线程或组件实例缓存实现。[微信：小程序插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/)、[微信：开发插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/development.html)

## 3. 支付宝：组件、页面、接口都能作为插件出口

### 公开事实

支付宝官方文档源仓库把插件定义为独立封装的业务模块，可以包含多个嵌入组件、多个可跳转页面和接口。插件有独立应用及上下文，可以独立发版；使用者与插件不能直接取得对方的数据和权限。[支付宝：插件介绍](https://raw.githubusercontent.com/AlipayDocs/open-docs/main/mini/plugin/%E6%8F%92%E4%BB%B6%E4%BB%8B%E7%BB%8D.md)

其配置与微信不完全相同：`plugin.json.publicComponents` 公开组件，`publicPages` 公开页面，`pages` 列出全部插件页面，`main` 指定接口入口。创建插件项目需要关联应用并独立上传。这足以说明“业务 UI 向别的小程序提供”有正式插件形态，但不能把微信的 `pages` 对象原样当成支付宝的配置。[支付宝：插件开发](https://github.com/AlipayDocs/open-docs/blob/main/mini/plugin/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91%E4%B8%8E%E5%8F%91%E5%B8%83/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91.md)

开发文档还列出 `requireMiniProgram` 显式获取使用者导出，以及通过抽象节点让使用者定制插件 UI。限制和扩展会随基础库演进；本次没有逐项核实所有类目的插件开发准入、授权流程和下载时序，不将这些细则泛化为全平台保证。[支付宝：插件开发](https://github.com/AlipayDocs/open-docs/blob/main/mini/plugin/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91%E4%B8%8E%E5%8F%91%E5%B8%83/%E6%8F%92%E4%BB%B6%E5%BC%80%E5%8F%91.md)

## 4. 抖音：UI 插件机制存在，但当前行业插件不等于开放的第三方插件市场

### 公开事实

抖音行业插件包含 JSAPI、组件和页面，不能独立运行；当前官方介绍明确说明，它承载抖音开放平台提供的行业能力，暂不对第三方服务商开放。因此可以确认“平台向多个小程序提供可嵌入 UI”，不能据此宣称“任何抖音小程序开发者都能发布自己的行业插件给别人”。[抖音：行业插件介绍](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-intro)

使用者在 `app.json.plugins` 中配置 `provider` 和 `version`。固定版本写具体版本号，动态更新类型使用 `"*"`；组件配置使用 `pluginID://组件名`，插件页导航使用插件别名或 `pluginID://页面名`。固定版本升级需要修改使用者引用并发版，动态类型则获取当前有权限使用的最新版本。[抖音：使用行业插件](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-use)

静态引用或动态更新的类型由插件提供者确定，不是使用者对任意插件随意切换。可申请的插件受主营类目限制，部分需要审批；动态更新如果不满足新版本申请条件，会停留在最近满足条件的版本。因此这里的“最新”还有资格与权限条件，不能直接映射为任意 CDN 上的最高版本号。[抖音：申请行业插件](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/industry-plugin/industry-plugin-apply)

## 5. 半屏打开 App、源码复用与生命周期边界

### 公开事实

微信 `openEmbeddedMiniProgram` 能以半屏形式打开另一个小程序，参数仍是目标 `appId`、`path` 和传递数据，并涉及目标自己的 App / Page 入口生命周期。它受平台开放与校验规则管理，可以返回原小程序。这是真正的跨 App 容器组合，不能遗漏；但它不是导出任意 Widget / UI 子树，也不是 `usingComponents` 插件组件。[微信：半屏小程序](https://developers.weixin.qq.com/miniprogram/dev/framework/open-ability/openEmbeddedMiniProgram.html)、[微信：openEmbeddedMiniProgram API](https://developers.weixin.qq.com/miniprogram/dev/api/navigate/wx.openEmbeddedMiniProgram.html)

另一种路径是构建期代码复用。抖音的小程序 npm 可以导出组件和页面，构建工具根据依赖和导出入口完成构建；使用者用 `ext://` 引用。这能解决多个团队 / 小程序共用 UI 代码，但不是按另一个存活 App 的身份取得其实例，也不自动附带插件式的独立权限边界。[抖音：npm 支持](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/dev-tools/developer-instrument/development-assistance/npm)、[抖音：npm 功能](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/npm)

“存在 UI”也不必意味着“存在一个独立页面栈中的 Page”：插件组件可以处于使用者的普通页面节点树中。抖音自定义组件有进入节点树、初次布局与移除等组件生命周期；插件页则属于整页服务。不能因为引入组件就要求启动另一个完整 App，也不能仅用路由页数量表示所有 UI 引用。[微信：使用插件](https://developers.weixin.qq.com/miniprogram/dev/framework/plugin/using.html)、[抖音：Component](https://developer.open-douyin.com/docs/resource/zh-CN/mini-app/develop/framework/custom-component/component)

## 6. 对 Flutter DDM MiniApp 的设计推论与协议进展

“公开组件”与“打开 App 的公开页面”是两种出口：前者是可组合 UI，后者仍是路由 / 容器操作。业界证据并不要求本项目照搬独立插件包，也不要求一定新增 `MiniAppPlugin` 类型。

**2026-09-08 讨论记录（当时尚未实现）**：用户要求移除 `MiniAppDefinition`，让 `MiniApp` 同时提供带 args 的 `pageFactory` 与 `componentFactory`，保留 `onLifecycle` 和 `close`。同一 App 协议包含组件出口，设计记录见[框架设计第 7 节](flutter-ddm-mini-app-framework-design.md#7-简化的-app-与共享组件协议)。由于组件工厂是 App 的实例方法，仅消费组件也要创建或复用提供方 App，但不用打开其页面；当时跨使用方是否复用同一个提供方 App 尚待确认。这是本项目选择，不是对业界协议的复述。

当时整理的讨论边界包括：

- **显式导出**：哪些组件或页面允许外部使用，参数、事件和兼容契约是什么；不要默认让其他 App 访问全部内部路由或直接持有业务 App。
- **版本固定**：B 引用 A 的哪个版本，B 运行期间是否固定；A 升级不能未经约定改变已挂载 UI 的实现和资源。
- **状态归属**：组件需要提供方 App，但要明确它按 B 的 session 隔离、被多个使用方共享，还是复用 A 独立打开时的 App。不能从“共享组件实现”直接推导“共享同一个业务 App / State”。
- **权限与资源**：资源应解析到提供者的版本，宿主能力应按明确的授权主体执行；不能只传入 B 的 scope 就假定所有访问正确。
- **加载与失败**：首次需要组件时如何准备依赖、占位、取消和展示失败，不能仅处理打开页面的 loading。
- **存活期与回收**：如果 A 的页面都关闭了，但 A 提供的组件仍挂在 B 中，就不能仅凭 A 的页面数为零释放该组件依赖的 bytes / scope。组件、页面及其他有效消费者的引用需要参与资源存活判断；最后一个相关消费者结束后，才具备释放对应运行资源的条件。

最后一条修正了之前“所有页面关闭即可清理 bytes”的规则：那条规则只适用于资源消费者完全由该 App 的页面 / 运行覆盖的模型。加入跨 App UI 复用后，资源的使用范围变大，回收条件也必须更新。这不改变已调研的 DDM library 不能由此获得物理卸载能力的结论。上述 SDK 迁移现已完成，现行运行行为见 SDK README。
