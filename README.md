# VS Code Start Menu Icon Fix

## Background

VS Code [reshuffled its Windows install layout in 1.109.0](https://code.visualstudio.com/updates/v1_109) ("Redesigned installation layout for Windows"). Resource files now sit at `<install>\<hash>\resources\app\resources\win32\code_*.png`, and that hash is regenerated on every update.

Early builds shipped a `Code.VisualElementsManifest.xml` with incorrect paths to the tile images. VS Code fixed the packaging bug in 1.112.0. [Upstream fix](https://github.com/microsoft/vscode/pull/300685)

The tile can still go blank after an update. On Windows 10 22H2 with VS Code 1.150.0 (User Setup), both PNGs in the manifest existed, but Windows Shell still pointed to the previous build's deleted directory. Updating the Start Menu shortcut's last-write time made the Shell resolve both the 70×70 and 150×150 images from the current build. [Community reports](https://github.com/microsoft/vscode/issues/322323)

## How it works

1. Find the version directory under the install root that contains both `code_150x150.png` and `code_70x70.png`. If several match, the script warns and uses the most recently modified one.
2. If the manifest paths differ, back up `Code.VisualElementsManifest.xml` to `*.bak.yyyyMMddHHmmss`, then update `Square150x150Logo` and `Square70x70Logo` to point at the two PNGs.
3. Refresh the matching Start Menu shortcut's last-write time so Windows re-reads the tile manifest. This preserves the shortcut's contents, including its target and comment. Use `-SkipShortcutRefresh` to skip this step.

## Usage

```powershell
# Dry run -- recommended; shows what would change
powershell -NoProfile -ExecutionPolicy Bypass -File .\vscode-start-menu-icon-fix.ps1 -WhatIf

# Apply
powershell -NoProfile -ExecutionPolicy Bypass -File .\vscode-start-menu-icon-fix.ps1

# Verbose -- also logs how many .lnk files were scanned, etc.
powershell -NoProfile -ExecutionPolicy Bypass -File .\vscode-start-menu-icon-fix.ps1 -Verbose
```

A system-wide install (`C:\Program Files\Microsoft VS Code`) needs an elevated PowerShell session; the script will warn you if it spots a system-wide path without admin rights. A per-user install (`%LOCALAPPDATA%\Programs\Microsoft VS Code`) runs without elevation.

### Parameters

| Parameter              | Description                                                  |
| ---------------------- | ------------------------------------------------------------ |
| `-InstallDir <path>`   | Override the auto-detected install directory. By default the script tries `%LOCALAPPDATA%\Programs\Microsoft VS Code`, then `Program Files`, then `Program Files (x86)`. |
| `-SkipShortcutRefresh` | Touch the manifest only; leave Start Menu shortcuts alone.   |
| `-WhatIf` / `-Verbose` | Standard `CmdletBinding(SupportsShouldProcess)` switches.    |

### Check which images Windows is using

For stable VS Code on Windows 10, run this in PowerShell before and after the repair. Compare the two paths with the entries in `Code.VisualElementsManifest.xml` next to `Code.exe`. Relative paths are resolved from that installation directory.

```powershell
$shell = New-Object -ComObject Shell.Application
$tile = $shell.Namespace('shell:AppsFolder').ParseName('Microsoft.VisualStudioCode')
$tile.ExtendedProperty('System.Tile.Square70x70LogoPath')
$tile.ExtendedProperty('System.Tile.Square150x150LogoPath')
```

## Workaround for future updates

If the tile repeatedly goes blank on Windows 10 with **VS Code User Setup**, you can change how the built-in updater installs new versions. In VS Code, run **Preferences: Open User Settings (JSON)** and add the following property to the existing settings object.

```json
{
    "update.enableWindowsBackgroundUpdates": false
}
```

With the default update mode, VS Code still checks for and downloads updates automatically. When you restart to update, the regular installer runs and recreates the Start Menu shortcut. That restart can take longer. In 1.150.0 the background installer skips an existing shortcut, which can leave Windows using the previous build's tile paths. This workaround follows the installer code. Its effect on the tile across the next upgrade still needs verification. [Update service](https://github.com/microsoft/vscode/blob/c1c08d4bc39acf595a956a93846b9cd257d466af/src/vs/platform/update/electron-main/updateService.win32.ts#L326-L331) · [Installer shortcut rule](https://github.com/microsoft/vscode/blob/c1c08d4bc39acf595a956a93846b9cd257d466af/build/win32/code.iss#L1539-L1542)

If you use Settings Sync and want this change only on this computer, add `"update.enableWindowsBackgroundUpdates"` to your `settingsSync.ignoredSettings` array, keeping any existing entries. To restore the default behavior, remove the background-update setting and the ignore entry you added. [Settings Sync](https://code.visualstudio.com/docs/configure/settings-sync#_configure-synced-data)

## References

- Original diagnosis and shortcut refresh by [@mercury233](https://github.com/mercury233) in [microsoft/vscode#293098](https://github.com/microsoft/vscode/issues/293098).
- File association icons in Explorer also use files under the version directory. [microsoft/vscode#295465](https://github.com/microsoft/vscode/issues/295465)
- Upstream tracking issue for missing icons after updates. [microsoft/vscode#311174](https://github.com/microsoft/vscode/issues/311174)
