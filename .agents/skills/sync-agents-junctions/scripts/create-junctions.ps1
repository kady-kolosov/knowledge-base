#requires -Version 5.1

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:AgentsMdHash = $null

function Write-Problem {
    param([string]$Message)
    [Console]::Error.WriteLine("[ERROR] $Message")
}

function Show-Usage {
    Write-Output @'
Usage: create-junctions.ps1 [-Verify | -Help]

Synchronize Claude, Gemini, and GigaCode links on Windows.
The repository root is derived from this script's location, not from the cwd.

Modes:
  (default)  Apply missing changes and verify the result.
  -Verify    Check without writing; exit 0 only if synchronized.
  -Help      Show this help.

Exit codes:
  0  synchronization succeeded or verification passed
  1  verification found pending changes
  2  conflict found; the initial preflight made no changes
  3  invalid invocation, unsupported OS/filesystem, or execution error
'@
}

function Test-IgnoredName {
    param([string]$Name)

    if ($Name -like '._*') {
        return $true
    }

    return @(
        '.DS_Store',
        '.directory',
        'Thumbs.db',
        'ehthumbs.db',
        'desktop.ini'
    ) -contains $Name
}

function Get-LinkTypeValue {
    param([System.IO.FileSystemInfo]$Item)

    $property = $Item.PSObject.Properties['LinkType']
    if ($null -eq $property -or $null -eq $property.Value) {
        return ''
    }

    return [string]$property.Value
}

