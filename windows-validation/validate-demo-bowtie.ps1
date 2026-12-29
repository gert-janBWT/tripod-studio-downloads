$ErrorActionPreference = 'Stop'
$root = Join-Path $env:LOCALAPPDATA 'Programs\Tripod Studio Demolition'
$download = Join-Path $env:RUNNER_TEMP 'bwt-installers'
$inventoryPath = 'App/resources/app/update-installation.json'
$repo = $env:GITHUB_REPOSITORY
$target = '0.2.65'
$edition = 'demolition-demolition'
New-Item -ItemType Directory -Path $download -Force | Out-Null

function Fetch([string]$version, [string]$name, [string]$hash) {
    $file = Join-Path $download $name
    gh release download "$edition-$version" --repo $repo --pattern $name --dir $download
    if ($LASTEXITCODE) { throw "Download failed for $name" }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $hash) { throw "Hash mismatch for $name" }
    return $file
}

function Assert-Identity([string]$file, [string]$kind) {
    $version = (Get-Item -LiteralPath $file).VersionInfo
    if ($version.FileVersion -cne "$target.0" -or $version.ProductVersion -cne 'd.2.065') { throw 'Wrong Setup file version' }
    if ($version.ProductName -cnotin @('Tripod Studio Demolition','BWT Studios Demolition')) { throw 'Wrong product identity' }
    if ($version.FileDescription -cne "$($version.ProductName) d.2.065 $kind") { throw 'Wrong package kind' }
    if ((Get-AuthenticodeSignature -LiteralPath $file).Status -ne 'NotSigned') { throw 'Wrong preview signature status' }
}

function Install([string]$file) {
    Write-Output "Running $(Split-Path -Leaf $file)"
    if ((Split-Path -Leaf $file) -eq 'Uninstall.exe') {
        # The NSIS executable launches a temporary copy. Check both the
        # launcher exit code and the actual footprint after the copy runs.
        $process = Start-Process -FilePath $file -ArgumentList '/S' -PassThru
        if (!$process.WaitForExit(60000)) { throw 'Uninstall launcher timed out' }
        if ($process.ExitCode) { throw "Uninstall exited $($process.ExitCode)" }
        $limit = (Get-Date).AddSeconds(60)
        while ((Test-Path -LiteralPath (Join-Path $root $inventoryPath)) -or
               (Test-Path -LiteralPath (Join-Path $root 'App\Tripod Studio Demolition.exe')) -or
               (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioDemolition')) {
            if ((Get-Date) -ge $limit) {
                Get-Process | Where-Object { $_.MainWindowTitle -like '*Demolition*' -or $_.Path -like "$root*" } | Select-Object Name, MainWindowTitle, Id
                throw 'Uninstaller did not remove the application'
            }
            Start-Sleep -Milliseconds 250
        }
        return
    }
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
            $condition = [System.Windows.Automation.PropertyCondition]::new([System.Windows.Automation.AutomationElement]::ProcessIdProperty,$process.Id)
            foreach ($window in [System.Windows.Automation.AutomationElement]::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children,$condition)) {
                foreach ($element in $window.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)) {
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
    if ($inventory.product -ne 'demolition' -or $inventory.edition -ne 'demolition' -or $inventory.version -ne $version) { throw 'Wrong product or version installed' }
    foreach ($entry in $inventory.files) {
        $path = Join-Path $root $entry.path
        if ((Get-Item -LiteralPath $path).Length -ne $entry.size) { throw "Wrong file length: $($entry.path)" }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256) { throw "Wrong file hash: $($entry.path)" }
    }
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioDemolition'
    $entry = Get-ItemProperty $key
    if ($entry.InstallLocation -ne $root -or $entry.DisplayName -ne 'BWT Studios Demolition') { throw 'Wrong installed product identity' }
    if ($version -eq $target -and $entry.DisplayVersion -ne 'v2.1.065demo') { throw 'Wrong Windows display version' }
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'BWT Studios Demolition\BWT Studios Demolition.lnk'
    if (!(Test-Path -LiteralPath $shortcut)) { throw 'Program shortcut missing' }
    $shell = Join-Path $root 'App/resources/app/Demolition.html'
    if ($version -eq $target -and !(Select-String -Quiet -SimpleMatch 'function bindBowtiePaletteButton(button,kind)' -LiteralPath $shell)) { throw 'BowTie studio missing' }
    Write-Output "Verified $version, $(@($inventory.files).Count) files, Windows registration and shortcuts."
}

