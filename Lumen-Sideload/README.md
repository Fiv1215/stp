# Lumen · IPA 侧载工作台（含 STP 三维预览）

一款浅色、苹果简约 R 角风格的 iOS App：在本机解包 / 校验 IPA、导出可直接自签的未签名包，并内置一个能打开 `.stp` / `.step` 模型的三维预览器。**签名由你自己完成**，App 不上传任何文件、不保存证书。

> 本工程只提供源码与打包脚本。iOS 不允许 App 给自己签名，所以流程固定是：编译出未签名 `.ipa` → 你用 Sideloadly / AltStore / ESign 自签 → 装到手机上。

---

## 1. 功能

**侧载工作台**
- 从「文件」/ AirDrop / 分享打开导入 `.ipa`，自动解包成标准 `Payload/xxx.app` 结构
- 解析 `Info.plist`：显示名、Bundle ID、版本号、build、最低系统版本、体积、App 图标
- 同一 Bundle ID 重复导入自动视为升级替换
- 一键重新打包成 `xxx-unsigned.ipa`，通过系统分享面板导出，直接丢给自签工具
- 全部本地处理（ZIPFoundation 解包 / 打包，零网络请求）

**STP 三维预览**
- 打开 `.stp` / `.step`（ISO 10303-21 文本格式，AP203/AP214 常见件）
- 自研轻量 STEP 解析器：实体表解析 → 边/环（LINE、CIRCLE、ELLIPSE 裁剪边采样）→ 平面片三角化（耳切法 + 内环挖洞）
- 旋转体转速按「角速度 × 帧间隔」积分，**帧率自适应屏幕刷新率**（60 / 90 / 120Hz 下转速完全一致，不会高刷变快）
- 手势：单指拖拽旋转、双指缩放、双击…（右上角取景框重置视角）
- 边线 / 线框 / 自动旋转开关，实时 fps 显示

**动效与视觉**
- 打开、关闭 App：Genie（神灯）收拢过渡，**160ms**
- 全局浅色主题 + 连续曲率 R 角（`RoundedRectangle(style: .continuous)`），无重阴影、无描边噪音

---

## 2. 目录结构

```
Lumen-Sideload/
├── project.yml                     # XcodeGen 工程描述（推荐用这个生成 .xcodeproj）
├── scripts/build-unsigned-ipa.sh   # 编译 + 打未签名 IPA
├── .github/workflows/build.yml     # 没 Mac 也能在 GitHub Actions 上出 IPA
└── Sources/
    ├── App/            LumenApp、RootView（Genie 转场编排）
    ├── Design/         Theme、GenieEffect、通用组件
    ├── Model/          AppPaths、SideloadItem、IPAWorkshop、AppLibrary
    ├── STEP/           STEPDocument（实体解析）、STEPMesher（网格化）、STEPPipeline
    ├── Features/
    │   ├── Library/    LibraryView、IPADetailView
    │   ├── Viewer/     STPViewerView、ModelSceneView、ModelSceneController
    │   └── Settings/   SettingsView
    └── Resources/      Info.plist、Assets.xcassets
```

---

## 3. 拿到未签名 IPA（三种方式，选一种）

### 方式 A：GitHub Actions（没有 Mac 也能用，最省事）

1. 把整个 `Lumen-Sideload` 目录推到你的 GitHub 仓库（默认分支 `main`）
2. 打开 Actions → `Build unsigned IPA` → Run workflow
3. 跑完在 Artifacts 里下载 `Lumen-unsigned-ipa`，就是 `Lumen-unsigned.ipa`

### 方式 B：Mac + Xcode（图形界面）

```bash
brew install xcodegen
cd Lumen-Sideload
xcodegen generate
open Lumen.xcodeproj
```

选中 `Lumen` scheme，真机（或任意 iOS 16+ 设备）运行即可。想导出 ipa 走方式 C 的脚本。

### 方式 C：Mac + 命令行

```bash
cd Lumen-Sideload
bash scripts/build-unsigned-ipa.sh
# 产物：build/out/Lumen-unsigned.ipa
```

脚本使用 `CODE_SIGNING_ALLOWED=NO` 编译，产物是**未签名**的，正好给自签工具使用。

