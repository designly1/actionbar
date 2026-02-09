# ActionBar Addon Auto-Update Script
# Downloads and updates files based on manifest.json

param(
    [switch]$Force,
    [switch]$Verbose
)

$ErrorActionPreference = "Stop"

# Global error handler
trap {
    Write-Error "Unexpected error: $_"
    Exit-WithPause 1
}

# Get script directory
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$AddonDir = $ScriptDir
$ManifestPath = Join-Path $AddonDir "manifest.json"

# Colors for output
function Write-ColorOutput($ForegroundColor) {
    $fc = $host.UI.RawUI.ForegroundColor
    $host.UI.RawUI.ForegroundColor = $ForegroundColor
    if ($args) {
        Write-Output $args
    }
    $host.UI.RawUI.ForegroundColor = $fc
}

function Write-Info($message) {
    Write-ColorOutput Cyan "[INFO] $message"
}

function Write-Success($message) {
    Write-ColorOutput Green "[SUCCESS] $message"
}

function Write-Warning($message) {
    Write-ColorOutput Yellow "[WARNING] $message"
}

function Write-Error($message) {
    Write-ColorOutput Red "[ERROR] $message"
}

function Exit-WithPause($exitCode = 0) {
    Write-Host ""
    Read-Host "Press Enter to exit"
    exit $exitCode
}

# Check if manifest.json exists
if (-not (Test-Path $ManifestPath)) {
    Write-Error "manifest.json not found at: $ManifestPath"
    Exit-WithPause 1
}

# Read local manifest
try {
    $LocalManifest = Get-Content $ManifestPath -Raw | ConvertFrom-Json
    Write-Info "Local version: $($LocalManifest.version)"
} catch {
    Write-Error "Failed to parse manifest.json: $_"
    Exit-WithPause 1
}

# Download remote manifest
$RemoteManifestUrl = "$($LocalManifest.endpoint)manifest.json"
Write-Info "Checking for updates from: $RemoteManifestUrl"

try {
    $RemoteManifest = Invoke-RestMethod -Uri $RemoteManifestUrl -Method Get -ErrorAction Stop
    Write-Info "Remote version: $($RemoteManifest.version)"
} catch {
    Write-Error "Failed to download remote manifest: $_"
    Exit-WithPause 1
}

# Compare versions
function Compare-Version($local, $remote) {
    $localParts = $local -split '\.'
    $remoteParts = $remote -split '\.'
    
    $maxLength = [Math]::Max($localParts.Length, $remoteParts.Length)
    
    for ($i = 0; $i -lt $maxLength; $i++) {
        $localPart = if ($i -lt $localParts.Length) { [int]$localParts[$i] } else { 0 }
        $remotePart = if ($i -lt $remoteParts.Length) { [int]$remoteParts[$i] } else { 0 }
        
        if ($remotePart -gt $localPart) {
            return $true  # Update available
        }
        if ($remotePart -lt $localPart) {
            return $false  # Local is newer
        }
    }
    
    return $false  # Versions are equal
}

$UpdateAvailable = $Force -or (Compare-Version $LocalManifest.version $RemoteManifest.version)

if (-not $UpdateAvailable) {
    Write-Success "Addon is up to date!"
    Exit-WithPause 0
}

Write-Info "Update available: $($LocalManifest.version) -> $($RemoteManifest.version)"

# Confirm update
if (-not $Force) {
    $response = Read-Host "Do you want to update? (Y/N)"
    if ($response -ne "Y" -and $response -ne "y") {
        Write-Info "Update cancelled."
        Exit-WithPause 0
    }
}

# Files to preserve (user settings and custom macros)
# Note: We preserve data/settings.xml and any custom macro files (not macros.example.txt)

# Download and update files
$UpdatedFiles = 0
$SkippedFiles = 0

foreach ($file in $RemoteManifest.files) {
    $LocalPath = Join-Path $AddonDir $file
    $RemoteUrl = "$($RemoteManifest.endpoint)$file"
    
    # Check if file should be preserved
    $ShouldPreserve = $false
    
    # Preserve user settings.xml
    if ($file -eq "data/settings.xml" -or $file -replace '/', '\' -eq "data\settings.xml") {
        $ShouldPreserve = $true
    }
    
    # Preserve custom macro files (but not macros.example.txt)
    if ($file -like "data/macros*.txt" -and $file -notlike "data/macros.example.txt") {
        $ShouldPreserve = $true
    }
    
    if ($ShouldPreserve -and (Test-Path $LocalPath)) {
        Write-Warning "Skipping $file (user file preserved)"
        $SkippedFiles++
        continue
    }
    
    # Create directory if needed
    $FileDir = Split-Path -Parent $LocalPath
    if ($FileDir -and -not (Test-Path $FileDir)) {
        New-Item -ItemType Directory -Path $FileDir -Force | Out-Null
    }
    
    try {
        Write-Info "Downloading: $file"
        Invoke-WebRequest -Uri $RemoteUrl -OutFile $LocalPath -ErrorAction Stop
        Write-Success "Updated: $file"
        $UpdatedFiles++
    } catch {
        Write-Error "Failed to download $file : $_"
        # Continue with other files
    }
}

# Summary
Write-Info "Update complete!"
Write-Info "Files updated: $UpdatedFiles"
if ($SkippedFiles -gt 0) {
    Write-Info "Files skipped (preserved): $SkippedFiles"
}

# Update local manifest version
try {
    $LocalManifest.version = $RemoteManifest.version
    $LocalManifest | ConvertTo-Json -Depth 10 | Set-Content $ManifestPath
    Write-Success "Manifest updated to version $($RemoteManifest.version)"
} catch {
    Write-Warning "Failed to update local manifest version: $_"
}

Write-Success "All done!"
Exit-WithPause 0
