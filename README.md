# Spectacle 2.0 for Apple Silicon

这是 Spectacle 的本地 arm64 移植，适用于 **macOS 11 及以上的 Apple Silicon Mac**。用键盘就能把当前窗口移到半屏、居中、最大化或移到另一台显示器。上游项目已停止维护，本移植已移除 Sparkle，原自动更新源已禁用。

## 下载与使用

Release 版采用 **ad hoc（临时）签名，未经 Apple 公证**。可直接[下载 Spectacle 2.0（构建 688）](https://github.com/zhangkuang/spectacle/releases/download/v2.0-build.688/Spectacle-2.0-arm64.zip)，也可在 [Actions 构建记录](https://github.com/zhangkuang/spectacle/actions/workflows/build-arm64.yml) 中下载对应提交的构建产物。

如果旧版 Spectacle 正在运行，先从菜单栏退出。解压 ZIP，将新版 `Spectacle.app` 拖入「应用程序」，再从那里启动。打开「系统设置 → 隐私与安全性 → 辅助功能」，为 Spectacle 授权。macOS 11、12 的入口是「系统偏好设置 → 安全性与隐私 → 隐私 → 辅助功能」。

按 `⌥⌘←` 或 `⌥⌘→` 将当前窗口移到左半屏或右半屏，`⌥⌘F` 最大化，`⌥⌘C` 居中，`⌥⌘Z` 撤销。快捷键可在菜单栏的 Spectacle 偏好设置中修改。

## 从源码构建

安装与 CI 一致的完整 Xcode 16.4，按 Apple 提示完成首次启动。在 Apple Silicon Mac 上，从仓库根目录运行以下命令即可构建 Release 并执行回归测试。

```sh
bash scripts/build-arm64.sh
bash scripts/test-arm64.sh
```

CI 使用 macOS 15。本机安装了多个 Xcode 时，可用 `DEVELOPER_DIR` 选择版本。所选 macOS SDK 必须支持部署到 11.0。构建脚本通过 Xcode 从源码编译应用、两个 XIB 和图标，检查资源、签名和 arm64 架构，并核对主程序与 `Info.plist` 声明的最低系统版本，再用 `ditto` 打包。产物位于以下路径。

- `build/Release/Spectacle.app`
- `build/Release/Spectacle-2.0-arm64.zip`

原生测试复用了上游窗口布局用例。快捷键迁移测试的归档样本来自 `1aff35dbfb`、`500dcf74a8` 和 `69b2c0bae9` 三个历史提交中的 `Defaults.plist`。

## GitHub Actions

向 `master` 或 `arm64` 推送提交、发起或更新拉取请求，或在 Actions 页面手动运行工作流，都会触发构建和测试。成功后可以下载该次运行生成的 arm64 ZIP。

发布新版本时，标签使用 `v` 加上 `CFBundleShortVersionString`，例如 `v2.0`。同一版本再次发布时，递增 `CFBundleVersion`，并在标签末尾加上构建号，例如 `v2.0-build.688`。工作流会核对标签，在测试通过后把同一份 ZIP 发布到 GitHub Releases。

## Keyboard Shortcuts

Spectacle makes use of several [keyboard shortcuts][3] that trigger specific _window actions_. A window action is nothing more than a command that tells Spectacle how to change the size and/or position of a particular window.

A keyboard shortcut consists of one or more modifier keys paired with a character key. The common modifier keys Spectacle takes advantage of are:

| Symbol    | Key         |
|:---------:|:-----------:|
|  &#8984;  | Command Key |
|  &#8963;  | Control Key |
|  &#8997;  | Option Key  |
|  &#8679;  | Shift Key   |

The default keyboard shortcuts can be changed at any time. Use new key combinations to trigger window actions, or clear particular keyboard shortcuts to disable window actions entirely.

### Basic window actions

To move a window to the center of the screen use the &#8997;&#8984;C keyboard shortcut. Centered windows will __not__ have their size altered. Maximize a window using the &#8997;&#8984;F shortcut.

Windows can be moved to a number of predefined regions of the screen:

- _Move to the left half_ &#8212; &#8997;&#8984;&#8592;
- _Move to the right half_ &#8212; &#8997;&#8984;&#8594;
- _Move to the top half_ &#8212; &#8997;&#8984;&#8593;
- _Move to the bottom half_ &#8212; &#8997;&#8984;&#8595;
<br /><br />
- _Move to the upper left_ &#8212; &#8963;&#8984;&#8592;
- _Move to the lower left_ &#8212; &#8963;&#8679;&#8984;&#8592;
- _Move to the upper right_ &#8212; &#8963;&#8984;&#8594;
- _Move to the lower right_ &#8212; &#8963;&#8679;&#8984;&#8594;

Windows may also be resized between thirds using any of the shortcuts above. For example, to have a window resized between 1/3 and 2/3 of the left region of the screen simply activate the *left half* &#8997;&#8984;&#8592; keyboard shortcut more than once. Each time the shortcut is activated Spectacle will move the window between 1/3, 2/3, and back to 1/2 of the left side of the screen. This feature also applies to the upper left, lower left, upper right, and lower right shortcuts.

Spectacle can also move windows between horizontal and vertical thirds of the screen. The &#8963;&#8997;&#8594; keyboard shortcut will move a window to the next third of the screen, starting with the horizontal third region on the left of the screen. &#8963;&#8997;&#8592; will move a window to the previous third of the screen.

Resizing a window is just as easy. To make a window a bit larger use the &#8963;&#8997;&#8679;&#8594; keyboard shortcut; &#8963;&#8997;&#8679;&#8592; can be used to make a window smaller. Spectacle will always attempt to maintain contact between the edges of a window and the edges of the screen when resizing.

### Multiple displays

The &#8963;&#8997;&#8984;&#8594; keyboard shortcut will move a window to the next available display. &#8963;&#8997;&#8984;&#8592; can be used to move a window to the previous display.

### Window action history

Spectacle remembers where every window was prior to executing a window action. To undo a window action use the &#8997;&#8984;Z keyboard shortcut. Use the &#8997;&#8679;&#8984;Z shortcut to redo the window action once again.

## Common Issues

### Spectacle is requesting access to use accessibility features

Apple's [OS X Accessibility Protocol][4] makes Spectacle possible. This protocol allows assistive applications to _drive the user interface of another application running in OS X_. In order to do its job Spectacle must be granted access to use these accessibility features. Instructions to do so will be displayed if Spectacle determines it does not have sufficient privileges.

### Spectacle does not resize a particular window as expected

OS X allows applications to place constraints on the size of its windows. This allows application developers to design their user interfaces without needing to worry about supporting every possible window dimension. In these cases Spectacle will not be able to resize those windows to fit into the exact dimensions intended by the shortcut used.

As an example suppose a display has a 2880x1800 resolution and a window is being resized to fit the left half of the display. If the window has specified a minimum allowable width of 1600 pixels Spectacle will not be able to resize the window to fit the expected 1440 pixels. The constraints placed on windows will always be respected despite leading to potentially unexpected results; in this example Spectacle will resize the window's width to 1600 pixels.

### Spectacle behaves strangely with Terminal windows

Terminal (and other terminal emulation applications like iTerm 2) place constraints on how windows are resized so entire rows and columns are always visible. This behavior works great since it guarantees no rows or columns are truncated. Unfortunately it does mean that Spectacle needs to do some extra work to make these windows fit.

To work around the limitations imposed on Terminal windows Spectacle will first try to resize a window to match the desired dimensions. If a window cannot be resized to fit Spectacle will immediately try to make the window a little smaller. This process is repeated until the window can be made to fit with its constraints still in place. The result is a window that is centered within the desired dimensions at the cost of a slightly jittery experience.

### Spectacle does not work with all applications

Most applications built with the Cocoa frameworks can be readily manipulated via the _OS X Accessibility Protocol_; allowing Spectacle to interact with nearly every window it encounters. Unfortunately this is not always the case. Spectacle will be unable to manipulate the windows of applications that build their user interfaces in unexpected ways.

# License

Copyright (c) 2017 Eric Czarny.

Spectacle should be accompanied by a LICENSE file containing the license relevant to this distribution.

[3]: http://support.apple.com/kb/ht1343
[4]: https://developer.apple.com/library/mac/documentation/Accessibility/Conceptual/AccessibilityMacOSX/OSXAXmodel.html
