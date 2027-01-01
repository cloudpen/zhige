# 枝格 Zhige

[English](README.en.md) | 中文

> 层屉既启，摊卷以披。
> 目录分枝，一纸无歧。
>
> 枝生别条，同色为丝。
> 线牵来处，本末可知。
>
> 一格一隅，各安其宜。
> 拖过留白，落点无疑。
>
> 一帧存局，可以复追。
> 一辞索隐，散格可窥。
>
> 《史记·律书》曰：“角者，言万物皆有枝格如角也。”
>
> 枝格相交，一脉相随。

面向 macOS 13.0 及以上的画布式树状文件管理器。以卡片并排呈现目录层级，用同色导线标出父子关系，在一张可缩放的画布上完成多级目录的对照与整理。

## 为什么用画布

侧栏折叠与标签页切换适合逐层深入，不适合同时照看多个分支。枝格把目录树摊开：每打开一个文件夹，画布上多出一张卡片，子目录以新卡接续，父子之间以导线相连。被打开的目录整行铺分支色淡底，导线与子卡边框同用一条分支色；跨级挂载时导线上出现「展开 N 层」胶囊，点按后补齐中间所有层级。

## 核心能力

功能按四个板块组织。

**浏览与排布**　向右展开、向下展开、星形放射、手动摆放四种排布，配缩放、平移、小地图、适配全部、框选多卡、一键整理与画布快照。自动排布按层级独立计算，子卡开合不带动父级与同层卡片漂移；兄弟卡按父目录当前顺序排列，导线不交叉。画布上的“虚拟选集”与目录卡片平级，以路径引用汇合跨目录文件，不移动、不复制原件；侧栏提供轻量入口，来源关系平素不画，选中条目时再按需浮现。

**文件操作**　双击文件夹展开分支，双击文件调用系统默认程序，双击压缩包在隐藏缓存中展开并以卡片逐层浏览，不改动原目录。卡片间拖放移动、按住 Option 复制，悬停时提示目标与条目数；落点为系统目录、远程镜像或只读卡片时给出警示并二次确认。右键「新建 ▸」提供 10 种常用文件类型，类型与命名规则可在设置中自定义；批量重命名、打包分享、待放置中转与拖拽废纸篓胶囊均在画布内完成。移动、复制、新建、重命名与移入废纸篓支持 ⌘Z 撤销、⇧⌘Z 重做，可选记录操作日志。关闭卡片（含整批关闭与清空画布）同样进入统一撤销栈，撤销时连同子卡片、位置、收放状态与视口一并恢复；关闭后底部提示条可直接点「撤销」，长按或右键工具栏撤销按钮可查看最近操作并一次退到指定一步，工具栏提示随上一条操作实时变化。

**检索与定位**　⇧⌘F 检索文件名、目录名、文件内容与 `tag:` 标签，支持 `ext:`、`kind:`、`size:`、`dm:` 等操作符，结果可固定为独立卡片。检索面板与固定搜索卡均支持「在画布中显示所在目录」（⌥回车），补开父目录卡片并选中命中行，跨级连线上以胶囊提示省略层数。

**外观与侧栏**　主题跟随系统明暗，提供经典、悬浮、嵌合、清爽四种卡片样式与分支继承配色；卡片可最小化、贴便签、切换缩略图视图，开合与画布平移均带轻盈过渡（可在「设置 → 画布与快照」选择最小化与还原是否同步应用到子卡片）。画布底部可选状态栏，显示当前卡片或选中项路径、选中统计与文件操作进度，点击路径中的文件夹可聚焦对应卡片，未展示时自动补全其上级目录卡片；行首复选框支持勾选后持续多选。侧栏「标签」分区的「卡片便签」行或「显示」菜单可唤出按需隐藏的便签抽屉，集中查看、编辑并定位所有便签（含未打开目录与失效条目）。侧栏按工作区、收藏、位置、远程服务器与标签分区组织，支持 SMB / SSH·SFTP 连接、隐藏文件开关（⌘.）、Finder 右键「在枝格中展开」与 `zhige://` 链接。应用内置访达扩展：在 Finder 窗口空白处右击选择「在枝格中打开」，即可在当前目录打开枝格并把对应卡片居中显示；在文件夹图标上右击则打开该文件夹，已有卡片直接复用。该入口可在「设置 → 通用 → Finder 集成」中随时开启或关闭。

