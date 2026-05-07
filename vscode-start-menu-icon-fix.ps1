[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$InstallDir,
    [switch]$SkipShortcutRefresh
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Resolve-CodeInstallDir {
    param([string]$PreferredInstallDir)

    if (-not [string]::IsNullOrWhiteSpace($PreferredInstallDir)) {
        $candidate = (Resolve-Path -LiteralPath $PreferredInstallDir).Path
        if (-not (Test-Path -LiteralPath (Join-Path $candidate "Code.exe") -PathType Leaf)) {
            throw "The provided InstallDir does not contain Code.exe: $candidate"
        }
        return $candidate
    }

    $defaults = @(
        (Join-Path $env:LOCALAPPDATA "Programs\Microsoft VS Code"),
        (Join-Path $env:ProgramFiles "Microsoft VS Code")
    )
    $progX86 = ${env:ProgramFiles(x86)}
    if (-not [string]::IsNullOrWhiteSpace($progX86)) {
        $defaults += Join-Path $progX86 "Microsoft VS Code"
    }

    foreach ($candidate in $defaults) {
        $codeExe = Join-Path $candidate "Code.exe"
        if (Test-Path -LiteralPath $codeExe -PathType Leaf) {
            return $candidate
        }
    }

    throw "Could not find VS Code installation folder automatically. Use -InstallDir to specify it."
}

function Find-CodeHashFolder {
    param([string]$RootDir)

    $candidates = @(Get-ChildItem -LiteralPath $RootDir -Directory | Where-Object {
            ($_.Name -match '^[0-9a-f]{6,}$') -and
            (Test-Path -LiteralPath (Join-Path $_.FullName "resources\app\resources\win32\code_150x150.png") -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $_.FullName "resources\app\resources\win32\code_70x70.png") -PathType Leaf)
        })

    if ($candidates.Count -eq 0) {
        throw "Could not find a hash folder with code_150x150.png and code_70x70.png under: $RootDir"
    }

    if ($candidates.Count -gt 1) {
        Write-Warning "Multiple candidate hash folders found. Using the most recently modified one."
    }

    return $candidates | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Update-VisualElementsManifest {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string]$RootDir,
        [string]$HashFolderName
    )

    $manifestPath = Join-Path $RootDir "Code.VisualElementsManifest.xml"
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        throw "Could not find Code.VisualElementsManifest.xml in: $RootDir"
    }

    [xml]$xml = Get-Content -LiteralPath $manifestPath -Raw
    $visualElements = $xml.SelectSingleNode('/Application/VisualElements')
    if (-not $visualElements) {
        throw "Invalid manifest: missing Application/VisualElements node."
    }

    $new150 = "$HashFolderName\resources\app\resources\win32\code_150x150.png"
    $new70 = "$HashFolderName\resources\app\resources\win32\code_70x70.png"

    $current150 = $visualElements.GetAttribute("Square150x150Logo")
    $current70 = $visualElements.GetAttribute("Square70x70Logo")
    $changed = ($current150 -ne $new150) -or ($current70 -ne $new70)

    $backupPath = $null
    if ($changed) {
        $backupPath = "$manifestPath.bak.$(Get-Date -Format 'yyyyMMddHHmmss')"
        if ($PSCmdlet.ShouldProcess($manifestPath, "Create backup and update Square150x150Logo/Square70x70Logo")) {
            Copy-Item -LiteralPath $manifestPath -Destination $backupPath -Force
            $visualElements.SetAttribute("Square150x150Logo", $new150)
            $visualElements.SetAttribute("Square70x70Logo", $new70)
            $xml.Save($manifestPath)
        }
    }

    return [pscustomobject]@{
        ManifestPath = $manifestPath
        BackupPath   = $backupPath
        Changed      = $changed
        Square150    = $new150
        Square70     = $new70
    }
}

function Update-VSCodeShortcutComment {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param([string]$CodeExePath)

    $startMenuRoots = @(
        (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"),
        (Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs")
    ) | Where-Object { Test-Path -LiteralPath $_ -PathType Container }

    $shortcutFiles = @()
    foreach ($root in $startMenuRoots) {
        $found = @(Get-ChildItem -LiteralPath $root -Filter "*.lnk" -Recurse -ErrorAction SilentlyContinue)
        Write-Verbose "Scanned $($found.Count) shortcut(s) under $root"
        $shortcutFiles += $found
    }

    if ($shortcutFiles.Count -eq 0) {
        throw "No Start Menu shortcuts found to update."
    }

    Write-Verbose "Total shortcuts to inspect: $($shortcutFiles.Count)"

    $wsh = New-Object -ComObject WScript.Shell
    $targetShortcut = $null

    foreach ($shortcutFile in $shortcutFiles) {
        try {
            $shortcut = $wsh.CreateShortcut($shortcutFile.FullName)
            if ([string]::IsNullOrWhiteSpace($shortcut.TargetPath)) {
                continue
            }

            $resolvedTarget = [System.IO.Path]::GetFullPath($shortcut.TargetPath)
            if ($resolvedTarget -ieq $CodeExePath) {
                $targetShortcut = [pscustomobject]@{
                    FilePath = $shortcutFile.FullName
                    Shortcut = $shortcut
                }
                break
            }
        }
        catch {
            continue
        }
    }

    if (-not $targetShortcut) {
        throw "Could not find a Start Menu shortcut that targets: $CodeExePath"
    }

    $newComment = "VS Code icon refresh $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    $oldComment = $targetShortcut.Shortcut.Description

    if ($PSCmdlet.ShouldProcess($targetShortcut.FilePath, "Update shortcut comment")) {
        $targetShortcut.Shortcut.Description = $newComment
        $targetShortcut.Shortcut.Save()
    }

    [System.Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) | Out-Null

    return [pscustomobject]@{
        ShortcutPath = $targetShortcut.FilePath
        OldComment   = $oldComment
        NewComment   = $newComment
    }
}

$resolvedInstallDir = Resolve-CodeInstallDir -PreferredInstallDir $InstallDir

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$isUserInstall = $resolvedInstallDir.StartsWith($env:LOCALAPPDATA, [System.StringComparison]::OrdinalIgnoreCase)
if (-not $isAdmin -and -not $isUserInstall) {
    Write-Warning "Detected a system-wide install at $resolvedInstallDir. You probably need to run this script as Administrator (writes to the manifest will fail otherwise)."
}

$codeExePath = Join-Path $resolvedInstallDir "Code.exe"
$hashFolder = Find-CodeHashFolder -RootDir $resolvedInstallDir

$manifestResult = Update-VisualElementsManifest -RootDir $resolvedInstallDir -HashFolderName $hashFolder.Name

$shortcutResult = $null
if (-not $SkipShortcutRefresh) {
    $shortcutResult = Update-VSCodeShortcutComment -CodeExePath $codeExePath
}

Write-Host "VS Code install dir: $resolvedInstallDir"
Write-Host "Hash folder:         $($hashFolder.Name)"
Write-Host "Manifest path:       $($manifestResult.ManifestPath)"
Write-Host "Manifest changed:    $($manifestResult.Changed)"
if ($manifestResult.BackupPath) {
    Write-Host "Manifest backup:     $($manifestResult.BackupPath)"
}
Write-Host "Square150x150Logo:   $($manifestResult.Square150)"
Write-Host "Square70x70Logo:     $($manifestResult.Square70)"

if ($shortcutResult) {
    Write-Host "Shortcut path:       $($shortcutResult.ShortcutPath)"
    Write-Host "Shortcut comment:    $($shortcutResult.NewComment)"
}
else {
    Write-Host "Shortcut refresh:    skipped"
}
