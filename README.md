# 枝格 Zhige

> 从层层抽屉里，把文件取出来，
> 摊在画布上。
> 看目录一点点分枝，
> 长成一棵树。
>
> 一格是一间小屋，
> 一缕细线，牵着来处：
> 从家到书桌，从书桌到音乐。
> 颜色替它们记着名字，
> 也替我们认出彼此。
>
> 把一页文稿拖过留白，
> 像穿过院子，递一封信。
> 放错了，就退回原处；
> 摆妥了，就留一张快照，
> 把这一刻的整齐收好。
>
> 找不到时，搜索是一盏灯。
> 一个词，一次按键，
> 散落的格子，
> 便重新有了方向。
>
> 没有多余的边框。
> 窗口轻而通透，
> 像有风从里面经过。
> 枝生枝，格连格——
> 那些散落的文件，
> 终于有了看得见的亲缘。

面向 macOS 的画布式树状文件管理器。以卡片并排呈现目录的父子关系，用同色导线连接分支，让多级目录的对照与整理在一个可缩放的画布上完成。

## 项目简介

传统文件管理器依靠侧栏折叠与标签页切换，在同时照看多个层级时容易丢失上下文。枝格把目录树摊开：每打开一个文件夹，画布上就多出一张卡片，子目录以新卡片接续，父子之间由导线相连；被打开的目录整行铺以分支色淡背景，导线与子卡边框同色，层级关系一眼可辨。

功能按五个板块组织：