> 部署目标 iOS 16.0，支持 60/90/120Hz 全部机型；ProMotion 上会自动跑满 120Hz。

---

## 4. 自签（你自己动手的那一步）

**Sideloadly（Windows / macOS，最通用）**
1. 安装 Sideloadly，iPhone 用数据线连电脑
2. IPA 处拖入 `Lumen-unsigned.ipa`，Apple ID 填你的账号
3. 点 Start，输入 Apple ID 密码 / 双重认证验证码
4. 装完首次启动：设置 → 通用 → VPN与设备管理 → 信任你的开发者证书

**AltStore / SideStore（设备端续签）**
把 ipa 放进 AltStore 的 My Apps，用同一 Apple ID 签名，可 7 天自动续签。

**ESign / Feather（设备端证书签名）**
导入 ipa，选择你自己的 `.p12` + `.mobileprovision`（企业或个人证书），签完直接安装。

**注意事项**
- 免费 Apple ID：7 天有效期，最多 3 个 App，到期重签
- 付费开发者账号：1 年有效期
- Bundle ID 冲突时，可在自签工具里改 Bundle ID 再签

---

## 5. 两个关键实现点

### Genie 过渡（160ms）

`Sources/Design/GenieEffect.swift`：把内容按 28 行切片做「漏斗式」遮罩 —— 越靠近锚点（底部）的行被压得越窄，同时整体向锚点等比收拢，配合 30% 的透明度衰减，形成经典 macOS Genie 吸入感。

```swift
withAnimation(.easeOut(duration: Theme.genieDuration)) { genieProgress = 0 }  // 打开
withAnimation(.easeIn(duration: Theme.genieDuration))  { genieProgress = 1 }  // 关闭
```

`RootView` 监听 `scenePhase`：进入 `inactive`（即将回桌面/切后台）时先播 160ms 收拢，再交还 SpringBoard；回到 `active` 时反向展开。**App 进程被系统杀死的最后一帧无法由 App 自己绘制**，这是 iOS 的平台限制，任何第三方 App 都一样。

### 帧率自适应

`Sources/Features/Viewer/ModelSceneController.swift`：

```swift
renderView.preferredFramesPerSecond = UIScreen.main.maximumFramesPerSecond   // ProMotion → 120
displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
```

旋转不用 `SCNAction`（那是按“每帧固定角度”跑，120Hz 会快一倍），而是：

```swift
let delta = link.targetTimestamp - link.timestamp      // 本帧实际耗时
modelNode.eulerAngles.y += rotationSpeed * .pi / 180 * delta   // 角速度恒定
```

所以 60Hz 手机和 120Hz 手机转一圈都是同样时间。设置页可切换「跟随屏幕刷新率 / 锁定 60Hz」。

---

## 6. STP 解析能力与边界（重要，别踩坑）

已支持：平面构成的实体（机加工件、钣金、外壳的绝大多数直面）、圆孔/圆角轮廓（CIRCLE/ELLIPSE 边按 10° 采样）、带内环的平面（挖孔不会糊成一片）。

暂不支持：圆柱面 / 圆锥面 / 球面 / B 样条曲面的实体面片（这些面的边界会参与计算，但曲面本身默认跳过）。打开右上角菜单的「曲面近似」后，会用边界三角化强行近似 —— 直读的观感是“棱柱感”，只适合看大概形体。

这不是完整的 CAD 内核（OpenCASCADE 那个量级）。要 100% 精确，请用桌面端 FreeCAD / Fusion 导出 `.usdz` / `.obj` 再预览；本 App 的定位是**在手机上快速看一眼 STEP 零件长什么样**。

---

## 7. 已知限制

- iOS 无法在设备内给自己的二进制做代码签名，所以「自签」必须在设备外或借助 ESign 类工具完成
- 单文件解析上限约 50 万三角面（超过会截断，防止低内存设备被杀）
- 只做了 iPhone 竖屏；横屏与 iPad 布局未适配
- 无网络能力：不做在线校验、不做 Apple ID 登录

---

## 8. 许可

仅供个人学习与自用侧载，请勿用于分发破解应用。