## 名字出处

「枝格」为汉代旧词，本义是伸展的长枝条，兼有分枝与格架两层意思。引文如下：

- 《说文解字·木部》：“枝，木别生条也”“格，木长皃”；
- 《史记·律书》：“角者，言万物皆有枝格如角也。”
- 北周庾信《小园赋》：“草树溷淆，枝格相交。”

画布上卡片与同色导线交连，即“枝格相交”；《小园赋》又写“一枝之上，巢父得安巢之所；一壶之中，壶公有容身之地”，与一卡一隅、各记来处的安排相合。篇首题诗所引《史记·律书》一句即本于此。

## 灵感与参考

- **视觉范式**：取自 macOS 文件管理器 Trellis，即以卡片与导线铺陈目录层级；枝格另行实现分支同色联动、开合动画、可固定的搜索结果卡、侧栏配置与 Finder 标签色。
- **交互约定**：参照 macOS Finder，包括侧栏彩色分区图标、红黄绿按钮顺序、空格快速查看、标签色，以及拖放与废纸篓语义。
- **检索实现**：`src/FileSearch.swift` 独立编写，技术路线与查询语法参考了四个开源项目，逐项对照见下文「文件搜索功能的参考来源」；元数据字段与查询表达式参照 Apple Spotlight Query 规范。

## 文件搜索功能的参考来源

文件搜索模块 `src/FileSearch.swift` 是在检索 GitHub 上 macOS 文件搜索项目之后实现的，技术路线与语法设计参考了以下开源项目，代码为独立编写，未直接复制其源码：

