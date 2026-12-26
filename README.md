# Stage Shelf

A window switcher for **KDE Plasma 6 on Wayland**. Keep the windows you’re working with together, and switch to another group from a strip of live previews on the left edge of your screen.

**Stable release 1.21** · Motion effect 1.1 · Tested on CachyOS with KWin 6.8.4

[Installation and removal](INSTALL.md) · [Usage guide](docs/USAGE.md) · [Build and test](docs/DEVELOPMENT.md) · [Release packages](packages/)

## How it works

Open two apps on the same virtual desktop. Stage Shelf keeps the foreground app visible and minimizes the other to a tilted preview. Click a preview to switch. To work with both apps, drag the preview onto the desktop. Drag a window by its title bar back to the left edge to put it away.

- **Stacks and groups** — Windows from one app stack together. Click an app icon to fan out a stack or a mixed group, then select a window.
- **File transfers** — Hold a file over a preview to switch windows, then drop it into the receiving app. You can visit several previews during one drag.
- **Automatic hiding** — Fullscreen and maximized windows hide the shelf. Floating windows can cover part of it. Touch the left edge to reveal the previews.
- **Empty desktop** — When no window is active, available previews stay visible. Opening KRunner leaves staged windows alone.
- **Virtual desktops** — Each workspace remembers its foreground group and preview order for the session.

## Get started

Download the repository and extract it. The [installation guide](INSTALL.md) walks through installing both prebuilt KDE packages, enabling them and checking the result. No compilation is needed for the core shelf.

Stage Shelf manages real windows and changes their minimized state. Save your work before the first setup. The optional wallpaper action lets you click empty desktop space to put the foreground group away, then click again to bring it back.

## Controls

| Action | Control |
| --- | --- |
| Reveal the shelf | **Meta + Ctrl + S** |
| Send a window to the shelf | Minimize it |
| Hide a window from the shelf, Overview and Alt + Tab | **Alt + S** |
| Bring a hidden window back | Select it in the task manager or dock |
| Add a preview to the active group | Drag it out, Shift-click or right-click |
| Detach a window from a group | **Meta + Alt + U** |
| Expand a stack | Click an app icon on its preview |

Meta is usually the Windows key. Shortcuts can be reassigned in KDE System Settings.

## Compatibility

Pinned and always-on-top windows are excluded. The shelf follows one active workspace at a time. Dock animations depend on the task manager providing icon coordinates. File drag detection depends on how the source app changes the pointer. See [usage notes](docs/USAGE.md) for details.

## Repository layout

| Path | Contents |
| --- | --- |
| [packages/](packages/) | Installable KWin script and motion effect |
| [stage/](stage/) | QML shelf, thumbnail filter and frame shaders |
| [motion/](motion/) | Motion source and bundled KWin effect |
| [desktop-click/](desktop-click/) | Optional Plasma wallpaper action |
| [drag-guard/](drag-guard/) | Optional Wayland drag helper |
| [tools/](tools/) | Launcher, diagnostics and migration utilities |
| [tests/](tests/) | Isolated KDE integration tests and fixtures |
| [build.py](build.py) | Rebuilds both release packages |

## Licensing

Stage Shelf and its native helpers use [GPL-3.0-or-later](LICENSES/GPL-3.0-or-later.txt). Stage Shelf Motion uses [GPL-2.0-or-later](LICENSES/GPL-2.0-or-later.txt) and includes KDE’s Squash effect. The [bundled effect](motion/contents/code/main.js) retains its original copyright notice.
