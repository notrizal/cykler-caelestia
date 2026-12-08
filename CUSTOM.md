# Custom-v2 Architecture & Patch Map

- **Upstream Base Branch:** `main` (fast-forward mirror of `upstream/main`)
- **Active Custom Branch:** `custom-v2` (rebased onto `main`, 1 atomic commit per feature)
- **Archive Reference:** `archive/custom-v1` (tag `archive-custom-v1-2026-12-07`)

## Rules for Future Changes
1. Keep `main` 100% clean and identical to `upstream/main`.
2. Isolate new custom features in `modules/custom/` and `services/custom/` with minimal 1–2 line hooks in upstream files.
3. Store custom settings in `~/.config/caelestia/custom.json` (pure QML `FileView`) rather than modifying C++ config nodes (`plugin/src/Caelestia/Config/`) unless strictly required.
4. Keep 1 atomic commit per feature/fix and rebase `custom-v2` on `main` when syncing upstream.

## Active Patches
1. **Idle-GPU & Notch Visualiser Optimization** (`perf(notch,ui): stop idle GPU redraws in visualisers, wave controls, and blobs`)
   - `modules/notch/Pill.qml`: pause cover art spin, `Audio.cava`, and visualiser timer when paused (`mediaPlaying`), and collapse pill size to `0` when content is empty.
   - `plugin/src/Caelestia/Components/visualiserbars.cpp`: skip duplicate `setValues()` updates so `settled` is not invalidated unnecessarily.
   - `components/controls/CircularProgress.qml`, `StyledProgressBar.qml`, `StyledSlider.qml`: gate `waveProgress` animations on `visible` and running state.
   - `modules/background/Background.qml`, `modules/background/FloorEqualizer.qml`: unload `FloorEqualizer` behind tiled/fullscreen windows and settle `FrameAnimation` during silence until `Audio.cava.values` changes.
   - `plugin/src/Caelestia/Blobs/blobshape.cpp`, `plugin/src/Caelestia/Blobs/shaders/blob.frag`: skip paint nodes and fragment rendering for empty/unindexed `BlobShape` items (`myIndex == -2`).
2. **Monitor Black-Screen Safety Guard** (`fix(monitors): never disable all connected displays on restore or hotplug`)
   - `services/Monitors.qml`: block `sendSpecs()` and `restoreSaved()` from disabling all connected real displays, skip `verifyTimer` drift resend on disabled outputs, and automatically re-enable `eDP-*` (or first connected output) via `ensureActiveDisplay()` on startup or hot-unplug.
3. **Hidden Notch/Bar Animation Idle-GPU Fix** (`fix(notch,bar): stop hidden download/recording/timer animations from redrawing idle GPU`)
   - `modules/notch/DownloadSegment.qml`, `modules/bar/components/DownloadRing.qml`: gate indeterminate `RotationAnimator` and reset `Binding` on `root.visible && Downloads.busy` so idle hidden download indicators do not spin `QSGRenderThread` at 60 FPS.
   - `modules/notch/RecordingSegment.qml`, `modules/bar/components/RecordingDot.qml`, `modules/bar/components/TimerRing.qml`: gate infinite opacity pulse animations on `root.visible`.
4. **Hybrid Live Wallpaper Auto-Pauser, VA-API, & Nexus UI** (`feat(wallpaper): add CustomConfig, smart live wallpaper auto-pauser, VA-API, and Nexus UI`)
   - `services/custom/CustomConfig.qml`: persistent JSON config loader/writer at `~/.config/caelestia/custom.json`.
   - `services/custom/WallpaperPauser.qml`: per-screen auto-pauser (battery, fullscreen, multiple windows, configurable area threshold) integrated with upstream's native C++ `Visual` engine.
   - `modules/custom/LiveWallpaperSection.qml`, `modules/nexus/pages/WallpaperAndStyle.qml`, `modules/nexus/pages/wallandstyle/WallpaperSelect.qml`: live wallpaper controls & playback status in Nexus plus video extensions in file browser.
   - `components/widgets/WallpaperImpl.qml`, `modules/background/Background.qml`, `modules/background/Wallpaper.qml`, `shell.qml`, `modules/ServiceLoader.qml`: wire per-screen pause state, drop idle offscreen `layer.enabled`, and set `QT_FFMPEG_DECODING_HW_DEVICE_TYPES=vaapi`.
