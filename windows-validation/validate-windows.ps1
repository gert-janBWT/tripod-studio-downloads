$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'Programs\Tripod Studio Accounts'
$download = Join-Path $env:RUNNER_TEMP 'bwt-installers'
$inventoryPath = 'App/resources/app/update-installation.json'
$repo = 'gert-janBWT/tripod-studio-downloads'
New-Item -ItemType Directory -Path $download -Force | Out-Null

function Fetch([string]$version, [string]$name, [string]$hash) {
    $file = Join-Path $download $name
    gh release download "accounts-accounts-$version" --repo $repo --pattern $name --dir $download
    if ($LASTEXITCODE) { throw "Download failed for $name" }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $hash) { throw "Hash mismatch for $name" }
    return $file
}

function Install([string]$file) {
    Write-Output "Running $(Split-Path -Leaf $file)"
    if ((Split-Path -Leaf $file) -eq 'Uninstall.exe') {
        $process = Start-Process -FilePath $file -ArgumentList '/S' -Wait -PassThru
        if ($process.ExitCode) { throw "Uninstall exited $($process.ExitCode)" }
        return
    }
    # Explorer does not pass PowerShell 7's module path to the legacy host.
    # Give the native installer the same Windows PowerShell environment as users.
    $modulePath = $env:PSModulePath
    try {
        $env:PSModulePath = $null
        $process = Start-Process -FilePath $file -ArgumentList '/S' -PassThru
    } finally { $env:PSModulePath = $modulePath }
    if (!$process.WaitForExit(90000)) {
        $timings = Join-Path $root 'App/update-timing.json'
        if (Test-Path -LiteralPath $timings) { Get-Content -Raw -LiteralPath $timings | Write-Output }
        try {
            Add-Type -AssemblyName UIAutomationClient
            Add-Type -AssemblyName UIAutomationTypes
            $pidCondition = [System.Windows.Automation.PropertyCondition]::new(
                [System.Windows.Automation.AutomationElement]::ProcessIdProperty, $process.Id)
            $windows = [System.Windows.Automation.AutomationElement]::RootElement.FindAll(
                [System.Windows.Automation.TreeScope]::Children, $pidCondition)
            foreach ($window in $windows) {
                Write-Output "Setup window: $($window.Current.Name)"
                foreach ($element in $window.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
                    if ($element.Current.Name) { Write-Output $element.Current.Name }
                }
            }
        } catch { Write-Output $_ }
        $process.Kill()
        throw "Setup did not exit for $file"
    }
    if ($process.ExitCode) { throw "Setup exited $($process.ExitCode) for $file" }
}

function Assert-Installation([string]$version) {
    $inventory = Get-Content -Raw -LiteralPath (Join-Path $root $inventoryPath) | ConvertFrom-Json
    if ($inventory.product -ne 'accounts' -or $inventory.edition -ne 'accounts' -or $inventory.version -ne $version) { throw 'Wrong product or version installed' }
    foreach ($entry in $inventory.files) {
        $path = Join-Path $root $entry.path
        $file = Get-Item -LiteralPath $path
        if ($file.Length -ne $entry.size) { throw "Wrong file length: $($entry.path)" }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256) { throw "Wrong file hash: $($entry.path)" }
    }
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioAccounts'
    $entry = Get-ItemProperty $key
    if ($entry.InstallLocation -ne $root -or $entry.DisplayName -ne 'BWT Studios') { throw 'Wrong installed product identity' }
    if ($version -eq '1.1.27' -and $entry.DisplayVersion -ne 'v1.1.027beta') { throw 'Wrong Windows display version' }
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'BWT Studios\BWT Studios.lnk'
    if (!(Test-Path -LiteralPath $shortcut)) { throw 'Program shortcut missing' }
    if ($version -in @('1.1.16', '1.1.27')) {
        $association = Get-ItemProperty 'HKCU:\Software\Classes\BWTStudios.Document\shell\open\command'
        if ($association.'(default)' -notlike '*BWT Studios.exe*') { throw 'Native .studio handler missing' }
    }
    Write-Output "Verified $version, $(@($inventory.files).Count) files, Windows registration and shortcuts."
}


