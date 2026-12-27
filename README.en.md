[中文](README.md) | English

# Zhige 枝格

> Drawers unseal; the scroll lies spread.
> Folders branch; one sheet, and none misread.
>
> A bough puts forth; one hue becomes a thread.
> It leads back to the root, and root and tip are known.
>
> Each cell its corner, each in its place.
> Drag across the blank; the landing holds.
>
> One frame keeps the layout, to return to.
> One word seeks what is hidden; scattered cells appear.
>
> The Book of History, Treatise on Pitch-pipes, says:
> "Jiao: all things put forth branches and prongs like horns."
>
> Branches and cells interlace; one thread follows through.

A canvas-based, tree-structured file manager for macOS 13.0 and later. It lays out directory hierarchy as side-by-side cards, marks parent–child links with same-colored connectors, and lets you compare and organize multiple levels of folders on a single zoomable canvas.

## Why a Canvas

Sidebar folding and tabs work well for drilling down one path, less well for watching several branches at once. Zhige spreads the directory tree out: every folder you open adds a card, subfolders continue as new cards, and connectors link parent to child. An opened directory gets a faint band of its branch color, shared by the connector and the child card's border. When a card is attached across skipped levels, an "Expand N Levels" capsule appears on the connector; clicking it opens every intermediate folder.

## Core Capabilities

Four groups of features.

**Layout and Arrangement**　Four arrangements — Rightward, Downward, Radial, and Manual — alongside zoom, pan, minimap, Fit All, marquee selection, Tidy Up, and canvas snapshots. Automatic arrangement computes positions per level: opening or closing a child card never shifts its parent or siblings, and sibling cards follow the parent folder's current order so connectors do not cross. Virtual Collections are first-class cards that gather files across folders by path reference only, leaving originals untouched; a lightweight sidebar section locates them, and source relationships appear on demand when an item is selected.

**File Operations**　Double-click a folder to expand its branch, a file to open it with the default app, or an archive (zip, tar, gz, 7z, rar, and others) to browse it in a hidden cache as a new card, without extracting into the source directory. Drag between cards to move, hold Option to copy; a hover capsule previews the target and item count, and risky destinations (system folders, remote mirrors, read-only cards) trigger an orange warning and a second confirmation before drop. Right-click "New ▸" offers 10 common file types, with customizable types and naming rules in Settings; batch rename, Sharing, the Staging card, and the drag-to-Trash capsule all work inside the canvas. Move, copy, create, rename, and Trash support ⌘Z Undo and ⇧⌘Z Redo, with an optional operation log.

**Search and Location**　⇧⌘F searches file names, folder names, file contents, and `tag:` metadata, with `ext:`, `kind:`, `size:`, `dm:` and other operators; results can be pinned as a standalone card. Both the search panel and pinned search cards offer "Show Containing Folder on Canvas" (⌥Return), which opens the parent folder card, selects the matching row, and shows an "Expand N Levels" capsule on any skipped-level connector.

**Appearance and Sidebar**　Themes follow the system light/dark setting, with four card styles — Classic, Floating, Inset, and Crisp — and inherited branch colors. Cards can be minimized, annotated with notes that never touch disk, and switched to Thumbnail View. The sidebar organizes Workspaces, Favorites, Locations, Remote Servers, and Tags; it supports SMB / SSH·SFTP connections, a hidden-files toggle (⌘.), Finder's "Open in Zhige" service, and `zhige://` links. A bundled Finder extension adds "Open in Zhige" to the Finder context menu: right-click empty space in a window to open its current folder, or right-click a folder icon to open that folder; Zhige reuses an existing card or adds one and centers it on the canvas. This entry can be toggled on or off at any time under Settings → General → Finder Integration.

## The Name

"Zhige" (枝格) is an old Han-dynasty term for an outstretched long branch, carrying both the sense of branching and of a lattice or frame. The sources:

- *Shuowen Jiezi*, Wood Radical section (《说文解字·木部》): “枝，木别生条也” — "A branch is a separate shoot of a tree"; “格，木长皃” — "Ge describes a long stem."
- *Records of the Grand Historian*, Treatise on Pitch-pipes (《史记·律书》): “角者，言万物皆有枝格如角也。” — "Jiao: all things put forth branches and prongs like horns."
- Yu Xin, *Small Garden Fu* (庾信《小园赋》), Northern Zhou: “草树溷淆，枝格相交。” — "Grass and trees mingle; branches and prongs cross one another."