1. **画布树状浏览**：向右展开、向下展开、星形放射、手动摆放四种排布；自动排布按层级独立计算，已打开卡片的坐标只由更浅层与同层卡片决定，子卡开合不会带动父级或同层卡片漂移，也不再平移视口；兄弟卡按父卡片当前目录顺序排列，使分支导线不交叉；开合带缓动动画；卡片高度可随内容自动适配，也可自由调节宽高与拖动列宽；画布支持缩放、平移、小地图、适配全部、框选多卡、一键整理与画布快照（工具栏相机图标可快捷保存、恢复或删除快照）。
2. **文件直接操作**：双击文件夹展开分支、双击文件调用系统默认程序（`.app` 直接运行），双击压缩包（zip/tar/gz/7z/rar 等）则在隐藏缓存中展开并以新卡片浏览内容，不直接解压到原目录，子目录可继续逐层展开；选中条目按回车或 F2 进行 Finder 式行内重命名（回车提交、Esc 取消，默认只选中主文件名）；空格快速查看；卡片间拖放移动与按住 Option 复制，拖拽悬停时卡片顶部实时显示「将移动 / 复制 / 放置 N 项到“目标”」胶囊预览，落点为系统目录、远程镜像或只读卡片时给出橙色警示并在松手前二次确认；右键「新建 ▸」统筹新建文件夹与新建文件，内置 txt、md、rtf、csv、json、docx、xlsx、pptx、html、sh 共 10 种常用类型（Office 类型为可直接编辑的空白文档模板），新建后自动进入行内重命名并可连同后缀一并修改；文件类型与命名规则可在「设置 → 新建文件」自定义，支持 QSpace 风格 `$date(yyyyMMdd)`、`$name`、`$ext`、`$folder`、`$clipboard`、`$seq` 等变量与实时预览、自动重名避让；右键菜单按「空白处 / 具体文件」动态呈现（不出现灰掉的无效项），提供复制粘贴、批量重命名（替换文本/序号/日期/大小写/正则，实时预览且整批可撤销）、加入待放置、标记为待处理 / 已处理 / 清除标记（仅存于工作区，不改 Finder 标签）、打包并分享（调起系统分享菜单至 AirDrop、邮件、信息等，多选时自动压成临时 zip）、打开方式、在卡片中展开压缩包、解压缩到此处、在此处打开终端、在 Finder 中显示；画布右上角「待放置」中转区在无内容时隐藏，拖拽项目时自动出现并展开为投放区，有条目时常驻为精致卡片，标题栏显示待放置数量与「全部放置 / 清空」，可折叠为一条药丸，右键或拖入登记待放置项（仅记录源路径引用，不创建中转目录、不改动磁盘），可从卡片拖出到目标卡片、或用「全部放置」选择目标目录一次性移动，同名冲突会预览提示、整批放置只压入一条撤销记录，源失效时自动标记；拖拽期间左上角同步出现临时「废纸篓」胶囊，把文件拖入并确认后即移入系统废纸篓，随后胶囊自动消失；删除与移动前弹出确认框，目录变动由 kqueue 实时刷新；移动、复制、新建、重命名与移到废纸篓支持 ⌘Z 撤销与 ⇧⌘Z 重做；可选开启文件操作记录，按时间、类型与完整位置查询经本应用执行的操作。
3. **全文检索**：点击工具栏放大镜图标（或 ⇧⌘F）弹出搜索界面，在输入框中键入并回车开始检索，覆盖文件名、目录名、文件内容与 `tag:` 标签语法，结果不设条数上限；结果须由用户选择后打开，也可固定为独立卡片并最小化，固定卡刷新不受检索面板关闭影响。
4. **视图与外观**：主题跟随系统明暗，卡片样式提供经典、悬浮、嵌合与「清爽」（纯白标题栏、冷灰交替行、柔和彩边与轻导线，贴近 Finder/Trellis 风格），另备多种卡片配色、16 色蓝起始分支色、画布背景色（含浅色主题默认的「雅白」）与子分支继承配色，可联动 Finder 标签色；字号默认 11 pt，可选 9–16 pt 及自定义；所有卡片均可最小化，最大化一张卡片时其余卡片暗淡且不可操作；每张卡可贴不写入磁盘的便签与标记色，按目录路径存于工作区侧车配置，关闭卡片后仍会保留；每张卡还可切换「缩略图视图」（标题栏 `square.grid.2x2` 按钮），以更高行高展示图片、视频封面与 PDF 首页的 Quick Look 缩略图，文件夹回退系统图标，切换状态随卡片保存。
5. **侧栏与卷管理**：Finder 式半透明毛玻璃侧栏；工作区、文件夹视图、收藏、位置、远程服务器、标签分区可按需显隐，工作区可自定义名称；自定义收藏可在行尾点 × 或右键菜单删除（仅移除收藏，不触碰磁盘文件），也可在设置窗口的「侧栏」页增删；支持连接外部 SMB / SSH·SFTP 服务器：SMB 通过系统 `mount_smbfs` 挂载，SSH 优先 `sshfs` 实时挂载、未安装时以 rsync 镜像同步，连接成功后根目录自动在画布展开，浏览与文件操作与本地目录一致，镜像模式可在侧栏右键上传或拉取，密码存于钥匙串并支持启动时自动连接；外置磁盘、U 盘与 DMG 安装包挂载后自动出现，行尾常显退出按钮（Recovery 为系统恢复卷，不提供退出按钮，可在「设置 → 侧栏 → 位置项目」单独勾选显隐，或在侧栏 Recovery 行右键「隐藏恢复卷」）；工具栏眼睛按钮（⌘.）切换显示或隐藏以点开头的隐藏文件，卡片列表与全文检索同步生效；主窗口无可见标题栏，单击顶部拖动、双击顶部最大化与恢复；⇧⌘P 命令面板可搜索直达各项功能，启动时自动从 GitHub 检测更新并可一键下载安装；界面按系统首选语言自动切换中英文，「关于枝格」收录题诗《枝格》与作者信息；支持 Finder 右键「在枝格中展开」与 `zhige://` 链接，可从 Finder 直接把目录铺到画布。

菜单栏按「应用 / 文件 / 编辑 / 显示 / 窗口 / 帮助」六组重新整理，去除重复项；帮助菜单只保留「快捷键一览」，系统自动追加的「搜索」与「发送反馈给 Apple」已引导至隐藏菜单，不再显示；常用功能以图标按钮置于主窗口工作区上方，并按「侧栏导航 → 打开与连接（合并的打开菜单、远程服务器）→ 撤销重做 → 视图与排布（隐藏文件、框选、排布方式、整理、快照）→ 搜索与画布视图 → 设置与帮助」分组，以细分隔线区隔；也可通过「打开指定路径…」（⇧⌘O）直接输入完整地址打开卡片，支持 `~` 展开、目录自动补全与最近使用路径，无需逐层点击文件夹。其余非常用设置集中到 ⌘, 打开的「设置」选项卡窗口（通用、外观、侧栏、画布与快照、新建文件五页），收藏与快照变动后设置页会实时刷新。