$target = '1.1.27'
$feed = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'candidate.json') | ConvertFrom-Json
$baseVersion = $env:BWT_BASE_VERSION
if ($baseVersion -eq 'clean') {
    $package = Fetch $target "accounts-accounts-$target-win-x64.exe" $feed.release.sha256
    if ((Get-Item -LiteralPath $package).VersionInfo.FileVersion -ne "$target.0") { throw 'Wrong Setup file version' }
    Install $package
    Assert-Installation $target
} else {
    $baseFull = (Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'bases.json') | ConvertFrom-Json -AsHashtable)[$baseVersion]
    if (!$baseFull) { throw 'No pinned base installer' }
    $base = Fetch $baseVersion "accounts-accounts-$baseVersion-win-x64.exe" $baseFull
    $patchInfo = $feed.release.patches | Where-Object { $_.baseVersion -eq $baseVersion }
    if ($baseVersion -eq '1.1.20') {
        if ($patchInfo) { throw 'Expected a full installation over this base' }
        $patch = Fetch $target "accounts-accounts-$target-win-x64.exe" $feed.release.sha256
    } else {
        if (!$patchInfo) { throw 'Missing direct patch from this base' }
        $patch = Fetch $target "accounts-accounts-$target-from-$baseVersion-patch-win-x64.exe" $patchInfo.sha256
    }
    if ((Get-Item -LiteralPath $patch).VersionInfo.FileVersion -ne "$target.0") { throw 'Wrong version' }
    Install $base
    Assert-Installation $baseVersion
    $profile = Join-Path $env:APPDATA 'Tripod Studio Accounts'
    New-Item -ItemType Directory -Force -Path $profile | Out-Null
    $profileNote = Join-Path $profile 'validation-preferences.txt'
    $document = Join-Path $root 'validation-local.studio'
    Set-Content -LiteralPath $profileNote -Value 'account data'
    Set-Content -LiteralPath $document -Value 'user-owned file'
    Install $patch
    Assert-Installation $target
    if ($patchInfo) {
        $timings = Get-Content -Raw -LiteralPath (Join-Path $root 'App/update-timing.json') | ConvertFrom-Json
        if ($timings.result -ne 'success') { throw 'Small update did not report success' }
        $timings | ConvertTo-Json -Depth 4 -Compress | Write-Output
    }
    if ((Get-Content -LiteralPath $profileNote) -ne 'account data') { throw 'Account data changed' }
    if ((Get-Content -LiteralPath $document) -ne 'user-owned file') { throw 'Unowned file changed' }
}
# Exercise the packaged window under the runner's disposable Windows profile.
if ($baseVersion -in @('clean', '1.1.26', '1.1.20')) {
    $record = Join-Path $env:APPDATA 'Tripod Studio Accounts\last-startup.json'
    $started = Get-Date
    $app = Start-Process -FilePath (Join-Path $root 'App\BWT Studios.exe') -PassThru
    $seen = $false
    for ($i=0; $i -lt 100; $i++) {
        Start-Sleep -Milliseconds 400
        $app.Refresh()
        if ($app.HasExited) { throw 'Application exited before startup check' }
        if ((Test-Path $record) -and (Get-Item $record).LastWriteTime -ge $started) {
            $startup = Get-Content -Raw -LiteralPath $record | ConvertFrom-Json
            if ($startup.version -eq 'v1.1.027beta' -and 'window-shown' -in $startup.phases.phase) {
                $seen = $true
                break
            }
        }
    }
    if (!$seen) { throw 'No confirmation that the application opened' }
    Write-Output 'Studio reached its first Windows window.'
    Start-Sleep -Seconds 2
    $app.Refresh()
    if (!$app.CloseMainWindow() -or !$app.WaitForExit(30000)) { throw 'Studio did not close normally' }
    Write-Output 'Studio closed normally.'
}
$uninstaller = Join-Path $root 'App/Uninstall.exe'
Install $uninstaller
if (Test-Path -LiteralPath (Join-Path $root $inventoryPath)) { throw 'Uninstall left the installed manifest behind' }
if (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioAccounts') { throw 'Uninstall left product registration behind' }
if ($document -and (Get-Content -LiteralPath $document) -ne 'user-owned file') { throw 'Uninstall removed the unowned file' }
Write-Output 'Native uninstall verified.'
