# Building and testing Stage Shelf

Run commands from the repository root. See [installation](../INSTALL.md) for the native dependencies. Tests use a private D-Bus session, virtual KWin and temporary home directories. The desktop and widget tests also start a temporary Plasma Shell. They print a temporary directory containing the logs.

## Build and smoke test

The test suite uses Bash, Python 3 with PySide6 and PyGObject, Qt 6 tools, D-Bus, GCC, pkg-config, libei and GLib development files. Some cases also use Pillow, Dolphin or Spectacle. The native scripts assume the Arch Linux Qt and Plasma paths.

```bash
python3 build.py
bash desktop-click/build.sh
bash drag-guard/build.sh
bash tests/verify_stage.sh
bash tests/verify_upgrade.sh
```

The build refreshes both installers in `packages/`. Edit `motion/stage-motion.js` to change motion logic. The generated `motion/contents/code/main.js` and compiled shaders are included so the source tree can run directly in test sessions.

## Package contents

The KWin script and motion effect are separate user packages. The source for the shelf is in `stage/contents/ui/main.qml`. The effect is built from `motion/stage-motion.js` and KDE's installed Squash script, retaining its license header. Run `python3 build.py` to repackage both for this version of Plasma. Qt 6 Shader Baker (`qsb`) compiles `card.frag` and `frame.frag` beside the QML file. Include both compiled shaders in live updates. The thumbnail and its rim use a shared corner radius and screen-space anti-aliasing. Keep the original minimize effect if a future KDE version has an incompatible Squash implementation.

## Drag and drop

Run `bash tests/verify_files.sh files-dolphin` from the repository root to drag a temporary file from Dolphin into a Qt receiver in an isolated virtual KWin session. The test checks focus, a single switch and the copied bytes. Use `files-dolphin-slow` for a gradual start and `files-dolphin-multi` to switch twice before dropping. The `files-multi-batch` case compares each of three files from a separate Qt source. The `files-multi-back` case exercises four switches with one button press. Use `files-multi-full` to switch through a fullscreen window and `files-stack-back` to hover over the back arrow of an expanded stack. Synthetic cases include `files`, `files-full`, `files-stack`, `files-stack-cancel`, `files-pass`, `files-cancel` and `files-plain`.

Run `bash tests/verify_files.sh files-mixed` to drag a file into a particular window in a mixed group. The `files-label` and `files-label-full` cases check native drag icon pixels in two screenshots of a private desktop. The `files-multi-same` and `files-multi-merge` cases verify stable row positions and regrouping. Running `bash tests/verify_widget.sh max` or `bash tests/verify_widget.sh full` starts a private Plasma desktop and opens the launcher over a maximized or fullscreen client while checking that the shelf stays hidden.

## Launcher and window tests

Run `bash tests/verify_runner.sh` to open and dismiss KRunner twice over an empty foreground in a private Plasma session. The test watches each activation for unexpected restores.

Run `bash tests/verify_stage.sh` to test in a separate D-Bus session and virtual KWin with four disposable windows. The test checks the toggle, switching, normal minimization, group changes, drag placement and size restoration. SWAPS records the shelf surface's frame swaps and elapsed milliseconds during an animated test. This measures the shelf surface, not the physical display's delivered frame rate.


## Live upgrades

KWin can reuse a cached QML component when a script is upgraded at the same file path. Logins load `contents/ui/main.qml`. Live upgrades use a separate copy at `contents/v121/main.qml` alongside both shaders. After registering the new file as `stage-shelf`, run `qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start`. KWin can reuse a numeric script path that still belongs to another script. Check for the new version’s ready message and confirm the preview dimensions with `python3 tools/check_shelf.py` when there is a staged window and the shelf is unobstructed.

When upgrading from Meta + S, run `python3 tools/migrate_hide.py` after loading the new script, then `python3 tools/migrate_hide.py --check` to verify the saved binding. The migration stops if another action owns Alt + S. Use `bash tests/verify_clicks.sh peek-floating` to check the painted edges of the previews on two consecutive reveals over a floating window and the slide between them. Run `bash tests/verify_clicks.sh overlap-click` to check that the application and the exposed strip each receive their own clicks. Test floating window placement with `bash tests/verify_clicks.sh proximity` and `bash tests/verify_clicks.sh proximity-drag`.

Run `bash tests/verify_upgrade.sh` to reproduce the update in an isolated KWin process. The test starts with a temporary copy of the current script carrying a distinct startup message. It prints the shelf dimensions before upgrading, after a normal reload, and after loading from the fresh directory. `check_shelf.py` reports dimensions for candidate shelf surfaces at the left edge. Optional flags `--counts` and `--apps` show window counts and application identifiers, respectively.