## 灵感来源

直接灵感来自 macOS 上的文件管理器 **Trellis**：将目录层级以卡片与导线铺陈在画布上，让父子关系不再藏在折叠树里。枝格沿用了这一视觉范式，并补上了分支同色联动、开合动画、可固定的搜索结果卡、侧栏项目配置、Finder 标签色与卷退出等能力。

交互细节参照 macOS Finder：侧栏彩色分区图标、红黄绿窗口按钮顺序、空格快速查看、Finder 标签色、拖放与废纸篓语义、双击标题栏缩放窗口。默认浅色主题为纯雅白基调（不含宣纸暖黄），配色取低饱和晴蓝起点，界面文字遵循黑体、宋体、仿宋一类字体，不使用楷体。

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
| 撤销与命令面板 | `UndoStack.swift` 记录文件操作原语（含整批重命名）并支持回滚与重做；`CommandPaletteWindowController.swift` 提供多词搜索与键盘执行的命令面板；`BatchRenameWindowController.swift` 提供规则化批量重命名与逐行冲突检测；`CardNoteEditor.swift` 以独立浮窗编辑仅存于工作区的卡片便签 |
| 菜单与设置 | `MainWindowController.swift` 统一构建六组主菜单与分组图标化工具栏，`OpenPathWindowController.swift` 提供按路径直开卡片的输入与补全窗口，并通过 `SettingsHost` 协议桥接设置动作；`SettingsWindowController.swift` 提供「通用 / 外观 / 侧栏 / 画布与快照 / 新建文件」五页选项卡设置窗口；`SidebarView.swift` 自绘侧栏并支持自定义收藏行尾删除与右键菜单（`.inVisibleRect` 跟踪区域 + SF Symbols `xmark`） |
| 自动更新 | `Updater.swift` 查询 GitHub Releases API 比较版本号，下载 DMG 后经 `hdiutil` 挂载、`ditto` 暂存并由独立脚本替换安装重启；可关闭自动检查 |
| 本地化 | `L10n.swift` 读取系统首选语言，中文显示中文、其他语言显示英文；界面文案以键表统一查表并支持格式化插值，枚举与分支色显示名本地化而持久化原始值不变 |
| 构建打包 | `build.sh` 分别为 arm64 与 x86_64 指定 `-target <arch>-apple-macosx13.0` 编译 `src/*.swift`，经 `lipo -create` 合成 Universal 二进制，生成 `枝格.app` 与含 `Applications` 软链接的 `Zhige.dmg`；校验 `vtool` 最低版本与 `codesign`，并预留 Developer ID 签名与 Apple 公证接口；`make_icon.py` 生成 `AppIcon.icns` |

## 下载与安装

从 [Releases](https://github.com/cloudpen/zhige/releases) 下载 `Zhige.dmg`。镜像内含 `枝格.app` 与指向「应用程序」的 `Applications` 快捷方式：打开镜像后，将 `枝格.app` 拖入 `Applications` 即可；若系统提示无法验证开发者，可在 Finder 中按住 Control 点击应用并选择「打开」。已安装版本会在启动时自动检查 GitHub 新版本，也可在「枝格 → 检查更新…」手动检查并直接下载安装。

需要 macOS 13.0 及以上。应用为本地运行，所有文件操作均在你本机完成，不上传任何数据。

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
src/             Swift 源码（33 个文件）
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
| 撤销 / 重做文件操作 | ⌘Z / ⇧⌘Z |
| 命令面板 | ⇧⌘P |
| 重命名当前工作区 | ⇧⌘R |
| 查看文件操作记录 | ⇧⌘L |
| 按住 Shift 拖动空白处 / ⌘A | 框选多卡 / 全选卡片 |
| 查看快捷键一览 | 按住 Control |

## 作者

大麦先生 · [ntzyl@outlook.com](mailto:ntzyl@outlook.com) · [github.com/cloudpen/zhige](https://github.com/cloudpen/zhige)

## 许可

MIT License，详见 [LICENSE](LICENSE)。
