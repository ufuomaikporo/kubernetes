[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PostgresAdminUsername,
    [Parameter(Mandatory = $true)]
    [string]$PostgresAdminPassword,
    [Parameter(Mandatory = $true)]
    [string]$PostgresAdminDbName,
    [Parameter(Mandatory = $false)]
    [string]$MetastoreDbName = "spark_metastore",
    [Parameter(Mandatory = $false)]
    [string]$DistroName = "Ubuntu",
    [Parameter(Mandatory = $false)]
    [string]$BuildVersion = "1.0",
    [Parameter(Mandatory = $false)]
    [switch]$SkipInitialSetup = $false,
    [Parameter(Mandatory = $false)]
    [switch]$SkipImageRebuild = $false
)

$ErrorActionPreference = 'Stop'

# Setup logging
$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$startTime = Get-Date
$logFile = Join-Path -Path $PSScriptRoot -ChildPath "setup-$timestamp.log"

# Function to redact password from transcript
function Redact-TranscriptPassword {
    param([string]$LogPath, [string]$Password)
    
    if (Test-Path $LogPath) {
        $content = Get-Content -Path $LogPath -Raw
        $redacted = $content -replace [regex]::Escape("-PostgresAdminPassword $Password"), "-PostgresAdminPassword ***REDACTED***"
        Set-Content -Path $LogPath -Value $redacted -NoNewline
    }
}

Start-Transcript -Path $logFile -Append

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Kubernetes Data Platform Deployment" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Log file: $logFile" -ForegroundColor Gray
Write-Host "Start time: $($startTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Gray
Write-Host ""

# Check if specified distro is already installed
Write-Host 
Write-Host "Checking if $DistroName is installed..."
Write-Host 
# WSL list output uses UTF-16LE encoding with null characters between each character
$installedDistros = & wsl --list --quiet 2>&1 | Where-Object { $_ }
# Remove null characters and clean up the output
$trimmedDistros = @($installedDistros | ForEach-Object { 
    # Replace null characters and trim
    $cleaned = $_ -replace "`0", '' -replace '\x00', ''
    $cleaned.Trim()
} | Where-Object { 
    $_ -and 
    $_.Length -gt 0 -and 
    $_ -notmatch "NAME" -and
    -not [string]::IsNullOrWhiteSpace($_)
})
$distroList = $trimmedDistros -join ', '
Write-Host "Installed distributions: $distroList"
$distroInstalled = $trimmedDistros | Where-Object { $_ -eq $DistroName }

if ($distroInstalled) {
    Write-Host "[OK] $DistroName is already installed"
}
else {
    Write-Host ""
    Write-Host "============================================"
    Write-Host "$DistroName is not installed."
    Write-Host ""
    Write-Host "The installation will now launch Ubuntu setup."
    Write-Host "You will be prompted to create a Unix username and password."
    Write-Host ""
    Write-Host "***IMPORTANT***: After completing the Ubuntu install and creating your "
    Write-Host "default Unix user, enter the 'exit' command to return to the"
    Write-Host "PowerShell terminal and continue with the rest of the installation."
    Write-Host "============================================"
    Write-Host ""
    Write-Host "Press any key to continue..."
    Write-Host ""
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    
    & wsl --install $DistroName
    $exitCode = $LASTEXITCODE
    if ($exitCode -eq 0) {
        Write-Host "[OK] $DistroName installed successfully."
        
        # Set as default distro
        Write-Host "Setting $DistroName as default WSL distribution..."
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $DistroName set as default distribution." -ForegroundColor Green
        } else {
            Write-Host "WARNING: Failed to set $DistroName as default (exit code: $LASTEXITCODE)" -ForegroundColor Yellow
        }
    }
    elseif ($exitCode -eq -1 -or $LASTEXITCODE -match "ERROR_ALREADY_EXISTS") {
        Write-Host "[OK] $DistroName already exists (was already installed)."
        
        # Still set as default distro
        Write-Host "Setting $DistroName as default WSL distribution..."
        & wsl --set-default $DistroName
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] $DistroName set as default distribution." -ForegroundColor Green
        } else {
            Write-Host "WARNING: Failed to set $DistroName as default (exit code: $LASTEXITCODE)" -ForegroundColor Yellow
        }
    }
    else {
        Write-Host "ERROR: Failed to install $DistroName (exit code: $exitCode)"
        exit 1
    }
}

wsl --set-default $DistroName

Write-Host ""

# Install dos2unix in WSL distro
Write-Host "============================================" -ForegroundColor Cyan
Write-Host "Installing dos2unix and converting scripts..." -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