Cards and same-colored connectors on the canvas are precisely "branches and prongs crossing one another." The same fu continues, “一枝之上，巢父得安巢之所；一壶之中，壶公有容身之地” — "Upon a single branch, Xiong Fu found a place to nest; within a single gourd, Hu Gong found room to dwell" — matching the way each card holds its own corner and remembers where it came from. The *Records of the Grand Historian* line quoted in the poem above is the source of the name.

## Inspiration and References

- **Visual model**: Trellis for macOS, which lays out directory hierarchy as cards and connectors on a canvas. Zhige implements its own branch-color linking, open/close animation, pinnable search cards, sidebar configuration, and Finder tag colors.
- **Interaction conventions**: macOS Finder — colored sidebar section icons, red/yellow/green window button order, Space for Quick Look, tag colors, and drag-and-drop / Trash semantics.
- **Search implementation**: `src/FileSearch.swift` is written independently. Its technical approach and query syntax draw on four open-source projects listed below; metadata fields and query expressions follow Apple's Spotlight Query specification.

## Search References

`src/FileSearch.swift` was implemented after surveying macOS file-search projects on GitHub. The technical approach and syntax design reference the following open-source projects; the code was written independently and no source was copied.

| Project | What is referenced |
| --- | --- |
| [appledragon/everythingByMdfind](https://github.com/appledragon/everythingByMdfind) | Calling Spotlight via `mdfind`; dual name/content modes; `kMDItemFSName`, `kMDItemTextContent`, `kMDItemContentType`, `kMDItemFSSize` and other metadata fields; filtering by size, kind, and scope, with multi-field sorting |
| [vitorgalvao/mdscriptfilter](https://github.com/vitorgalvao/mdscriptfilter) | Swift-side predicate and scope design (`kMDItemDisplayName`, `kMDItemContentTypeTree`, `searchScopes`) and result item organization; on this machine `NSMetadataQuery` returned 0 results, so the API was not adopted and the `mdfind` command line was used instead |
| [oil-oil/oil-find](https://github.com/oil-oil/oil-find) | Query operators `ext:`, `kind:`, `size:`, `dm:`, `file:`, `folder:`, `tag:`, contiguous substring matching, relevance scoring, and match highlighting |
| [alesloa/everything-mac](https://github.com/alesloa/everything-mac) | Result table columns (Name / Path / Size / Kind / Date Modified) and the Space-for-Quick-Look convention |

The survey also covered [cktang88/tinyfind](https://github.com/cktang88/tinyfind) for multi-term path matching and fault tolerance, and `oil-find`'s FSEvents-maintained index. Zhige ultimately splits the work: kqueue watches the current directory, while Spotlight handles whole-disk search; no full-disk index is built. Underlying metadata fields and query expressions follow Apple's official Spotlight Query specification.

## Implementation

| Area | Technology and implementation |
| --- | --- |
| Language & UI | Swift 5 + AppKit, UI built entirely in code, no Storyboard or XIB; `NSWindow`, `NSView`, `NSTableView`, `NSScrollView`, `NSSegmentedControl`, `NSMenu` |
| Drawing | CoreGraphics draws branch connectors, full-row highlights, card borders, minimized icons, and the minimap; flipped-coordinate canvas with zoom/pan transforms; SF Symbols with `NSImage.SymbolConfiguration(paletteColors:)` for colored sidebar icons |
| Directory watching | `DirectoryWatcher.swift` uses kqueue to refresh on deletion, movement, and Trash operations |
| Archive browsing | `ArchiveBrowser.swift` expands archives to a hidden cache at `~/Library/Caches/BranchCanvas/ArchiveCards` using `/usr/bin/ditto` (zip) or `/usr/bin/bsdtar` (others), keyed by SHA-256 of source path, size, and mtime; single-root archives are unwrapped; cards store `archivePath` and rebuild when the cache expires, leaving the source directory untouched |
| Staging | `StagingCardView.swift` provides a hidden-when-empty, collapsible card in the upper-right of the canvas that expands during drags; `Workspace.stagingItems` stores source path references per workspace; `Store.moveBatch` collapses a batch placement into one undo entry and restores staged items on undo |
| Drag to Trash | `TrashCapsuleView.swift` shows a temporary Trash capsule in the upper-left during drags; dropping in asks for confirmation and calls `Store.trash`; `CanvasView` manages both capsules |
| Remote servers | `RemoteConnection.swift` and `RemoteConnectionWindowController.swift` map SMB / SSH·SFTP to local directories: SMB via `/sbin/mount_smbfs`; SSH via `sshfs` when available, otherwise two-way `/usr/bin/rsync -e ssh` mirroring, with authentication through a temporary `SSH_ASKPASS` script so passwords never appear on the command line; `RemoteKeychain` stores passwords in the Keychain via Security.framework (never in `workspaces.json`); connection settings live in `WorkspaceCollection.remoteConnections` and refresh the sidebar via `NotificationCenter` |
| Thumbnails & marks | `ThumbnailCache.swift` generates thumbnails asynchronously with `QLThumbnailGenerator`, cached in an `NSCache` (500-item cap) by path, size, and mtime, with request deduplication; `Workspace.fileMarks` stores `"todo"` / `"done"` by absolute path without changing Finder tags, migrating with renamed or moved folders |
| Drop preview & safety | `DropSafety.swift` classifies risky destinations (system folder / remote mirror / read-only archive cache / read-only search card); `NodeView` and `FileListView` drive `DropPreviewView` during `draggingEntered/draggingUpdated`; `CanvasView` confirms before any move or copy |
| Sharing | `ShareSupport.swift` presents `NSSharingServicePicker` for a single item; for multiple items it copies them with `/usr/bin/ditto` into `~/Library/Caches/BranchCanvas/ShareExchange/<uuid>/分享归档.zip` and cleans archives older than 3 days |
| New-file templates | `NewFileTemplates.swift` defines editable file-type templates and a naming-rule parser (`$date(format)`, `$name`, `$ext`, `$folder`, `$clipboard`, `$seq`/`$n`, `$$`); `Resources/NewFileTemplates/` ships minimal valid blank `blank.docx` / `blank.xlsx` / `blank.pptx`; `NewFileTemplateEditorController.swift` edits templates; `Store.createFile` handles collision avoidance, undo, and the operation log |
| Full-text search | `FileSearch.swift` calls `/usr/bin/mdfind -0 -onlyin` to query Spotlight, supporting `tag:` and advanced queries, scored sorting, and highlighted matches; `NSMetadataQuery` returned 0 results on this machine, so the command-line route is used, delivering partial results first and completing them afterward; see Search References above |
| Finder tag colors | `FinderColors.swift` reads the extended attribute `com.apple.metadata:_kMDItemUserTags` and tag preferences from `com.apple.finder.plist`, mapping the seven colors to connectors, row highlights, and list dots |
| System capabilities | Quick Look / QuickLookUI / QuickLookThumbnailing for Space preview; `NSWorkspace` for default apps, Open With, Terminal, archive utilities, and volume ejection; `Info.plist` registers the `zhige://` URL scheme, a folder Alternate open action, and `NSServices`; `didMountNotification` / `didUnmountNotification` update the sidebar live |
| Animation | A 60 fps `Timer` drives eased transitions for folder open/close and card maximize/restore |
| Persistence | Workspaces are stored as JSON at `~/Library/Application Support/BranchCanvas/workspaces.json`; added fields (snapshots, auto height, workspace names, card notes and mark colors, new-file templates and naming rules) decode backward-compatibly; sidebar item visibility is persisted separately; `OperationLog.swift` and `OperationLogWindowController.swift` write optional logs to `operation_log.json` (3,000-entry cap), including full source and destination paths |
| Undo & command palette | `UndoStack.swift` records file-operation primitives (including batch rename) for undo and redo; `CommandPaletteWindowController.swift` provides multi-term search and keyboard execution; `BatchRenameWindowController.swift` offers rule-based renaming with per-row conflict detection; `CardNoteEditor.swift` edits disk-free card notes in a floating window |
| Menus & settings | `MainWindowController.swift` builds the six main menu groups and the grouped icon toolbar; `OpenPathWindowController.swift` provides direct path entry with completion, bridged to settings through the `SettingsHost` protocol; `SettingsWindowController.swift` provides a five-tab settings window (General / Appearance / Sidebar / Canvas & Snapshots / New Files); `SidebarView.swift` draws the sidebar with inline favorite removal and a context menu (`.inVisibleRect` tracking areas + SF Symbols `xmark`) |
| Automatic updates | `Updater.swift` queries the GitHub Releases API to compare versions, downloads the DMG, mounts it with `hdiutil`, stages it with `ditto`, and replaces the installed app via a detached script; automatic checks can be turned off |
| Localization | `L10n.swift` reads the system preferred language and displays Chinese or English; UI strings are looked up from a table with formatted interpolation, while enum and branch-color display names are localized without changing their persisted values |
| Build & packaging | `build.sh` compiles `src/*.swift` and the Finder extension for arm64 and x86_64 with `-target <arch>-apple-macosx13.0`, combines them with `lipo -create`, embeds the extension in `Contents/PlugIns`, and produces `枝格.app` and `Zhige.dmg` containing an `Applications` symlink; verifies `vtool` minimum OS and `codesign`, with hooks for Developer ID signing and Apple notarization; `make_icon.py` generates `AppIcon.icns` |

## Download and Installation

Download `Zhige.dmg` from [Releases](https://github.com/cloudpen/zhige/releases). The image contains `枝格.app` and an `Applications` shortcut: open the image and drag `枝格.app` into `Applications`. If macOS says the developer cannot be verified, Control-click the app in Finder and choose "Open". Installed versions check GitHub for updates on launch, or use "Zhige → Check for Updates…".

Requires macOS 13.0 or later. The app runs entirely locally; no file data is uploaded.

## Build from Source

Requires macOS 13.0 or later and Xcode Command Line Tools (`xcode-select --install`). The default build produces an arm64 + x86_64 Universal binary targeting macOS 13.0; on an arm64 Mac, x86_64 is cross-compiled without Rosetta.

```bash
./build.sh
open build/枝格.app
```

### Signing and Notarization for Distribution

Local builds use an ad-hoc signature, suitable for personal use. Public distribution requires an Apple Developer ID certificate and notarization:

```bash
# Store notarization credentials in the Keychain once
xcrun notarytool store-credentials "ZHIGE_NOTARY" --apple-id "you@example.com" --team-id "TEAMID" --password "app-specific-password"

# Sign, package the DMG, submit for notarization, and staple the ticket
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="ZHIGE_NOTARY" \
./build.sh
```

`APPLE_ID`, `APPLE_TEAM_ID`, and `APPLE_APP_PASSWORD` can replace `NOTARY_PROFILE`; `ENTITLEMENTS` specifies an entitlements file. Other options: `ARCHS` (default `arm64 x86_64`), `MIN_MACOS_VERSION` (default `13.0`), `SKIP_DMG=1`, `DMG_NAME`.

## Project Layout

```text
src/             Swift sources (33 files)
Resources/       App resources (built-in blank Office templates)
Info.plist       App metadata
AppIcon.icns     App icon
build.sh         Build and packaging script
make_icon.py     Icon generator
```

## Keyboard Shortcuts

| Action | Shortcut |
| --- | --- |
| Open Folder | ⌘O |
| Open Path | ⇧⌘O |
| Open Settings | ⌘, |
| Focus Search | ⇧⌘F |
| Rightward / Downward / Radial / Manual layout | ⌘1 / ⌘2 / ⌘3 / ⌘4 |
| Zoom Out / Zoom In / Fit Canvas | ⌘－ / ⌘＋ / ⌘0 |
| Show or Hide Sidebar | ⌘\ |
| Quick Look selected file | Space |
| Undo / Redo file operation | ⌘Z / ⇧⌘Z |
| Command Palette | ⇧⌘P |
| Rename current workspace | ⇧⌘R |
| View Operation Log | ⇧⌘L |
| Shift-drag blank canvas / ⌘A | Marquee-select cards / Select all cards |
| Show Keyboard Shortcuts | Hold Control |

## Author

Damai (大麦先生) · [ntzyl@outlook.com](mailto:ntzyl@outlook.com) · [github.com/cloudpen/zhige](https://github.com/cloudpen/zhige)

## License

MIT License, see [LICENSE](LICENSE).