| 参考项目 | 具体引用内容 |
| --- | --- |
| [appledragon/everythingByMdfind](https://github.com/appledragon/everythingByMdfind) | 以 `mdfind` 调用 Spotlight 索引的检索路径；文件名与内容双模式，`kMDItemFSName`、`kMDItemTextContent`、`kMDItemContentType`、`kMDItemFSSize` 等元数据字段；按大小、类型、范围筛选与多字段排序 |
| [vitorgalvao/mdscriptfilter](https://github.com/vitorgalvao/mdscriptfilter) | Swift 侧元数据查询谓词与搜索范围设计（`kMDItemDisplayName`、`kMDItemContentTypeTree`、`searchScopes`），以及结果项的名称、路径、图标组织方式；本机实测 `NSMetadataQuery` 返回 0 条，故未沿用其 API，改走命令行 `mdfind` |
| [oil-oil/oil-find](https://github.com/oil-oil/oil-find) | 查询语法 `ext:`、`kind:`、`size:`、`dm:`、`file:`、`folder:`、`tag:` 的划分；连续子串匹配、相关性评分排序与命中片段高亮 |
| [alesloa/everything-mac](https://github.com/alesloa/everything-mac) | 结果表的 Name / Path / Size / Kind / Date Modified 列组织，以及空格快速查看的交互约定 |

调研范围还涉及 [cktang88/tinyfind](https://github.com/cktang88/tinyfind) 的多词路径匹配与容错思路，以及 `oil-find` 的 FSEvents 自维护索引；本项目最终采用「当前目录以 kqueue 实时监听、全盘检索交由 Spotlight」的分工，未自建全盘索引。底层元数据字段与查询表达式语法参照 Apple 官方的 Spotlight Query 规范。

## 技术实现

| 层面 | 采用的技术与实现 |
| --- | --- |
| 语言与界面 | Swift 5 + AppKit，纯代码构建 UI，无 Storyboard 与 XIB；`NSWindow`、`NSView`、`NSTableView`、`NSScrollView`、`NSSegmentedControl`、`NSMenu` |
| 图形绘制 | CoreGraphics 自绘分支导线、整行高亮、卡片边框、最小化图标与小地图；翻转坐标系画布与缩放平移变换；SF Symbols 配合 `NSImage.SymbolConfiguration(paletteColors:)` 渲染彩色侧栏图标 |
| 文件监听 | `DirectoryWatcher.swift` 基于 kqueue 监听目录变动，删除与移动同步刷新，并兼容废纸篓操作 |
| 压缩包浏览 | `ArchiveBrowser.swift` 以 `/usr/bin/ditto`（zip）或 `/usr/bin/bsdtar`（其余格式）将压缩包展开到 `~/Library/Caches/BranchCanvas/ArchiveCards` 的隐藏缓存，按源文件路径、大小与修改时间生成 SHA-256 缓存键，单根目录自动去壳；卡片保存 `archivePath` 并在重启或缓存失效时自动重建，不改动原目录 |
| 待放置中转 | `StagingCardView.swift` 在画布右上角提供空态隐藏与可折叠卡片双形态，拖拽期间自动出现并展开为投放区，标题栏按钮与浅灰描边随明暗主题、宣纸配色自适应；`Workspace.stagingItems` 按工作区保存源路径引用；`Store.moveBatch` 将整批放置压为一条撤销记录，撤销时自动把项目恢复回待放置列表 |
| 拖拽废纸篓 | `TrashCapsuleView.swift` 在拖拽期间于画布左上角显示临时废纸篓胶囊，拖入后二次确认并调用 `Store.trash` 移入系统废纸篓；`CanvasView` 统一管理两个胶囊的出现与消失 |
| 远程服务器 | `RemoteConnection.swift` 与 `RemoteConnectionWindowController.swift` 统一将 SMB / SSH·SFTP 映射为本地目录：SMB 用 `/sbin/mount_smbfs` 挂载，SSH 优先 `sshfs`、否则以 `/usr/bin/rsync -e ssh` 双向镜像，命令认证通过 `SSH_ASKPASS` 临时口令脚本，密码不进入命令行；`RemoteKeychain` 通过 Security 框架把密码存入钥匙串（不写入 `workspaces.json`）；连接配置存于 `WorkspaceCollection.remoteConnections`，状态经 `NotificationCenter` 驱动侧栏刷新 |
| 缩略图与文件标记 | `ThumbnailCache.swift` 用 `QLThumbnailGenerator` 异步生成缩略图，按路径、尺寸与修改时间缓存于 `NSCache`（上限 500 项），请求自动去重、失败不重复触发；文件标记由 `Workspace.fileMarks` 按绝对路径存 `"todo"` / `"done"`，不改写 Finder 标签，目录改名或移动时随路径迁移 |
| 落点预览与安全确认 | `DropSafety.swift` 判定落点风险（系统目录 / 远程镜像 / 只读压缩包缓存 / 只读搜索卡），`NodeView` 与 `FileListView` 在 `draggingEntered/draggingUpdated` 回调 `DropPreviewView` 胶囊预览，`CanvasView` 在真正移动、复制或放置前弹出风险确认 |
| 打包分享 | `ShareSupport.swift` 单选时直接弹出 `NSSharingServicePicker`，多选时用 `/usr/bin/ditto` 复制到临时目录并压成 `分享归档.zip` 存入 `~/Library/Caches/BranchCanvas/ShareExchange/<uuid>/`，自动清理 3 天前旧归档 |
| 新建文件模板 | `NewFileTemplates.swift` 定义可自定义的文件类型模板与命名规则解析器（`$date(format)`、`$name`、`$ext`、`$folder`、`$clipboard`、`$seq`/`$n`、`$$`），`Resources/NewFileTemplates/` 内置最小合规空白 `blank.docx` / `blank.xlsx` / `blank.pptx`，`NewFileTemplateEditorController.swift` 提供模板编辑与内容模板文件选择；`Store.createFile` 统一处理重名避让、撤销与操作记录 |
| 全文检索 | `FileSearch.swift` 调用 `/usr/bin/mdfind -0 -onlyin` 使用 Spotlight 索引，支持 `tag:` 与高级查询、评分排序、命中高亮；`NSMetadataQuery` 在本机返回 0 条，故改用命令行 `mdfind`，先交付部分结果再补齐完整结果。技术路线详见上节「文件搜索功能的参考来源」 |
| Finder 标签色 | `FinderColors.swift` 读取扩展属性 `com.apple.metadata:_kMDItemUserTags` 与 `com.apple.finder.plist` 的标签偏好，将七色映射到分支导线、行高亮与列表色点 |
| 系统能力 | Quick Look / QuickLookUI / QuickLookThumbnailing 实现空格快速预览；`NSWorkspace` 处理默认程序、打开方式、终端、压缩解压与卷卸载；`Info.plist` 注册 `zhige://` URL Scheme、文件夹 Alternate 打开方式与 `NSServices` 右键服务；监听 `didMountNotification` / `didUnmountNotification` 实时更新侧栏 |
| 动画 | `Timer` 以 60 fps 驱动目录开合与卡片最大化、恢复的缓动过渡 |
| 配置持久化 | 工作区以 JSON 存于 `~/Library/Application Support/BranchCanvas/workspaces.json`，新增字段（含快照、自动高度、工作区名称、卡片便签与标记色、新建文件模板与命名规则）均兼容旧配置解码；侧栏显示项目独立持久化；`OperationLog.swift` 与 `OperationLogWindowController.swift` 将可选的文件操作记录写入 `operation_log.json`（上限 3000 条），内容列含条目名称、完整源路径与目标路径 |
| 撤销与命令面板 | `UndoStack.swift` 统一记录文件操作、选集移除与卡片关闭（按工作区绑定），支持整批关闭合并、一次回退多步与关闭快照恢复；`HoldButton.swift` 提供工具栏按钮长按/右键历史；`CommandPaletteWindowController.swift` 提供多词搜索与键盘执行的命令面板；`BatchRenameWindowController.swift` 提供规则化批量重命名与逐行冲突检测；`CardNoteEditor.swift` 以独立浮窗编辑仅存于工作区的卡片便签 |
| 菜单与设置 | `MainWindowController.swift` 统一构建六组主菜单与分组图标化工具栏，`OpenPathWindowController.swift` 提供按路径直开卡片的输入与补全窗口，并通过 `SettingsHost` 协议桥接设置动作；`SettingsWindowController.swift` 提供「通用 / 外观 / 侧栏 / 画布与快照 / 新建文件」五页选项卡设置窗口；`SidebarView.swift` 自绘侧栏并支持自定义收藏行尾删除与右键菜单（`.inVisibleRect` 跟踪区域 + SF Symbols `xmark`） |
| 自动更新 | `Updater.swift` 查询 GitHub Releases API 比较版本号，下载 DMG 后经 `hdiutil` 挂载、`ditto` 暂存并由独立脚本替换安装重启；可关闭自动检查 |
| 本地化 | `L10n.swift` 读取系统首选语言，中文显示中文、其他语言显示英文；界面文案以键表统一查表并支持格式化插值，枚举与分支色显示名本地化而持久化原始值不变 |
| 构建打包 | `build.sh` 分别为 arm64 与 x86_64 指定 `-target <arch>-apple-macosx13.0` 编译 `src/*.swift` 与访达扩展，经 `lipo -create` 合成 Universal 二进制并嵌入 `Contents/PlugIns`，生成 `枝格.app` 与含 `Applications` 软链接的 `Zhige.dmg`；校验 `vtool` 最低版本与 `codesign`，并预留 Developer ID 签名与 Apple 公证接口；`make_icon.py` 生成 `AppIcon.icns` |

## 下载与安装

从 [Releases](https://github.com/cloudpen/zhige/releases) 下载 `Zhige.dmg`。镜像内含 `枝格.app` 与指向「应用程序」的 `Applications` 快捷方式：打开镜像后，将 `枝格.app` 拖入 `Applications` 即可；若系统提示无法验证开发者，可在 Finder 中按住 Control 点击应用并选择「打开」。已安装版本会在启动时自动检查 GitHub 新版本，也可在「枝格 → 检查更新…」手动检查并直接下载安装。

需要 macOS 13.0 及以上。应用为本地运行，所有文件操作均在你本机完成，不上传任何数据。首次启动会自动登记并启用内置的访达扩展；如果右键菜单中暂时没有「在枝格中打开」，可在系统设置中手动启用（新版系统位于「通用 → 登录项与扩展」，旧版位于「隐私与安全性 → 扩展」）。

## 构建与运行

需要 macOS 13.0 及以上，并安装 Xcode 命令行工具（`xcode-select --install`）。默认构建 arm64 + x86_64 Universal 二进制，最低系统版本 13.0；在 arm64 开发机上可交叉编译 x86_64，无需 Rosetta。

```bash
./build.sh
open build/枝格.app
```

### 正式签名与公证

本地构建默认执行 ad-hoc 签名，仅适合本机运行。对外发布需配置 Apple Developer ID 证书并提交公证：

```bash
# 先保存公证凭据到钥匙串（一次即可）
xcrun notarytool store-credentials "ZHIGE_NOTARY" --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

# 签名、打包 DMG、提交公证并装订票据
SIGN_IDENTITY="Developer ID Application: 你的姓名 (TEAMID)" \
NOTARY_PROFILE="ZHIGE_NOTARY" \
./build.sh
```

也可通过 `APPLE_ID`、`APPLE_TEAM_ID`、`APPLE_APP_PASSWORD` 三项环境变量替代 `NOTARY_PROFILE`；`ENTITLEMENTS` 可指定授权文件。其他可选参数：`ARCHS`（默认 `arm64 x86_64`）、`MIN_MACOS_VERSION`（默认 `13.0`）、`SKIP_DMG=1`、`DMG_NAME`。

## 目录结构

```text
src/             Swift 源码（40 个文件）
finder-extension/ 访达扩展源码（Finder 右键「在枝格中打开」）
Resources/       应用资源（内置空白 Office 模板）
Info.plist       应用元数据
AppIcon.icns     应用图标
build.sh         编译打包脚本
make_icon.py     图标生成脚本
```

## 常用快捷键

| 操作 | 快捷键 |
| --- | --- |
| 打开文件夹 | ⌘O |
| 打开指定路径 | ⇧⌘O |
| 打开设置窗口 | ⌘, |
| 聚焦搜索框 | ⇧⌘F |
| 向右 / 向下 / 星形 / 手动排布 | ⌘1 / ⌘2 / ⌘3 / ⌘4 |
| 缩小 / 放大 / 适配画布 | ⌘－ / ⌘＋ / ⌘0 |
| 显示或隐藏侧栏 | ⌘\ |
| 快速查看选中文件 | 空格 |
| 撤销 / 重做（文件操作与卡片关闭） | ⌘Z / ⇧⌘Z |
| 命令面板 | ⇧⌘P |
| 重命名当前工作区 | ⇧⌘R |
| 查看文件操作记录 | ⇧⌘L |
| 按住 Shift 拖动空白处 / ⌘A | 框选多卡 / 全选卡片 |
| 查看快捷键一览 | 按住 Control |

## 作者

大麦先生 · [ntzyl@outlook.com](mailto:ntzyl@outlook.com) · [github.com/cloudpen/zhige](https://github.com/cloudpen/zhige)

## 许可

MIT License，详见 [LICENSE](LICENSE)。