5. **Multimedia Video Decoder Throttle & Wallpaper Grid Virtualization** (`fix(multimedia,nexus): throttle video thumbnail decoders and virtualize wallpaper grid`)
   - `plugin/src/Caelestia/Multimedia/imagecache.*`, `imagecacheworker.*`, `visualsource.*`, `Visual.qml`: lazy `QMediaPlayer` allocation, max 2 concurrent uncached thumbnail decodes with timeout, `ImageCache::stored` handoff to `.ktx` `Image`, and on-demand `VideoOutput` instantiation.
   - `modules/nexus/pages/wallandstyle/WallpaperCategory.qml`: virtualize wallpaper category items via viewport-gated `Loader` slots so folders with 100+ videos do not allocate all items at once.
   - `components/widgets/WallpaperImpl.qml`, `shell.qml`, `modules/custom/LiveWallpaperSection.qml`: wrap transition `ShaderEffect` in a `Loader` (fixes `Texture t2` warning) and revert forced `vaapi` override to safe Qt Multimedia `auto` hardware decoding.
6. **Bottom Application Dock** (`feat(dock): port bottom application dock with CustomConfig and Nexus UI`)
   - `services/custom/CustomConfig.qml`, `services/custom/DockService.qml`: persist dock settings and pinned apps in `~/.config/caelestia/custom.json` (`dock.*`) and manage grouped windows/Hyprland Lua IPC (`hl.dsp.focus`, `hl.dsp.window.move`, `hl.dsp.window.close`).
   - `modules/custom/dock/{Wrapper,DockItem,DockPreview,DockContextMenu,DockPanel}.qml`: macOS-style magnification/highlight dock, live `ScreencopyView` previews, context menu, drag-reorder, and Nexus settings page (`Panels -> Dock`).
   - `modules/drawers/{Drawers,Exclusions,Panels,ContentWindow,Regions,Interactions}.qml`, `modules/nexus/{PageCompRegistry,pages/PanelsPage}.qml`, `modules/ServiceLoader.qml`: minimal drawer/blob/exclusion/hover hooks and Nexus entry.
7. **AreaPicker Qt 6.12 DMA-BUF Crash Fix** (`fix(areapicker): unload ScreencopyView before closing to avoid Qt 6.12 DMA-BUF crash`)
   - `modules/areapicker/Picker.qml`: tear down `ScreencopyView` as soon as `closing` begins (with a 50ms pause before `activeAsync = false`) so DMA-BUF textures are freed during a live scene-graph sync instead of window teardown.
8. **Null-Screen Hotplug, Menu Parent, & FileDialog Layout Guards** (`fix(ui,screens): guard null screen states on hotplug, Menu parents, and FileDialog layout`)
   - `services/{Screens,ShellState,Brightness}.qml`, `daemons/Shortcuts.qml`: filter out empty `wl_output` screen names until `xdg_output.done`, add safe active screen/monitor fallbacks, and guard `ShellState.forActive()` in shortcuts/IPC.
   - `components/controls/Menu.qml`, `components/filedialog/{DialogButtons,FolderContents}.qml`: guard null `attachTo`/`parent` in `Menu` and prevent filter overflow / uneven button sizing in `FileDialog`.
9. **Notch Music Filter** (`feat(notch): filter notch music display to dedicated music players`)
   - `services/custom/CustomConfig.qml`: persist `notch.musicPlayersOnly` in `custom.json` (`true` by default).
   - `services/Players.qml`: track dedicated music players separately (`musicPlayerKeywords`, `musicUrlHosts`, `activeMusicPlayer`, `recentMusicPlayer`, `maybeNotifyMusicTrackChanged`) with 3-arg `trackChanged(title, artist, player)`.
   - `modules/notch/{Wrapper,Pill}.qml`, `modules/nexus/{pages/panels/NotchPanel.qml,SettingsIndex.qml}`: bind notch music readout to dedicated music players when `CustomConfig.notchMusicPlayersOnly` is enabled and expose the toggle in Nexus (`Panels -> Notch`).