function Normalize-FullPath {
    param([string]$Path)

    $full = [System.IO.Path]::GetFullPath($Path)
    if ($full.Length -gt 3) {
        $full = $full.TrimEnd('\')
    }
    return $full
}

function Initialize-NativePath {
    if ($null -ne ('CreateJunctions.NativePath' -as [type])) {
        return
    }

    $null = Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

namespace CreateJunctions {
    public static class NativePath {
        private const uint FileShareAll = 7;
        private const uint OpenExisting = 3;
        private const uint BackupSemantics = 0x02000000;
        private const uint OpenReparsePoint = 0x00200000;
        private const uint DriveRemote = 4;

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern IntPtr CreateFileW(
            string fileName,
            uint desiredAccess,
            uint shareMode,
            IntPtr securityAttributes,
            uint creationDisposition,
            uint flagsAndAttributes,
            IntPtr templateFile);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern uint GetFinalPathNameByHandleW(
            IntPtr fileHandle,
            StringBuilder path,
            uint pathLength,
            uint flags);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool CloseHandle(IntPtr handle);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool GetVolumePathNameW(
            string fileName,
            StringBuilder volumePathName,
            uint bufferLength);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
        private static extern uint GetDriveTypeW(string rootPathName);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        private static extern bool GetVolumeInformationW(
            string rootPathName,
            StringBuilder volumeNameBuffer,
            uint volumeNameSize,
            out uint volumeSerialNumber,
            out uint maximumComponentLength,
            out uint fileSystemFlags,
            StringBuilder fileSystemNameBuffer,
            uint fileSystemNameSize);

        public static string GetVolumePath(string path) {
            StringBuilder buffer = new StringBuilder(32768);
            if (!GetVolumePathNameW(path, buffer, (uint)buffer.Capacity)) {
                return null;
            }
            return buffer.ToString();
        }

        public static bool IsRemoteVolume(string volumePath) {
            return GetDriveTypeW(volumePath) == DriveRemote;
        }

        public static string GetFileSystemName(string volumePath) {
            StringBuilder volumeName = new StringBuilder(261);
            StringBuilder fileSystemName = new StringBuilder(261);
            uint serialNumber;
            uint maximumComponentLength;
            uint fileSystemFlags;
            if (!GetVolumeInformationW(
                volumePath,
                volumeName,
                (uint)volumeName.Capacity,
                out serialNumber,
                out maximumComponentLength,
                out fileSystemFlags,
                fileSystemName,
                (uint)fileSystemName.Capacity)) {
                return null;
            }
            return fileSystemName.ToString();
        }

        public static string GetFinalPath(string path, bool followFinalLink) {
            uint flags = BackupSemantics;
            if (!followFinalLink) {
                flags |= OpenReparsePoint;
            }

            IntPtr handle = CreateFileW(
                path,
                0,
                FileShareAll,
                IntPtr.Zero,
                OpenExisting,
                flags,
                IntPtr.Zero);
            if (handle == new IntPtr(-1) || handle == IntPtr.Zero) {
                return null;
            }

            try {
                uint capacity = 512;
                while (true) {
                    StringBuilder buffer = new StringBuilder((int)capacity);
                    uint required = GetFinalPathNameByHandleW(handle, buffer, capacity, 0);
                    if (required == 0) {
                        return null;
                    }
                    if (required < capacity) {
                        return buffer.ToString();
                    }
                    capacity = required + 1;
                }
            }
            finally {
                CloseHandle(handle);
            }
        }
    }
}
'@
}

function Get-ComparablePath {
    param(
        [string]$Path,
        [switch]$FollowFinalLink
    )

    if ([string]::IsNullOrEmpty($Path)) {
        return $null
    }

    Initialize-NativePath
    $final = [CreateJunctions.NativePath]::GetFinalPath($Path, [bool]$FollowFinalLink)
    if ($null -ne $final) {
        return $final
    }

    $full = $Path
    if (-not $full.StartsWith('\\?\')) {
        $full = Normalize-FullPath $full
    }

    $final = [CreateJunctions.NativePath]::GetFinalPath($full, [bool]$FollowFinalLink)
    if ($null -ne $final) {
        return $final
    }

    $missing = @()
    $current = $full
    while ($true) {
        $final = [CreateJunctions.NativePath]::GetFinalPath($current, $true)
        if ($null -ne $final) {
            foreach ($part in $missing) {
                if ($final.EndsWith('\')) {
                    $final += $part
                }
                else {
                    $final += '\' + $part
                }
            }
            return $final
        }

        $parent = [System.IO.Path]::GetDirectoryName($current)
        if ([string]::IsNullOrEmpty($parent) -or $parent -eq $current) {
            return $full
        }

        $leaf = [System.IO.Path]::GetFileName($current)
        if ([string]::IsNullOrEmpty($leaf)) {
            return $full
        }

        $missing = @($leaf) + $missing
        $current = $parent
    }
}

function Test-SamePath {
    param(
        [string]$Left,
        [string]$Right
    )

    $leftPath = Get-ComparablePath $Left
    $rightPath = Get-ComparablePath $Right
    if ($null -eq $leftPath -or $null -eq $rightPath) {
        return $false
    }

    return $leftPath.Equals($rightPath, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-LinkTargetPath {
    param([System.IO.FileSystemInfo]$Item)

    $value = $null
    foreach ($propertyName in @('Target', 'LinkTarget')) {
        $property = $Item.PSObject.Properties[$propertyName]
        if ($null -eq $property -or $null -eq $property.Value) {
            continue
        }

        $candidates = @($property.Value)
        if ($candidates.Count -eq 0) {
            continue
        }

        $candidate = [string]$candidates[0]
        if ($candidate -ne '') {
            $value = $candidate
            break
        }
    }

    if ($null -eq $value) {
        return $null
    }

    if ($value.StartsWith('\??\UNC\') -or $value.StartsWith('\\?\UNC\')) {
        $value = '\\' + $value.Substring(8)
    }
    elseif ($value.StartsWith('\??\Volume{')) {
        $value = '\\?\' + $value.Substring(4)
    }
    elseif ($value.StartsWith('\\?\Volume{')) {
    }
    elseif ($value.StartsWith('\??\')) {
        $value = $value.Substring(4)
    }
    elseif ($value.StartsWith('\\?\')) {
        $value = $value.Substring(4)
    }

    if ($value.StartsWith('\\?\Volume{')) {
        if ($value.Length -gt 3) {
            $value = $value.TrimEnd('\')
        }
        return $value
    }

    if (-not [System.IO.Path]::IsPathRooted($value)) {
        $parent = [System.IO.Path]::GetDirectoryName($Item.FullName)
        $value = [System.IO.Path]::Combine($parent, $value)
    }

    return Normalize-FullPath $value
}

function Test-IsInsideAgents {
    param(
        [string]$Path,
        [string]$AgentsRoot
    )

    if ([string]::IsNullOrEmpty($Path) -or [string]::IsNullOrEmpty($AgentsRoot)) {
        return $false
    }

    $targetPath = Get-ComparablePath $Path
    $rootPath = Get-ComparablePath $AgentsRoot -FollowFinalLink
    if ($null -eq $targetPath -or $null -eq $rootPath) {
        return $false
    }

    return $targetPath.StartsWith(
        $rootPath.TrimEnd('\') + '\',
        [System.StringComparison]::OrdinalIgnoreCase
    )
}

function Test-IsManagedAgentsTarget {
    param(
        [string]$Path,
        [string]$AgentsRoot,
        [string]$Name
    )

    if ([string]::IsNullOrEmpty($Path)) {
        return $false
    }

    if (Test-IsInsideAgents $Path $AgentsRoot) {
        return $true
    }

    $comparable = Get-ComparablePath $Path
    if ($null -eq $comparable) {
        return $false
    }

    return $comparable.EndsWith(
        '\.agents\' + $Name,
        [System.StringComparison]::OrdinalIgnoreCase
    )
}

function Get-PlainTextIfSmall {
    param(
        [System.IO.FileInfo]$Item,
        [int]$Limit = 4096
    )

    if ($Item.Length -gt $Limit) {
        return $null
    }

    return [System.IO.File]::ReadAllText($Item.FullName)
}

function Test-GitToolStub {
    param(
        [System.IO.FileSystemInfo]$Item,
        [string]$Name
    )

    if ($Item.PSIsContainer -or (Get-LinkTypeValue $Item) -ne '') {
        return $false
    }

    $text = Get-PlainTextIfSmall $Item
    if ($null -eq $text) {
        return $false
    }

    $normalized = $text.Replace('/', '\')
    $expected = '..\.agents\' + $Name
    return $normalized.Equals(
        $expected,
        [System.StringComparison]::OrdinalIgnoreCase
    ) -or $normalized.Equals(
        $expected + "`n",
        [System.StringComparison]::OrdinalIgnoreCase
    ) -or $normalized.Equals(
        $expected + "`r`n",
        [System.StringComparison]::OrdinalIgnoreCase
    )
}

function Test-GitInstructionStub {
    param([System.IO.FileSystemInfo]$Item)

    if ($Item.PSIsContainer -or (Get-LinkTypeValue $Item) -ne '') {
        return $false
    }

    if ($Item.Length -gt 11) {
        return $false
    }

    $text = [System.Text.Encoding]::ASCII.GetString(
        [System.IO.File]::ReadAllBytes($Item.FullName)
    )
    return $text -ceq 'AGENTS.md' -or
        $text -ceq "AGENTS.md`n" -or
        $text -ceq "AGENTS.md`r`n"
}

function Test-Wrapper {
    param([System.IO.FileSystemInfo]$Item)

    if ($Item.PSIsContainer -or (Get-LinkTypeValue $Item) -ne '') {
        return $false
    }

    if ($Item.Length -gt 12) {
        return $false
    }

    $text = [System.Text.Encoding]::ASCII.GetString(
        [System.IO.File]::ReadAllBytes($Item.FullName)
    )
    return $text -ceq '@AGENTS.md' -or
        $text -ceq "@AGENTS.md`n" -or
        $text -ceq "@AGENTS.md`r`n"
}

function Test-HardLinkToAgents {
    param([System.IO.FileSystemInfo]$Item)

    if ((Get-LinkTypeValue $Item) -ne 'HardLink') {
        return $false
    }

    try {
        $hash = (Get-FileHash -LiteralPath $Item.FullName -Algorithm SHA256).Hash
        return $hash -eq $script:AgentsMdHash
    }
    catch {
        return $false
    }
}

function Get-SyncPlan {
    param(
        [string]$Root,
        [string]$AgentsRoot,
        [object[]]$Sources,
        [string[]]$Tools,
        [string[]]$Instructions
    )

    $plan = @{
        Conflicts         = @()
        MissingContainers = @()
        Removals          = @()
        Creates           = @()
        Wrappers          = @()
        KeptLinks         = @()
        KeptWrappers      = @()
    }

    $expectedKeys = @{}
    foreach ($source in $Sources) {
        $key = $source.Name.ToLowerInvariant()
        if ($expectedKeys.ContainsKey($key)) {
            $plan.Conflicts += "duplicate case-insensitive name in .agents: $($source.FullName)"
            continue
        }
        $expectedKeys[$key] = $true
    }

    $toolStates = @()
    foreach ($tool in $Tools) {
        $containerPath = Join-Path $Root $tool
        $container = Get-Item -LiteralPath $containerPath -Force -ErrorAction SilentlyContinue

        if ($null -eq $container) {
            $plan.MissingContainers += $containerPath
            $toolStates += [pscustomobject]@{
                Tool    = $tool
                Path    = $containerPath
                Exists  = $false
                Items   = @{}
            }
            continue
        }

        if (-not $container.PSIsContainer) {
            $plan.Conflicts += "$containerPath exists and is not a directory"
            continue
        }

        if ((Get-LinkTypeValue $container) -ne '') {
            $plan.Conflicts += "$containerPath is a link; expected a plain directory"
            continue
        }

        $items = @{}
        foreach ($child in @(Get-ChildItem -LiteralPath $containerPath -Force)) {
            if (Test-IgnoredName $child.Name) {
                continue
            }

            $key = $child.Name.ToLowerInvariant()
            if ($items.ContainsKey($key)) {
                $plan.Conflicts += "duplicate path in ${containerPath}: $($child.Name)"
                continue
            }
            $items[$key] = $child
        }

        $toolStates += [pscustomobject]@{
            Tool   = $tool
            Path   = $containerPath
            Exists = $true
            Items  = $items
        }
    }

    foreach ($state in $toolStates) {
        foreach ($source in $Sources) {
            $key = $source.Name.ToLowerInvariant()
            $linkPath = Join-Path $state.Path $source.Name
            $desired = [pscustomobject]@{
                Path   = $linkPath
                Target = $source.FullName
            }

            if (-not $state.Exists -or -not $state.Items.ContainsKey($key)) {
                $plan.Creates += $desired
                continue
            }

            $item = $state.Items[$key]
            $linkType = Get-LinkTypeValue $item
            $target = $null
            if ($linkType -eq 'Junction' -or $linkType -eq 'SymbolicLink') {
                $target = Get-LinkTargetPath $item
            }

            if ($linkType -eq 'Junction' -and $item.PSIsContainer) {
                if ($null -ne $target -and
                    (Test-SamePath $target $source.FullName) -and
                    (Test-Path -LiteralPath $target -PathType Container)) {
                    $plan.KeptLinks += $desired
                    continue
                }
            }

            if ($linkType -eq 'Junction' -or $linkType -eq 'SymbolicLink') {
                if (-not (Test-IsManagedAgentsTarget $target $AgentsRoot $source.Name)) {
                    $plan.Conflicts += (
                        "$linkPath is a link to a non-repository target: $target"
                    )
                    continue
                }

                $plan.Removals += [pscustomobject]@{
                    Path        = $item.FullName
                    IsDirectory = [bool]$item.PSIsContainer
                    Kind        = 'link'
                    Target      = $target
                }
                $plan.Creates += $desired
                continue
            }

            if (Test-GitToolStub $item $source.Name) {
                $plan.Removals += [pscustomobject]@{
                    Path        = $item.FullName
                    IsDirectory = $false
                    Kind        = 'git-stub'
                }
                $plan.Creates += $desired
                continue
            }

            $plan.Conflicts += "$linkPath is occupied; expected a junction to $($source.FullName)"
        }

        if ($state.Exists) {
            foreach ($key in $state.Items.Keys) {
                if ($expectedKeys.ContainsKey($key)) {
                    continue
                }

                $item = $state.Items[$key]
                $linkType = Get-LinkTypeValue $item

                if ($linkType -eq 'Junction' -or $linkType -eq 'SymbolicLink') {
                    $target = Get-LinkTargetPath $item
                    if (Test-IsInsideAgents $target $AgentsRoot) {
                        $plan.Removals += [pscustomobject]@{
                            Path        = $item.FullName
                            IsDirectory = [bool]$item.PSIsContainer
                            Kind        = 'stale-link'
                            Target      = $target
                        }
                    }
                    continue
                }

                if (Test-GitToolStub $item $item.Name) {
                    $plan.Removals += [pscustomobject]@{
                        Path        = $item.FullName
                        IsDirectory = $false
                        Kind        = 'stale-git-stub'
                    }
                }
            }
        }
    }

    foreach ($name in $Instructions) {
        $path = Join-Path $Root $name
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue

        if ($null -eq $item) {
            $plan.Wrappers += $path
            continue
        }

        $linkType = Get-LinkTypeValue $item

        if ($linkType -eq 'SymbolicLink' -or $linkType -eq 'Junction') {
            $plan.Removals += [pscustomobject]@{
                Path        = $item.FullName
                IsDirectory = [bool]$item.PSIsContainer
                Kind        = 'old-symlink'
            }
            $plan.Wrappers += $path
            continue
        }

        if ($item.PSIsContainer) {
            $plan.Conflicts += "$path exists and is a directory"
            continue
        }

        if ($linkType -eq 'HardLink') {
            if (Test-HardLinkToAgents $item) {
                $plan.Removals += [pscustomobject]@{
                    Path        = $item.FullName
                    IsDirectory = $false
                    Kind        = 'old-hardlink'
                }
                $plan.Wrappers += $path
            }
            else {
                $plan.Conflicts += "$path is a hard link whose content differs from AGENTS.md"
            }
            continue
        }

        if ($linkType -ne '') {
            $plan.Conflicts += "$path is an unsupported link type: $linkType"
            continue
        }

        if (Test-Wrapper $item) {
            $plan.KeptWrappers += $path
            continue
        }

        if (Test-GitInstructionStub $item) {
            $plan.Removals += [pscustomobject]@{
                Path        = $item.FullName
                IsDirectory = $false
                Kind        = 'git-stub'
            }
            $plan.Wrappers += $path
            continue
        }

        $plan.Conflicts += "$path exists and is not an @AGENTS.md wrapper"
    }

    foreach ($removal in $plan.Removals) {
        $item = Get-Item -LiteralPath $removal.Path -Force -ErrorAction SilentlyContinue
        if ($null -ne $item -and
            (($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0)) {
            $plan.Conflicts += "$($removal.Path) is read-only; clear ReadOnly before syncing"
        }
    }

    return $plan
}

function Invoke-Removal {
    param([object]$Removal)

    if ($Removal.IsDirectory) {
        [System.IO.Directory]::Delete($Removal.Path, $false)
    }
    else {
        [System.IO.File]::Delete($Removal.Path)
    }
}

function New-Junction {
    param(
        [string]$Path,
        [string]$Target
    )

    # New-Item expands wildcard characters in -Target (PowerShell issue #6232),
    # so paths containing brackets need the native mklink /J command instead.
    # Paths travel through child-only environment variables; the command
    # line itself is fixed and contains only quoted variable references.
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.Arguments = '/d /s /v:off /c "mklink /J "%CREATE_JUNCTIONS_LINK%" "%CREATE_JUNCTIONS_TARGET%""'
    $startInfo.EnvironmentVariables['CREATE_JUNCTIONS_LINK'] = $Path
    $startInfo.EnvironmentVariables['CREATE_JUNCTIONS_TARGET'] = $Target

    $process = [System.Diagnostics.Process]::Start($startInfo)
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    $process.Dispose()

    if ($exitCode -ne 0) {
        throw "mklink /J failed for ${Path} (exit code $exitCode): $($stderr.Trim()) $($stdout.Trim())"
    }

    $created = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    $actualTarget = $null
    if ($null -ne $created -and $created.PSIsContainer -and
        (Get-LinkTypeValue $created) -eq 'Junction') {
        $actualTarget = Get-LinkTargetPath $created
    }

    if ($null -eq $actualTarget -or -not $actualTarget.Equals(
        $Target,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        $cleanupError = $null
        if ($null -ne $created -and
            (Get-LinkTypeValue $created) -in @('Junction', 'SymbolicLink')) {
            try {
                Invoke-Removal ([pscustomobject]@{
                    Path        = $Path
                    IsDirectory = [bool]$created.PSIsContainer
                })
            }
            catch {
                $cleanupError = $_.Exception.Message
            }
        }

        $message = "mklink /J did not create the expected junction at $Path"
        if ($null -ne $cleanupError) {
            $message += "; cleanup failed: $cleanupError"
        }
        throw $message
    }
}

function Show-Pending {
    param([object]$Plan)

    foreach ($path in $Plan.MissingContainers) {
        Write-Output "[PENDING] create directory: $path"
    }
    foreach ($removal in $Plan.Removals) {
        $targetProperty = $removal.PSObject.Properties['Target']
        if ($null -ne $targetProperty -and $null -ne $targetProperty.Value) {
            Write-Output "[PENDING] remove $($removal.Kind): $($removal.Path) -> $($targetProperty.Value)"
        }
        else {
            Write-Output "[PENDING] remove $($removal.Kind): $($removal.Path)"
        }
    }
    foreach ($create in $Plan.Creates) {
        Write-Output "[PENDING] create junction: $($create.Path) -> $($create.Target)"
    }
    foreach ($path in $Plan.Wrappers) {
        Write-Output "[PENDING] write wrapper: $path -> @AGENTS.md"
    }
}

function Get-PendingCount {
    param([object]$Plan)

    return [int](
        $Plan.MissingContainers.Count +
        $Plan.Removals.Count +
        $Plan.Creates.Count +
        $Plan.Wrappers.Count
    )
}

function Assert-LocalCheckoutRoot {
    param([string]$Root)

    Initialize-NativePath
    $volumeRoot = [CreateJunctions.NativePath]::GetVolumePath($Root)
    if ([string]::IsNullOrEmpty($volumeRoot)) {
        throw "Cannot determine the volume for repository root: $Root"
    }

    if ([CreateJunctions.NativePath]::IsRemoteVolume($volumeRoot)) {
        throw "Junctions require a local NTFS checkout; network path is not supported: $Root"
    }
    $fileSystem = [CreateJunctions.NativePath]::GetFileSystemName($volumeRoot)
    if ([string]::IsNullOrEmpty($fileSystem)) {
        throw "Cannot inspect the filesystem for repository root: $Root"
    }
    if (-not $fileSystem.Equals(
        'NTFS',
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
        throw "Junctions require NTFS; $volumeRoot is formatted as $fileSystem"
    }
}

function Invoke-Sync {
    try {
        if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
            Write-Problem 'Windows is required. On macOS or Linux use the create-symlink skill.'
            exit 3
        }

        $root = Normalize-FullPath (Join-Path $PSScriptRoot '..\..\..\..')
        Initialize-NativePath
        Assert-LocalCheckoutRoot $root
        $agentsRoot = Normalize-FullPath (Join-Path $root '.agents')
        $agentsPath = Join-Path $root 'AGENTS.md'

        $agentsItem = Get-Item -LiteralPath $agentsRoot -Force -ErrorAction SilentlyContinue
        if ($null -eq $agentsItem -or -not $agentsItem.PSIsContainer) {
            throw "Run the script from the repository checkout: $agentsRoot was not found"
        }

        $agentsMdItem = Get-Item -LiteralPath $agentsPath -Force -ErrorAction SilentlyContinue
        if ($null -eq $agentsMdItem -or $agentsMdItem.PSIsContainer) {
            throw "AGENTS.md was not found at $agentsPath"
        }

        $sources = @()
        foreach ($source in @(Get-ChildItem -LiteralPath $agentsRoot -Force)) {
            if (Test-IgnoredName $source.Name) {
                continue
            }

            if (-not $source.PSIsContainer) {
                throw "Unsupported top-level entry in .agents (only directories are mirrored): $($source.FullName)"
            }

            $sources += $source
        }
        $sources = @($sources | Sort-Object -Property Name)

        $script:AgentsMdHash = (Get-FileHash -LiteralPath $agentsPath -Algorithm SHA256).Hash

        $planParameters = @{
            Root         = $root
            AgentsRoot   = $agentsRoot
            Sources      = $sources
            Tools        = @('.claude', '.gemini', '.gigacode')
            Instructions = @('CLAUDE.md', 'GEMINI.md', 'GIGACODE.md')
        }
        $plan = Get-SyncPlan @planParameters

        if ($plan.Conflicts.Count -gt 0) {
            foreach ($conflict in $plan.Conflicts) {
                [Console]::Error.WriteLine("[CONFLICT] $conflict")
            }
            [Console]::Error.WriteLine('[ERROR] no files were changed')
            exit 2
        }

        if ($verifyMode) {
            $pending = Get-PendingCount $plan

            if ($pending -gt 0) {
                Show-Pending $plan
                [Console]::Error.WriteLine("[ERROR] synchronization is required; no files were changed")
                exit 1
            }

            foreach ($link in $plan.KeptLinks) {
                Write-Output "[OK] $($link.Path) -> $($link.Target) [junction]"
            }
            foreach ($path in $plan.KeptWrappers) {
                Write-Output "[OK] $path -> @AGENTS.md [wrapper]"
            }
            Write-Output "[OK] verified $($plan.KeptLinks.Count) junctions and $($plan.KeptWrappers.Count) wrappers"
            exit 0
        }

        $createdContainers = 0
        foreach ($path in $plan.MissingContainers) {
            [void][System.IO.Directory]::CreateDirectory($path)
            $createdContainers += 1
        }

        foreach ($removal in $plan.Removals) {
            Invoke-Removal $removal
        }

        $createdLinks = 0
        foreach ($create in $plan.Creates) {
            New-Junction -Path $create.Path -Target $create.Target
            $createdLinks += 1
        }

        $writtenWrappers = 0
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $wrapperText = '@AGENTS.md' + [System.Environment]::NewLine
        foreach ($path in $plan.Wrappers) {
            [System.IO.File]::WriteAllText($path, $wrapperText, $utf8NoBom)
            $writtenWrappers += 1
        }

        $after = Get-SyncPlan @planParameters
        if ($after.Conflicts.Count -gt 0) {
            foreach ($conflict in $after.Conflicts) {
                [Console]::Error.WriteLine("[CONFLICT] $conflict")
            }
            throw 'post-apply verification found conflicts'
        }

        $remaining = Get-PendingCount $after
        if ($remaining -gt 0) {
            Show-Pending $after
            throw "post-apply verification found $remaining pending operation(s)"
        }

        $summary = (
            '[OK] containers created: {0}; junctions created: {1}; kept: {2}; ' +
            'removed entries: {3}; wrappers written: {4}; wrappers kept: {5}'
        )
        Write-Output (
            $summary -f
            $createdContainers,
            $createdLinks,
            $plan.KeptLinks.Count,
            $plan.Removals.Count,
            $writtenWrappers,
            $plan.KeptWrappers.Count
        )
        Write-Output '[OK] run with -Verify to check the result'
        exit 0
    }
    catch {
        Write-Problem $_.Exception.Message
        exit 3
    }
}

$verifyMode = $false
$helpMode = $false
if ($null -ne $args -and $args.Count -gt 0) {
    if ($args.Count -ne 1) {
        [Console]::Error.WriteLine(
            "[ERROR] unexpected argument(s): $($args -join ' ')"
        )
        Show-Usage
        exit 3
    }

    $argument = [string]$args[0]
    if ($argument -ieq '-Verify') {
        $verifyMode = $true
    }
    elseif ($argument -ieq '-Help') {
        $helpMode = $true
    }
    else {
        [Console]::Error.WriteLine("[ERROR] unknown argument: $argument")
        Show-Usage
        exit 3
    }
}

if ($helpMode) {
    Show-Usage
    exit 0
}

Invoke-Sync
