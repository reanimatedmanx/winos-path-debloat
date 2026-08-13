#Requires -Version 7

function Get-PathEntries {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('User', 'Machine')]
        [string]$Scope
    )
    $raw = [System.Environment]::GetEnvironmentVariable('PATH', $Scope)
    if ([string]::IsNullOrWhiteSpace($raw)) { return @() }
    @($raw -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
}

function Get-NormalizedPath([string]$Path) {
    ($Path -replace '/', '\').TrimEnd('\').ToLowerInvariant()
}

function New-PathRecord {
    param(
        [int]$Index,
        [string]$Path,
        [string]$Source
    )
    $exists = Test-Path -LiteralPath $Path -ErrorAction SilentlyContinue
    [PSCustomObject]@{
        Index      = $Index
        Path       = $Path
        Exists     = [bool]$exists
        Status     = if ($exists) { 'VALID' } else { 'DEAD' }
        Source     = $Source
        Normalized = Get-NormalizedPath $Path
    }
}

function Write-ComparableEntries {
    param(
        [Parameter(Mandatory)]
        [object[]]$Items,
        [string]$Indent = '    '
    )
    $srcWidth = [Math]::Max(7, ($Items | ForEach-Object { $_.Source.Length } | Measure-Object -Maximum).Maximum)
    foreach ($item in ($Items | Sort-Object Source, Index)) {
        $color = if ($item.Exists) { 'White' } else { 'DarkGray' }
        $line = '{0}{1}  pos {2,3}  {3,-5}  {4}' -f @(
            $Indent
            $item.Source.PadRight($srcWidth)
            $item.Index
            $item.Status
            $item.Path
        )
        Write-Host $line -ForegroundColor $color
    }
}

function Confirm-Abort([string]$Response) {
    if ($Response.ToUpper() -eq 'Q') {
        Write-Host 'Aborted. No changes made.' -ForegroundColor Red
        exit 0
    }
}

# $env:PATH is Machine+User merged. Only the User scope is safe to rewrite.
$userEntries = Get-PathEntries -Scope User
$machineEntries = Get-PathEntries -Scope Machine

$userResults = @(
    for ($i = 0; $i -lt $userEntries.Count; $i++) {
        New-PathRecord -Index $i -Path $userEntries[$i] -Source User
    }
)
$machineResults = @(
    for ($i = 0; $i -lt $machineEntries.Count; $i++) {
        New-PathRecord -Index $i -Path $machineEntries[$i] -Source Machine
    }
)

$machineByNorm = @{}
foreach ($group in @($machineResults | Group-Object -Property Normalized)) {
    $machineByNorm[$group.Name] = @($group.Group)
}

$userByNorm = @($userResults | Group-Object -Property Normalized)

$duplicateGroups = @(
    $userByNorm |
        Where-Object { $_.Count -gt 1 } |
        ForEach-Object {
            $machineItems = if ($machineByNorm.ContainsKey($_.Name)) { $machineByNorm[$_.Name] } else { @() }
            [PSCustomObject]@{
                Normalized   = $_.Name
                Label        = $_.Group[0].Path
                UserItems    = @($_.Group)
                MachineItems = $machineItems
            }
        }
)

$redundantWithMachine = @(
    $userByNorm |
        Where-Object { $_.Count -eq 1 -and $machineByNorm.ContainsKey($_.Name) } |
        ForEach-Object {
            [PSCustomObject]@{
                Normalized   = $_.Name
                Label        = $_.Group[0].Path
                UserItems    = @($_.Group)
                MachineItems = $machineByNorm[$_.Name]
            }
        }
)

$techPatterns = [ordered]@{
    'Python'       = @('python')
    'Node.js/NVM'  = @('nvm', 'nodejs', 'npm', '\node\', '\node.exe')
    'Java/JDK'     = @('jdk', '\java\', 'graalvm', 'jbang')
    'Go'           = @('go\bin')
    'Rust'         = @('cargo')
    'Flutter/Dart' = @('flutter', 'dart-sdk')
    'JetBrains'    = @('JetBrains', 'Toolbox')
    'VS/MSBuild'   = @('Visual Studio', 'MSBuild')
    'Git'          = @('\Git\')
    'PowerShell'   = @('PowerShell')
    'Docker'       = @('Docker')
    'Conan'        = @('Conan')
    'Graphviz'     = @('Graphviz')
    'Cursor'       = @('cursor')
    'DotNet'       = @('dotnet')
    'Bun'          = @('\bun\', '\.bun\')
    'Pnpm'         = @('pnpm')
    'MongoDB'      = @('mongosh', 'mongodb')
    'MariaDB'      = @('MariaDB')
    'Podman'       = @('Podman')
    'Yarn'         = @('Yarn')
    'NASM'         = @('NASM')
    'CMake'        = @('CMake')
    'OpenSSL'      = @('OpenSSL')
    'Gradle'       = @('Gradle')
    'Moon'         = @('\moon\')
    'Nu'           = @('\nu\', '\.nu\')
    'Slack CLI'    = @('slack-cli')
    'Yazi'         = @('yazi')
    'Zed'          = @('\Zed\')
    'LM Studio'    = @('lmstudio')
    'LibreWolf'    = @('LibreWolf')
    'Jan'          = @('\Jan\')
    'Lens'         = @('\Lens\')
    'VirtualBox'   = @('VirtualBox')
    'AWS CLI'      = @('AWSCLI')
    'Chocolatey'   = @('chocolatey')
    'Scoop'        = @('scoop')
    'ActiveState'  = @('ActiveState')
    'NVIDIA'       = @('NVIDIA')
    'Intel'        = @('Intel')
    'Eclipse'      = @('Eclipse')
    'Neovim'       = @('Neovim')
    'Void'         = @('\Void\')
    'Gpg4win'      = @('Gpg4win', 'GnuPG')
    'BuildTools'   = @('BuildTools')
    'OhMyPosh'     = @('oh-my-posh')
    'VS Code'      = @('VS Code', 'Microsoft VS Code')
    'GitHub'       = @('GitHub')
    'WinGet'       = @('WinGet')
    'Pub Cache'    = @('Pub\Cache')
}

$techMap = [ordered]@{}
foreach ($tech in $techPatterns.Keys) {
    $techMatches = @(
        $userResults | Where-Object {
            foreach ($pat in $techPatterns[$tech]) {
                if ($_.Path -like "*$pat*") { return $true }
            }
            $false
        }
    )
    if ($techMatches.Count -gt 0) {
        $techMap[$tech] = $techMatches
    }
}

$dead = @($userResults | Where-Object { -not $_.Exists })
$decided = @{}

function Set-Decision {
    param([int]$Index, [string]$Decision)
    $decided[$Index] = $Decision
}

function Test-Undecided([int]$Index) {
    -not $decided.ContainsKey($Index)
}

# === REPORT ===
Clear-Host
Write-Host '========================================' -ForegroundColor Cyan
Write-Host '       PATH ANALYSIS REPORT             ' -ForegroundColor Cyan
Write-Host '========================================' -ForegroundColor Cyan
Write-Host "User entries: $($userResults.Count)   Machine entries: $($machineResults.Count) (read-only)" -ForegroundColor Gray
Write-Host ''

if ($dead.Count -gt 0) {
    Write-Host "DEAD USER PATHS (do not exist): $($dead.Count)" -ForegroundColor Red
    Write-ComparableEntries -Items $dead -Indent '  '
    Write-Host ''
}

if ($duplicateGroups.Count -gt 0) {
    Write-Host 'DUPLICATE USER PATHS (same directory, multiple slots):' -ForegroundColor Yellow
    foreach ($dup in $duplicateGroups) {
        $alsoMachine = if ($dup.MachineItems.Count -gt 0) { '  [also on Machine PATH]' } else { '' }
        Write-Host "  $($dup.Label)  ($($dup.UserItems.Count) User copies)$alsoMachine" -ForegroundColor Yellow
        Write-ComparableEntries -Items (@($dup.MachineItems) + @($dup.UserItems))
        Write-Host ''
    }
}

if ($redundantWithMachine.Count -gt 0) {
    Write-Host 'REDUNDANT WITH MACHINE PATH (already on system PATH):' -ForegroundColor Yellow
    foreach ($dup in $redundantWithMachine) {
        Write-Host "  $($dup.Label)" -ForegroundColor Yellow
        Write-ComparableEntries -Items (@($dup.MachineItems) + @($dup.UserItems))
        Write-Host ''
    }
}

Write-Host 'TECHNOLOGY CLUSTERS (multiple User paths for same tool):' -ForegroundColor Magenta
$anyCluster = $false
foreach ($tech in $techMap.Keys) {
    $items = $techMap[$tech]
    if ($items.Count -le 1) { continue }
    $anyCluster = $true
    Write-Host "  $tech ($($items.Count) entries):" -ForegroundColor Magenta
    Write-ComparableEntries -Items $items
}
if (-not $anyCluster) {
    Write-Host '  (none)' -ForegroundColor DarkGray
}
Write-Host ''

# === INTERACTIVE CLEANUP ===
Write-Host '========================================' -ForegroundColor Green
Write-Host '     INTERACTIVE CLEANUP MODE           ' -ForegroundColor Green
Write-Host '========================================' -ForegroundColor Green
Write-Host 'Only the User PATH will be modified. Machine PATH is shown for comparison.' -ForegroundColor Gray
Write-Host 'For each entry, press:' -ForegroundColor White
Write-Host '  [K]eep | [R]emove | [S]kip this tech group | [Q]uit without saving' -ForegroundColor Gray
Write-Host ''

if ($dead.Count -gt 0) {
    Write-Host '--- DEAD PATHS ---' -ForegroundColor Red
    foreach ($item in $dead) {
        $resp = Read-Host "[$($item.Index)] $($item.Path) [R]emove (default) / [K]eep / [Q]uit ?"
        Confirm-Abort $resp
        if ($resp.ToUpper() -eq 'K') { Set-Decision $item.Index 'keep' }
        else { Set-Decision $item.Index 'remove' }
    }
    Write-Host ''
}

function Review-ComparableGroup {
    param(
        [string]$Title,
        [object]$Group,
        [string]$DefaultFirst,
        [string]$DefaultRest
    )
    $userItems = @($Group.UserItems | Sort-Object Index)
    $pending = @($userItems | Where-Object { Test-Undecided $_.Index })
    if ($pending.Count -eq 0) { return }

    Write-Host "`n$Title" -ForegroundColor Yellow
    Write-ComparableEntries -Items (@($Group.MachineItems) + $userItems) -Indent '  '

    for ($i = 0; $i -lt $pending.Count; $i++) {
        $item = $pending[$i]
        $default = if ($i -eq 0) { $DefaultFirst } else { $DefaultRest }
        $defaultHint = if ($default -eq 'K') { 'Keep default' } else { 'Remove default' }
        $resp = Read-Host "  $($item.Path)  [K]eep / [R]emove / [Q]uit ? ($defaultHint)"
        Confirm-Abort $resp
        if ([string]::IsNullOrWhiteSpace($resp)) { $resp = $default }
        if ($resp.ToUpper() -eq 'K') { Set-Decision $item.Index 'keep' }
        else { Set-Decision $item.Index 'remove' }
    }
}

if ($duplicateGroups.Count -gt 0) {
    Write-Host '--- DUPLICATES (compare copies, keep the one you want) ---' -ForegroundColor Yellow
    foreach ($dup in $duplicateGroups) {
        Review-ComparableGroup -Title "Same directory ($($dup.UserItems.Count) User copies): $($dup.Label)" -Group $dup -DefaultFirst 'K' -DefaultRest 'R'
    }
    Write-Host ''
}

if ($redundantWithMachine.Count -gt 0) {
    Write-Host '--- ALREADY ON MACHINE PATH (User copy is usually redundant) ---' -ForegroundColor Yellow
    foreach ($dup in $redundantWithMachine) {
        Review-ComparableGroup -Title "Also on Machine PATH: $($dup.Label)" -Group $dup -DefaultFirst 'R' -DefaultRest 'R'
    }
    Write-Host ''
}

foreach ($tech in $techMap.Keys) {
    $items = @($techMap[$tech] | Sort-Object Index)
    if ($items.Count -le 1) { continue }
    $pending = @($items | Where-Object { Test-Undecided $_.Index })
    if ($pending.Count -eq 0) { continue }

    Write-Host "--- $tech ($($items.Count) entries) ---" -ForegroundColor Magenta
    Write-ComparableEntries -Items $items -Indent '  '

    $groupResp = Read-Host '  [S]kip this group / [I]ndividual review / [Q]uit ?'
    Confirm-Abort $groupResp
    if ($groupResp.ToUpper() -eq 'S') {
        foreach ($item in $pending) { Set-Decision $item.Index 'keep' }
        Write-Host ''
        continue
    }

    foreach ($item in $pending) {
        $resp = Read-Host "  $($item.Path)  [K]eep / [R]emove / [Q]uit ?"
        Confirm-Abort $resp
        if ($resp.ToUpper() -eq 'K') { Set-Decision $item.Index 'keep' }
        else { Set-Decision $item.Index 'remove' }
    }
    Write-Host ''
}

# === APPLY ===
$removeCount = @($decided.GetEnumerator() | Where-Object { $_.Value -eq 'remove' }).Count
$finalEntries = [System.Collections.Generic.List[string]]::new()
$seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($item in $userResults) {
    if ($decided[$item.Index] -eq 'remove') { continue }
    if ($seen.Add($item.Normalized)) {
        [void]$finalEntries.Add($item.Path)
    }
}
$newPath = $finalEntries -join ';'

Write-Host ''
Write-Host '========================================' -ForegroundColor Cyan
Write-Host '              SUMMARY                   ' -ForegroundColor Cyan
Write-Host '========================================' -ForegroundColor Cyan
Write-Host "Original User entries: $($userResults.Count)" -ForegroundColor White
Write-Host "Removing: $removeCount" -ForegroundColor Red
Write-Host "Keeping:  $($finalEntries.Count)" -ForegroundColor Green
Write-Host ''

Write-Host 'Preview of new User PATH:' -ForegroundColor Gray
$finalEntries | ForEach-Object { Write-Host "  $_" -ForegroundColor Gray }

if ($finalEntries.Count -eq 0) {
    Write-Host ''
    Write-Host 'Refusing to apply an empty User PATH.' -ForegroundColor Red
    exit 1
}

Write-Host ''
$confirm = Read-Host 'Apply this change to your USER PATH? [Y]es / [N]o'
if ($confirm.ToUpper() -ne 'Y') {
    Write-Host 'Cancelled. No changes made.' -ForegroundColor Yellow
    exit 0
}

$backupDir = Join-Path $env:TEMP 'winos-path-debloat'
[void][System.IO.Directory]::CreateDirectory($backupDir)
$backupPath = Join-Path $backupDir ("user-path-{0:yyyyMMdd-HHmmss}.txt" -f (Get-Date))
[System.Environment]::GetEnvironmentVariable('PATH', 'User') | Set-Content -LiteralPath $backupPath -Encoding utf8

[System.Environment]::SetEnvironmentVariable('PATH', $newPath, 'User')
Write-Host "Done. User PATH saved. Backup: $backupPath" -ForegroundColor Green
Write-Host 'Restart your terminal to see the effect.' -ForegroundColor Green
Write-Host "Run: Measure-Command { pwsh -NoProfile -Command 'exit' } | Select-Object TotalMilliseconds" -ForegroundColor Cyan