10. **Drawer Hover/Scroll Toggles & Click-to-Activate Notifications** (`feat(drawers,notifs): add panel hover/scroll toggles and click-to-activate notifications`)
   - `services/custom/CustomConfig.qml`: persist `drawers.{dashboardShowOnScroll,sidebarShowOnScroll,utilitiesShowOnHover,utilitiesShowOnScroll}` in `custom.json`.
   - `modules/drawers/{Interactions,ContentWindow}.qml`, `modules/nexus/pages/panels/{DashboardPanel,SidebarPanel,UtilitiesPanel}.qml`, `modules/nexus/SettingsIndex.qml`: support `Hover` / `Scroll` / `Off` edge reveal modes per panel.
   - `services/{NotifData,Notifs}.qml`, `modules/notifications/Notification.qml`, `modules/sidebar/{Notif,NotifGroupList}.qml`, `modules/utilities/cards/Toggles.qml`: left-click notification activation (`NotifData.activate()`), right-click expand toggle, close button, and `desktopEntry` persistence.
11. **LaunchTracker** (`feat(launch): add LaunchTracker to open apps on their launch workspace`)
   - `services/custom/LaunchTracker.qml`, `modules/ServiceLoader.qml`: match launched desktop entries against newly mapped windows (including deferred classes) and return windows silently to the workspace they were launched from (`Hypr.moveWindowToWorkspace`).
   - `services/custom/DockService.qml`, `modules/launcher/{services/Apps.qml,Content.qml,items/AppItem.qml}`: pass screen/monitor context when launching from dock or launcher.
12. **Display Projection Switcher (`Super + P`)** (`feat(display): add Super+P display projection panel with safe monitor switching`)
   - `modules/custom/displayproject/Wrapper.qml`, `modules/drawers/{Panels,ContentWindow,Regions}.qml`: bottom-right projection switcher (`PC screen only`, `Duplicate`, `Extend`, `Second screen only`) with 2s auto-apply and keyboard navigation.
   - `services/Monitors.qml`, `modules/ServiceLoader.qml`, `components/ScreenState.qml`, `daemons/Shortcuts.qml`, `services/Hypr.qml`: Hyprland Lua `SUPER + P` bind, HPD bounce handling, contiguous batch staging (`sanitizeSpecsForSend`), saved extend arrangement restore, and preserved black-screen safety guards.
13. **Global Floating Window Mode** (`feat(window): add global floating window mode switcher`)
   - `services/custom/CustomConfig.qml`, `services/custom/WindowMode.qml`, `modules/ServiceLoader.qml`: toggle all existing and newly opened windows between tiling and floating via Hyprland Lua `hl.dsp.window.{float,resize,center}` and IPC (`windowMode`).
   - `modules/nexus/{pages/WallpaperAndStyle.qml,SettingsIndex.qml}`: expose `Floating window mode` toggle under `Wallpaper & style -> Windows`.
14. **Eager Native Clipboard Loading** (`fix(clipboard): load Clipboard service eagerly on shell startup`)
   - `modules/ServiceLoader.qml`: eagerly instantiate `Clipboard` on startup so clipboard history records immediately before the first launcher open.
15. **Overview Alt+Tab Workspace Cycling & Hyprland Layout Sync** (`feat(overview): add Alt+Tab workspace cycling and Hyprland layout sync`)
   - `services/Hypr.qml`, `modules/drawers/ContentWindow.qml`: add `syncAll()`, startup sync timer steps, `layoutRevision` debounce, `activeWs`, and live outer-gap concentric border rounding (`effectiveBorderGap`, `borderRoundingBase`), plus Hyprland Lua `ALT + Tab` / `Alt_L` / `Alt_R` global binds.
   - `components/ScreenState.qml`, `daemons/Shortcuts.qml`, `modules/overview/Content.qml`: hold-to-repeat `overviewAltTab` cycling within the current 10-workspace page and commit on `Alt` release (`overviewAltRelease`).
16. **Hypr Dynamic Bind Batch & QV4 Compatibility Fix** (`fix(hypr): split unbind and bind into separate eval batch entries`, `fix(hypr): replace unsupported Array.flatMap in reloadDynamicConfs`)
   - `services/Hypr.qml`: split `pcall(hl.unbind, ...)` and `hl.bind(...)` into separate `eval` items (because `HyprExtras::batchMessage` joins with `;`) and replace `Array.prototype.flatMap` with a standard `for ... of` loop supported by Qt QML QV4.