$scriptsDir = Join-Path -Path $PSScriptRoot -ChildPath 'scripts'
if (Test-Path $scriptsDir) {
    # Convert Windows path to WSL path for scripts directory
    $drive = $scriptsDir.Substring(0, 1).ToLower()
    $pathWithoutDrive = $scriptsDir.Substring(2)
    $wslScriptsPath = "/mnt/$drive" + $pathWithoutDrive.Replace('\', '/')
    
    Write-Host "Converting all files in: $scriptsDir" -ForegroundColor Gray
    Write-Host ""
    
    # Create a temp log file in WSL to capture command output
    $wslTempLog = "/tmp/dos2unix-install-$timestamp.log"
    
    # Run all commands in a single WSL session so sudo credentials persist
    # Use cmd /c to preserve TTY for password prompt, tee output to log file
    Write-Host "Installing dos2unix (sudo password required):" -ForegroundColor Yellow
    cmd /c "wsl -d $DistroName -- bash -c `"(sudo apt-get update && sudo apt-get install -y dos2unix && find '$wslScriptsPath' -type f -exec dos2unix {} \;) 2>&1 | tee '$wslTempLog'`""
    $exitCode = $LASTEXITCODE
    
    # Read back the log file and write via Write-Host for transcript capture
    Write-Host "--- dos2unix Installation Log ---"
    $logOutput = wsl -d $DistroName -- bash -c "cat '$wslTempLog' 2>/dev/null && rm -f '$wslTempLog'" 2>&1
    if ($logOutput) {
        $logOutput | ForEach-Object { Write-Host $_ }
    }
    
    if ($exitCode -eq 0) {
        Write-Host "[OK] dos2unix installed and script files converted" -ForegroundColor Green
    } else {
        Write-Host "WARNING: Failed to install dos2unix or convert files (exit code: $exitCode)" -ForegroundColor Yellow
    }
} else {
    Write-Host "WARNING: Scripts directory not found at $scriptsDir" -ForegroundColor Yellow
}

Write-Host ""

# Get the path to bootstrap.sh relative to this script
$bootstrapScriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'scripts/bootstrap.sh'

if (-not (Test-Path $bootstrapScriptPath)) {
    Write-Host "bootstrap.sh not found at $bootstrapScriptPath"
    exit 1
}

# Convert Windows path to WSL path
# Extract drive letter and convert to lowercase
$drive = $bootstrapScriptPath.Substring(0, 1).ToLower()
$pathWithoutDrive = $bootstrapScriptPath.Substring(2)
$wslPath = "/mnt/$drive" + $pathWithoutDrive.Replace('\', '/')

# Base64 encode the arguments for bootstrap.sh
$usernameB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($PostgresAdminUsername))
$passwordB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($PostgresAdminPassword))
$dbnameB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($PostgresAdminDbName))
$metastoreB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($MetastoreDbName))

# Additional defaults
$appNamespaceB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("data-platform-dev"))
$vaultNamespaceB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("vault-dev"))
$postgresServiceB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes("postgres-svc"))

# Convert SkipInitialSetup flag to base64 string
$skipInitValue = if ($SkipInitialSetup) { "true" } else { "false" }
$skipInitB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($skipInitValue))

# Convert SkipImageRebuild flag to base64 string
$skipImageValue = if ($SkipImageRebuild) { "true" } else { "false" }
$skipImageB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($skipImageValue))

# Base64 encode build version
$buildVersionB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($BuildVersion))

Write-Host "Running bootstrap.sh with encoded arguments"
Write-Host ""

# Create a temp log file in WSL to capture command output
$wslBootstrapLog = "/tmp/bootstrap-$timestamp.log"

# Run bootstrap script with cmd /c to preserve TTY for sudo prompts, tee output to log file
Write-Host "Executing bootstrap.sh (sudo password may be required):" -ForegroundColor Yellow
cmd /c "wsl bash -c `"(bash '$wslPath' --postgres_username='$usernameB64' --postgres_password='$passwordB64' --postgres_dbname='$dbnameB64' --metastore_dbname='$metastoreB64' --app_namespace='$appNamespaceB64' --vault_namespace='$vaultNamespaceB64' --postgres_service='$postgresServiceB64' --skip_initial_setup='$skipInitB64' --skip_image_rebuild='$skipImageB64' --build_version='$buildVersionB64') 2>&1 | tee '$wslBootstrapLog'`""

$bootstrapExitCode = $LASTEXITCODE

# Read back the log file and write via Write-Host for transcript capture
Write-Host ""
Write-Host "--- Bootstrap Script Log ---"
$logOutput = wsl bash -c "cat '$wslBootstrapLog' 2>/dev/null && rm -f '$wslBootstrapLog'" 2>&1
if ($logOutput) {
    $logOutput | ForEach-Object { Write-Host $_ }
}
Write-Host "--- End Bootstrap Script Log ---"

if ($bootstrapExitCode -ne 0) {
    Write-Host ""
    Write-Host "WARNING: Bootstrap script exited with code $bootstrapExitCode" -ForegroundColor Yellow
}

# After bootstrap.sh completes, set up port forwarding from Windows to WSL
Write-Host ""
Write-Host "Bootstrap completed. Setting up Windows port forwarding..."
Write-Host ""

# Get the path to wsl-port-fowards.ps1
$portForwardScriptPath = Join-Path -Path $PSScriptRoot -ChildPath 'scripts/wsl-port-fowards.ps1'

if (Test-Path $portForwardScriptPath) {
    # Execute wsl-port-fowards.ps1 to configure port forwarding
    & $portForwardScriptPath -Namespace "data-platform-dev"
}
else {
    Write-Warning "wsl-port-fowards.ps1 not found at $portForwardScriptPath. Skipping port forwarding setup."
}
$endTime = Get-Date
$duration = $endTime - $startTime

Write-Host ""
Write-Host "============================================" -ForegroundColor Green
Write-Host "Setup complete!" -ForegroundColor Green
Write-Host "============================================" -ForegroundColor Green
Write-Host "Start time:  $($startTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Gray
Write-Host "End time:    $($endTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Gray
Write-Host "Duration:    $($duration.Hours)h $($duration.Minutes)m $($duration.Seconds)s" -ForegroundColor Gray
Write-Host "Log file:    $logFile" -ForegroundColor Gray
Write-Host ""

Stop-Transcript
Write-Host ""

# Final redaction of password in the complete log
Redact-TranscriptPassword -LogPath $logFile -Password $PostgresAdminPassword
