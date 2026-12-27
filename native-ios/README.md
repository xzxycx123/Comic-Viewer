# JM Glass

独立的 SwiftUI 客户端，面向 iOS 和 iPadOS 26 及以上。直接打开 `JMGlass.xcodeproj`，选择共享的 `JMGlass` Scheme。工程自带图标和 4 本原创风景样例，无需 Flutter、CocoaPods 或第三方 Swift 包。沿用原仓库 GPL-3.0 许可。

## 试读与保存

1. 保持默认的「本地样例」，断网即可使用。在「发现」搜索「雾岛」或 `JM1001`，进入《雾岛来信》。收藏后点「开始阅读」。
2. 左右翻页，双指缩放，双击放大或复原。单击切换工具栏。点右上角切换到上下滚动，点标题切换章节。底部箭头可跨章节，滑块可跳页。
3. 在第一话第 2 页点底部保存按钮两次。从「已保存 → 图片」点开这两张 PNG，检查画面和文件名。也可以通过「文件 → 浏览 → 我的 iPhone（或 iPad）→ JM Glass → Pictures」查看。
4. 在第二话退出，重新启动后从「书架 → 阅读历史」续读。回到详情下载整本 PDF，待完成后从「已保存 → 离线 PDF」打开，预期共 5 页。下载期间保持详情页和应用处于前台。

### 图片路径

`AppRoot` 指「文件」中可见的应用文稿根目录，即 Foundation 的 `URL.documentsDirectory`。实际路径为 `<应用数据容器>/Documents/Pictures/xxx.png`。容器标识由 iOS 分配，可随重装变化。应用每次运行动态取目录。已启用 `UIFileSharingEnabled` 和 `LSSupportsOpeningDocumentsInPlace`。

- 样例的两次保存分别生成 `Pictures/Sample1101-0002.png` 和 `Pictures/Sample1101-0002-2.png`。联网来源使用 `JM<章节号>-<四位页码>.png`。没有额外的子目录。
- 保存使用还原后的原尺寸页面，调用 `UIImage.pngData()` 重新编码，写入临时文件并回读检查 PNG 签名和尺寸，再移动到目标文件名。已存在的文件保留。不会写入系统相册。
- PDF 单独保存在 `Documents/JMComics/`。收藏和进度存在应用偏好设置中，按来源隔离。删除应用前请自行备份需保留的文件。

## 实现范围

导航、标签栏、菜单和弹窗使用系统组件。阅读器和详情按钮用 `GlassEffectContainer`、`glassEffect`、`.glass` 和 `.glassProminent`。翻页缩放基于 UIScrollView，离线 PDF 使用 Core Graphics 和 PDFKit。

「发现 → 设置 → 内容来源」可手动选择 JM Comic。联网客户端参考原仓库的 `jm_api_client.dart`、`jm_response_parser.dart`、`jm_constants.dart`、`jm_crypto.dart` 和 `image_scrambler.dart`，支持分类和排序、分页搜索、作品编号和链接、系列跳转、章节排序、图床切换与图片还原。只对有权使用的内容操作。

本版以 JM 阅读为主。收藏仅保存在本机，未移植登录和云同步、评论互动、签到、Pixiv、后台下载队列及全部线路管理功能。实际在线服务未联调。

## macOS 构建与测试

使用 Xcode 26（建议与原仓库一致的 26.3）和已安装的 iOS 26 或更新的 iPhone 模拟器。可用 Xcode 的 Product → Test，或在此目录运行以下命令。

```bash
bash build.sh test
bash build.sh package
# 同时执行测试和打包
bash build.sh all
```

可设置 `SIMULATOR_ID` 指定模拟器 UDID。脚本将未签名真机包及校验文件放在 `build/archive.XXXXXXXX/`，验证 arm64、样例、文件共享键及归档。安装到真机需在 Xcode 设置可用的 Bundle Identifier 和开发团队后签名。未签名的 IPA 无法直接安装。

`JMGlassTests` 覆盖本地目录和 14 页加载、拦截式模拟 HTTP 请求、协议响应、分片余数、异常文件名、收藏与进度、PNG 保存/重名/回读/损坏文件和 PDF 页数。模拟接口用 URLProtocol 全量拦截，测试无需连接第三方服务。原仓库的 Flutter 工作流保持原样。附带的 `.github/workflows/native-ios.yml` 在 codex/native-glass 分支推送原生工程或工作流改动时运行。测试和打包检查通过后，未签名 IPA 及 SHA-256 文件作为 Actions 产物保留 7 天。

## 本次验证边界

Windows 上使用 PowerShell 7 运行 `./verify_windows.ps1`。脚本用 System.Drawing 检查样例顺序，将 JPEG 写入独立的 `build/check-*/Documents/Pictures/`，验证 15 份 PNG 的文件签名、尺寸及像素。该脚本是文件格式和样例的独立检查。

交付前 Windows 检查已通过，包括上述文件测试、9 个 Swift 文件的语法解析、工程目标和资源引用、共享 Scheme、Info.plist、工作流 YAML 和 Bash 语法。Xcode 构建与模拟器测试结果见对应提交的 Actions 记录。未执行真机测试。
