# Install Stage Shelf 1.21

[Overview](README.md) · [Controls](docs/USAGE.md) · [Build from source](docs/DEVELOPMENT.md)

These instructions target **KDE Plasma 6 on Wayland**. The tested environment is CachyOS with KWin 6.8.4. Other KWin versions may expose different scripting interfaces.

## 1. Check your session

Download and extract the repository, then open a terminal in the folder containing this file. Run the commands as your desktop user, without sudo.

```bash
echo "$XDG_SESSION_TYPE"
kwin_wayland --version
command -v kpackagetool6 kwriteconfig6 qdbus6
```

Expect `wayland`, a KWin 6 version and paths to all three commands. On Arch-based systems the tools come from KPackage, KConfig and Qt 6 Tools. Install missing dependencies through your distribution’s package manager before continuing.

Save your work. In **System Settings → Desktop Effects**, note your current minimize effect so you can restore it later. Stage Shelf Motion replaces that effect. The commands below assume KDE’s Squash effect. If you use another minimize effect, disable it in Desktop Effects first.

## 2. Install the two packages

For a fresh installation, run both commands from the repository root.

```bash
kpackagetool6 --type KWin/Script --install "$PWD/packages/Stage-Shelf.kwinscript"
kpackagetool6 --type KWin/Effect --install "$PWD/packages/Stage-Shelf-Motion.kwineffect"
```

If a package is already installed, see [updating](#updating). Continue once both packages are installed.

## 3. Enable the shelf and animations

```bash
kwriteconfig6 --file kwinrc --group Plugins --key stage-shelfEnabled --type bool true
kwriteconfig6 --file kwinrc --group Plugins --key squashEnabled --type bool false
kwriteconfig6 --file kwinrc --group Plugins --key stage-shelf-motionEnabled --type bool true
```

**Log out of Plasma and sign back in.** The shelf will start on subsequent logins. This avoids loading a cached version of the script.

## 4. Verify the installation

Open two ordinary, unpinned windows on the same desktop. Move the foreground window away from the left edge. You should see a preview of the other window. Click it to swap windows. Minimize the last foreground window and confirm the previews remain visible.

If the shelf is hidden, press **Meta + Ctrl + S** or touch the left edge below the panel. With no previews available the shelf has nothing to display.

```bash
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.isScriptLoaded stage-shelf
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded stage-shelf-motion
```

Both commands should return `true`. Also check the previews visually because registration alone does not confirm that the interface started.

## Optional features

The core shelf works without the following additions. Native builds require a C++20 compiler, pkg-config and Qt 6 development files. The scripts use Arch-style paths such as `/usr/lib/qt6/moc`. Adjust these paths if your distribution differs.

### Wallpaper clicks

Requires Plasma development headers, KF6 CoreAddons, Qt 6 Widgets and D-Bus, and the active `plasma-plasmashell.service` user service. Save any open widget edits first. **Installation and removal restart Plasma Shell**, briefly hiding the desktop and panels.

```bash
bash desktop-click/build.sh
bash desktop-click/configure.sh install
```

The installer backs up the Plasma configuration under `~/.local/state/stage-shelf/`. It stops if the left click is already assigned to another action or the session has a conflicting Qt plugin path. Click empty wallpaper twice to test hiding and restoring a group.

### File drag helper

Requires LayerShellQt and Qt 6 Widgets and D-Bus. This helper keeps the dragged file icon moving while the pointer crosses previews. The receiving app handles the drop.

```bash
bash drag-guard/build.sh
bash drag-guard/install.sh
```

Sign out and back in if D-Bus has not picked up the new service. Test with a disposable file by hovering over a preview until the target opens, then moving into the destination before releasing.

### Application launcher

Add **Show Stage Shelf** to your application menu for keyboard-free access.

```bash
install -Dm644 tools/toggle-stage-shelf.desktop "${XDG_DATA_HOME:-$HOME/.local/share}/applications/toggle-stage-shelf.desktop"
```

## Updating

The script and effect have separate version numbers. Check your installed copies first.

```bash
data="${XDG_DATA_HOME:-$HOME/.local/share}"
grep '"Version"' "$data/kwin/scripts/stage-shelf/metadata.json" "$data/kwin/effects/stage-shelf-motion/metadata.json"
```

This release includes Stage Shelf 1.21 and Motion 1.1. Run only the upgrade command for each older package. Then log out and back in.

```bash
kpackagetool6 --type KWin/Script --upgrade "$PWD/packages/Stage-Shelf.kwinscript"
kpackagetool6 --type KWin/Effect --upgrade "$PWD/packages/Stage-Shelf-Motion.kwineffect"
```

Rebuild optional native helpers after incompatible Qt or Plasma changes. See the [developer guide](docs/DEVELOPMENT.md) for live reload testing.

## Troubleshooting

- **Loaded but no previews** — Check that at least one other eligible window is open. Run `qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start` and try **Meta + Ctrl + S**. If needed, log out and back in.
- **Two animations play** — In Desktop Effects, keep only Stage Shelf Motion enabled for minimization.
- **A shortcut does nothing** — Open System Settings → Shortcuts, search for Stage Shelf and resolve conflicts. Motion 1.1 still mentions Meta + S in its description. The current script binds **Alt + S** to hide windows in the dock. Regular Minimize keeps them on the shelf.
- **A native build fails** — Check include paths and Qt versions. You can continue using the prebuilt packages without either optional helper.

## Disable or remove

Restore any windows hidden with **Alt + S** from your dock first. If you installed the wallpaper action, disconnect it **before** removing the script.

```bash
bash desktop-click/configure.sh remove
```

In **System Settings → KWin Scripts**, disable Stage Shelf. In **Desktop Effects**, disable Stage Shelf Motion and re-enable your previous minimize effect. Apply the changes. Log out and back in, then remove the two packages if desired.

```bash
kpackagetool6 --type KWin/Script --remove stage-shelf
kpackagetool6 --type KWin/Effect --remove stage-shelf-motion
```

If you installed optional components, remove only their corresponding files after disconnecting the wallpaper action.

```bash
data="${XDG_DATA_HOME:-$HOME/.local/share}"
rm -f "$data/applications/toggle-stage-shelf.desktop"
rm -f "$data/dbus-1/services/local.StageShelf.DragGuard.service"
rm -f "$HOME/.local/libexec/stage-shelf-drag-guard"
rm -f "$HOME/.local/lib/stage-shelf/plugins/plasma/containmentactions/local.stageshelf.reveal.so"
rm -f "$HOME/.config/systemd/user/plasma-plasmashell.service.d/stage-shelf.conf.disabled"
```

Your Plasma configuration backups remain under `~/.local/state/stage-shelf/`.