The 1.21 script uses an interactive window sized to the exposed part of the shelf and a separate click-through drag preview. Spacing uses the projected bounds of each stack and an 18 logical pixel gap. Window dimensions are prepared while minimized. Only thumbnail surfaces use perspective.

## Interaction tests

Run `bash tests/verify_clicks.sh basic`, `bash tests/verify_clicks.sh stack`, `bash tests/verify_clicks.sh edges` and `bash tests/verify_clicks.sh cover` to exercise input routing, the window picker, grouping, fullscreen and automatic hiding. The input test runs against a dedicated virtual KWin process on a private session bus and checks its PID before issuing pointer events.

Run `bash tests/verify_clicks.sh samegroup` and `bash tests/verify_clicks.sh mixedgroup` to check the two stacking rules. Use `bash tests/verify_clicks.sh mixedpick` to open a three-app group from different icons, fold it back and select its last window. The return tests use the same isolated pointer and native window moves. They check intermediate frame sizes, elapsed time and the destination. Four sample frames from the synthetic windows are saved under the temporary script’s `contents/ui/` folder. Run `bash tests/verify_clicks.sh return` and substitute `return-preview`, `return-empty`, `return-edge`, `return-stack`, `return-solo` or `return-away` to cover returning a preview mid-drag, the empty shelf, KDE edge tiling, a shared stack, a single foreground window and dragging back out before release.

Use `bash tests/verify_clicks.sh desktops` and `bash tests/verify_clicks.sh desktops-empty` for ten switches each between populated and empty workspaces. These tests watch every client minimization change. The `swap` case samples the opacity of returning cards, measures travel and checks timing against the native window animation. The `fold`, `cover`, `minimize` and `minimize-solo` cases cover opening and closing the picker, fullscreen motion and sending windows to the shelf.

Run `bash tests/verify_clicks.sh shortcut-dock` to hide a window with the registered shortcut, check its shelf and switcher flags and move its test icon, then restore the same window through Plasma’s TasksModel. The test checks the center of the initial and updated icon and both animation durations. The `shortcut-dock-last` case repeats this with only one client and no shelf surface. Run `bash tests/verify_clicks.sh spectacle` for a full-screen capture of the virtual desktop, a rendered editor preview and a restore from the shelf. The `spectacle-region` case checks that the temporary selector leaves the current group intact. The `reading` case compares text in resting and hovered cards, verifies the overlay stays closed on a long hover, then clicks a card to check activation. The `shortcut`, `shortcut-last`, `shortcut-stack` and `shortcut-pair` cases exercise normal windows, the last visible window, a shared app stack and a custom group.

Use `bash tests/verify_clicks.sh peek-wallpaper` and `bash tests/verify_clicks.sh peek-min` to check that the shelf stays visible without a foreground window and a preview can still be opened. Run `bash tests/verify_clicks.sh peek-full`, then try `peek-max`. The virtual pointer checks that the shelf slides out, remains interactive, hides on leave and can be reopened. Use `open-strip` and `select-strip` to check contraction on launch and restoration. Use `close-strip` to measure the shelf width and card movement after closing an overlapping window. Use `peek-swap-band` to check two hover cycles on a partially covered shelf, including a click on the expanded preview. Use `peek-swap-full` and `peek-swap-max` to switch into an overlapping floating window and measure the third slide after landing. The fullscreen and maximized cases switch back to the original app and verify that the shelf holds still until the outgoing preview lands. Each case uses `verify_slide.py` to measure travel, duration and opacity in rendered frames across two hides and two reveals.

## Wallpaper action

The Plasma containment action sends the named StageShelfDesktop shortcut to KWin. It has no global pointer listener. The installer backs up the current Plasma configuration under `~/.local/state/stage-shelf/`, checks the unmodified left button is free and sets a plugin path for the Plasma Shell user service. Other mouse bindings are unchanged.

Build with `bash desktop-click/build.sh` on this KDE installation. Run `bash tests/verify_desktop.sh`, `bash tests/verify_desktop.sh 1` and `bash tests/verify_desktop.sh 3 grouped` for private Plasma tests. Each starts the shelf automatically, drags across the wallpaper, clicks twice and checks the window and motion states.

Use `bash desktop-click/configure.sh install` to enable it or `bash desktop-click/configure.sh remove` to disconnect the wallpaper action. Both restart Plasma Shell, so save open widget edits first. The removal leaves the standalone KWin shelf and its keyboard shortcut available.
