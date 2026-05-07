# VS Code Start Menu Icon Fix

## Background

VS Code [reshuffled its Windows install layout in 1.109.0](https://code.visualstudio.com/updates/v1_109) ("Redesigned installation layout for Windows"). Resource files now sit at `<install>\<hash>\resources\app\resources\win32\code_*.png`, and that hash is regenerated on every update.

`Code.VisualElementsManifest.xml` keeps pointing at the previous hash, so Windows can't find the icons when it draws the Start Menu tile and falls back to the generic placeholder. The same wiring breaks file-association icons in File Explorer.

It's been broken since 1.109.0 and still reproduces on 1.116+ as of 2026-05-07 (see #311174 below). Each major release tends to bring it back.

## How it works

1. Find the current hash directory under the install root -- a hex-named folder holding both `code_150x150.png` and `code_70x70.png`.
2. Rewrite `Square150x150Logo` and `Square70x70Logo` in `Code.VisualElementsManifest.xml` to point at `<hash>\resources\app\resources\win32\code_*.png`, dropping a `*.bak.yyyyMMddHHmmss` next to the original first.
3. (Optional) Tweak the shortcut's `Description` -- that prods the shell into re-reading the manifest, refreshing the tile straight away.

It's idempotent: when the manifest is already correct, step 2 is a no-op and only the shortcut comment gets touched.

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

## References

- Original diagnosis by [@mercury233](https://github.com/mercury233) in [microsoft/vscode#293098](https://github.com/microsoft/vscode/issues/293098). This repo just wraps that comment up as a script, with a backup, idempotency, `-WhatIf` support, and an admin pre-check on top.
- [microsoft/vscode#295465](https://github.com/microsoft/vscode/issues/295465). File Explorer's association icons break for the same reason; the issue body has the clearest description of the hash directory layout.
- [microsoft/vscode#311174](https://github.com/microsoft/vscode/issues/311174). Still reproducing on 1.116.0; tile and desktop icons go missing after each auto-update.