$feed = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'demo-065-feed.json') | ConvertFrom-Json
$baseVersion = $env:BWT_BASE_VERSION
if ($baseVersion -eq 'clean') {
    $package = Fetch $target "$edition-$target-win-x64.exe" $feed.release.sha256
    Assert-Identity $package 'Setup'
    Install $package
    Assert-Installation $target
    # Disposable runner, clean install. Check the real application starts under a machine policy.
    $policyFolder = Join-Path $env:ProgramFiles 'Better Work Together\BWT Studios Demolition'
    if (Test-Path $policyFolder) { throw 'Expected a clean validation machine' }
    New-Item -ItemType Directory -Force -Path $policyFolder | Out-Null
    $policyFile = Join-Path $policyFolder 'policy.json'
    '{"schema":1,"mode":"restricted","updates":"it","audit":true}' | Set-Content -LiteralPath $policyFile -Encoding utf8
    $profile = Join-Path $env:APPDATA 'Tripod Studio Demolition'
    $marker = Join-Path $profile 'last-startup.json'
    $events = Join-Path $profile 'security-events.json'
    $proc = Start-Process -FilePath (Join-Path $root 'App\Tripod Studio Demolition.exe') -PassThru
    try {
        $limit = (Get-Date).AddSeconds(50)
        while (!(Test-Path $marker) -or !(Test-Path $events)) {
            if ($proc.HasExited -or (Get-Date) -gt $limit) { throw 'Restricted startup did not complete' }
            Start-Sleep -Milliseconds 500
        }
        Start-Sleep -Seconds 2
        $phases = Get-Content -Raw -LiteralPath $marker | ConvertFrom-Json
        $log = Get-Content -Raw -LiteralPath $events | ConvertFrom-Json
        if ($phases.version -ne 'v2.1.065demo' -or 'window-shown' -notin $phases.phases.phase -or $proc.HasExited) { throw 'Window not shown' }
        if ('policy.loaded' -notin $log.code) { throw 'Policy was not applied' }
        if (Test-Path (Join-Path $profile 'updates\last-update.json')) { throw 'Unexpected update activity' }
        Write-Output 'Restricted startup and event log verified on Windows.'
    } finally {
        if (!$proc.HasExited) {
            $null = $proc.CloseMainWindow()
            if (!$proc.WaitForExit(15000)) { $proc.Kill($true); throw 'Windows did not close normally' }
        }
        # Wait for the process tree to finish the normal application shutdown.
        $limit = (Get-Date).AddSeconds(30)
        do {
            $remaining = @(Get-Process | Where-Object { $_.Path -like "$root\*" })
            if (!$remaining.Count) { break }
            $remaining | Select-Object Name, Id | Out-Host
            if ((Get-Date) -ge $limit) { throw 'Application process remained after close' }
            Start-Sleep -Milliseconds 500
        } while ($true)
        Write-Output 'All application processes exited normally.'
        Remove-Item -LiteralPath $policyFile
    }
} else {
    $hashes = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'demo-065-bases.json') | ConvertFrom-Json -AsHashtable
    if (!$hashes[$baseVersion]) { throw 'No pinned base installer' }
    $base = Fetch $baseVersion "$edition-$baseVersion-win-x64.exe" $hashes[$baseVersion]
    $patchInfo = $feed.release.patches | Where-Object { $_.baseVersion -eq $baseVersion }
    if ($baseVersion -in @('0.2.5','0.2.6','0.2.7','0.2.8','0.2.9','0.2.10','0.2.11','0.2.12','0.2.13','0.2.14','0.2.15','0.2.16','0.2.17','0.2.18','0.2.19','0.2.20','0.2.21','0.2.22','0.2.23','0.2.24','0.2.25','0.2.26','0.2.27','0.2.28','0.2.29','0.2.30','0.2.31','0.2.32','0.2.33','0.2.34','0.2.35','0.2.36','0.2.37','0.2.38','0.2.39','0.2.40','0.2.41','0.2.42','0.2.43','0.2.44')) {
        if ($patchInfo) { throw 'Expected full setup for this version' }
        $patch = Fetch $target "$edition-$target-win-x64.exe" $feed.release.sha256
        Assert-Identity $patch 'Setup'
    } else {
        if (!$patchInfo) { throw "No direct patch from $baseVersion" }
        $patch = Fetch $target "$edition-$target-from-$baseVersion-patch-win-x64.exe" $patchInfo.sha256
        Assert-Identity $patch 'Update'
    }
    Install $base
    Assert-Installation $baseVersion
    $profile = Join-Path $env:APPDATA 'Tripod Studio Demolition'
    New-Item -ItemType Directory -Force -Path $profile | Out-Null
    $profileNote = Join-Path $profile 'validation-preferences.txt'
    $document = Join-Path $root 'validation-local.bowtie'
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
$uninstaller = Join-Path $root 'App/Uninstall.exe'
Install $uninstaller
if (Test-Path -LiteralPath (Join-Path $root $inventoryPath)) { throw 'Uninstall left the installed manifest behind' }
if (Test-Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\TripodStudioDemolition') { throw 'Uninstall left product registration behind' }
if ($document -and (Get-Content -LiteralPath $document) -ne 'user-owned file') { throw 'Uninstall removed the unowned file' }
Write-Output 'Native uninstall verified.'
