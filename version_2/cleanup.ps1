[void][System.Reflection.Assembly]::LoadWithPartialName('System.Security')
function Remove-K3sBinariesIfExist {
    param($DistroName)
    $targets = @(
        '/usr/local/bin/k3s',
        '/usr/local/bin/k3s-uninstall.sh',
        '/usr/local/bin/k3s-killall.sh',
        '/usr/local/bin/k3s-network',
        '/usr/local/bin/kubectl',
        '/usr/local/bin/helm',
        '/usr/local/bin/crictl',
        '/usr/local/bin/ctr'
    )
    if ($WhatIf) {
        $rmCmd = "sudo rm -f $($targets -join ' ')"
        Write-Host "    [WhatIf] Would run: $rmCmd" -ForegroundColor Gray
        Write-Host "    [WhatIf] Would remove k3s binaries and related files." -ForegroundColor Gray
    } else {
        Write-Host "    Removing leftover k3s binaries and directories..." -ForegroundColor Yellow
        $rmCmd = "sudo rm -f $($targets -join ' ')"
        # Remove k3s-network as a directory if it exists
        wsl -d $DistroName -- bash -c "sudo rm -rf /usr/local/bin/k3s-network 2>/dev/null"
        # Remove all other targets as files
        $fileTargets = $targets | Where-Object { $_ -ne '/usr/local/bin/k3s-network' }
        if ($fileTargets.Count -gt 0) {
            $rmCmd = "sudo rm -f $($fileTargets -join ' ')"
            wsl -d $DistroName -- bash -c "$rmCmd 2>/dev/null"
        }
        Write-Host "    k3s binaries and related files removed." -ForegroundColor Gray
    }
}

# Manual parameter parsing for compatibility with Windows PowerShell 5.1
$CleanupLevel = "Standard"
$DistroName = "Ubuntu"
$DestroyAzureResources = $false
$Force = $false
$WhatIf = $false

foreach ($arg in $args) {
    if ($arg -like "-CleanupLevel*") {
        if ($arg -contains "=") {
            $CleanupLevel = $arg.Split('=')[1]
        } elseif ($args.IndexOf($arg) -lt ($args.Count - 1)) {
            $CleanupLevel = $args[$args.IndexOf($arg) + 1]
        }
    } elseif ($arg -like "-DistroName*") {
        if ($arg -contains "=") {
            $DistroName = $arg.Split('=')[1]
        } elseif ($args.IndexOf($arg) -lt ($args.Count - 1)) {
            $DistroName = $args[$args.IndexOf($arg) + 1]
        }
    } elseif ($arg -eq "-DestroyAzureResources") {
        $DestroyAzureResources = $true
    } elseif ($arg -eq "-Force") {
        $Force = $true
    } elseif ($arg -eq "-WhatIf") {
        $WhatIf = $true
    }
}

$ErrorActionPreference = 'Stop'

function Test-K3sNodesAvailable {
    param([string]$DistroName)
    try {
        $nodes = wsl -d $DistroName -- bash -c "kubectl get nodes --no-headers 2>/dev/null | wc -l" 2>$null
        if ($nodes -eq $null -or $nodes -eq "0" -or $nodes -eq 0) {
            return $false
        }
        return $true
    } catch {
        return $false
    }
}
function Test-Administrator {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
    return $principal.IsInRole([Security.Principal.WindowsBuiltinRole]::Administrator)
}

function Write-CleanupHeader {
    param([string]$Message)
    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host $Message -ForegroundColor Cyan
    Write-Host "========================================`n" -ForegroundColor Cyan
}

function Confirm-Action {
    param([string]$Message)
    if ($Force -or $WhatIf) {
        return $true
    }
    $response = Read-Host "$Message (y/N)"
    return $response -eq 'y' -or $response -eq 'Y'
}

function Invoke-CleanupCommand {
    param(
        [string]$Description,
        [scriptblock]$Command
    )
    
    Write-Host "  -> $Description" -ForegroundColor Yellow
    
    if ($WhatIf) {
        Write-Host "    [WhatIf] Would execute: $Command" -ForegroundColor Gray
        return
    }
    
    try {
        & $Command
        Write-Host "    [OK] Done" -ForegroundColor Green
    }
    catch {
        Write-Host "    [FAIL] Failed: $_" -ForegroundColor Red
    }
}

function Invoke-WSLCleanup {
    param([string]$DistroName)
# Use UTF8 without BOM and ensure Unix line endings
    $tempScript = [System.IO.Path]::GetTempFileName() + ".sh"
    $cleanupScript = @'
# Delete namespaces if kubectl exists
if command -v kubectl >/dev/null 2>&1; then
    echo '[WSL] Getting namespaces to delete...'
    # Get all namespaces except default and kube-*
    NAMESPACES=$(kubectl get namespaces -o jsonpath='{.items[*].metadata.name}' 2>/dev/null)
    for NS in $NAMESPACES; do
        case $NS in
            default|kube-*)
                echo "[WSL] Skipping system namespace: $NS"
                ;;
            *)
                echo "[WSL] Deleting namespace: $NS"
                kubectl delete namespace $NS --ignore-not-found=true --timeout=60s 2>/dev/null || true
                ;;
        esac
    done
else
    echo '[WSL] kubectl not found, skipping namespace deletion'
fi
'@
    # Write with Unix line endings and UTF8 (no BOM)
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($tempScript, ($cleanupScript -replace "\r\n", "`n"), $utf8NoBom)
    Write-Host "Copying cleanup script to WSL..." -ForegroundColor Yellow
    Get-Content $tempScript | wsl -d $DistroName -- bash -c "cat > /tmp/cleanup.sh"
    # Convert to Unix line endings in WSL (in case)
    wsl -d $DistroName -- bash -c "dos2unix /tmp/cleanup.sh 2>/dev/null || true"
    Write-Host "Running all cleanup commands in a single WSL sudo bash session..." -ForegroundColor Yellow
    wsl -d $DistroName -- sudo bash /tmp/cleanup.sh
    wsl -d $DistroName -- rm /tmp/cleanup.sh
    Remove-Item $tempScript
    Write-Host "WSL cleanup complete." -ForegroundColor Green
}

# Display cleanup plan only if not in WhatIf mode
if (-not $WhatIf) {
    Write-Host "`n========================================" -ForegroundColor Magenta
    Write-Host "  Kubernetes Platform Cleanup Script" -ForegroundColor Magenta
    Write-Host "========================================`n" -ForegroundColor Magenta

    Write-Host "Cleanup Level: " -NoNewline
    Write-Host $CleanupLevel -ForegroundColor Yellow
    Write-Host "Distro: " -NoNewline
    Write-Host $DistroName -ForegroundColor Yellow
    Write-Host "Azure Resources: " -NoNewline
    Write-Host $(if ($DestroyAzureResources) { "YES" } else { "NO" }) -ForegroundColor $(if ($DestroyAzureResources) { "Red" } else { "Green" })
    Write-Host "Mode: " -NoNewline
    Write-Host $(if ($WhatIf) { "WhatIf (Dry Run)" } elseif ($Force) { "Force (No Prompts)" } else { "Interactive" }) -ForegroundColor $(if ($WhatIf) { "Cyan" } elseif ($Force) { "Red" } else { "Green" })

    Write-Host "`nCleanup Levels:" -ForegroundColor White
    Write-Host "  - Minimal:  Delete all resources in app namespace except PVCs" -ForegroundColor Gray
    Write-Host "  - Standard: Delete all namespaces + remove port-forwards (default)" -ForegroundColor Gray
    Write-Host "  - Complete: + Uninstall K3s + remove local docker registry" -ForegroundColor Gray
    Write-Host "  - Full:     + Unregister WSL distro (WARNING: DELETES ALL DATA)" -ForegroundColor Gray
}

# Check if distro exists
$distroList = (wsl -l -q | Out-String).Trim() -split "`r?`n" | Where-Object { $_ -match '\S' } | ForEach-Object { $_.Trim() -replace '\x00', '' }
$distroExists = $distroList -contains $DistroName

if (-not $distroExists) {
    Write-Host "`nWARNING: WSL distro '$DistroName' not found. Nothing to clean up." -ForegroundColor Yellow
    exit 0
}

# Pre-check: Is k3s running, are nodes available, or do any k3s binaries exist?
$k3sNodesAvailable = Test-K3sNodesAvailable -DistroName $DistroName
$k3sBinariesExist = $false
$binaries = @('k3s','k3s-uninstall.sh','k3s-killall.sh','k3s-network','kubectl','helm')
foreach ($bin in $binaries) {
    $exists = wsl -d $DistroName -- bash -c "test -e /usr/local/bin/$bin && echo exists || echo missing" 2>$null
    if ($exists -eq "exists") { $k3sBinariesExist = $true }
}

if ($WhatIf) {
    # Print all step headers and descriptions, but do not run any commands
    Write-Host "`n========================================" -ForegroundColor Magenta
    Write-Host "  Kubernetes Platform Cleanup Script" -ForegroundColor Magenta
    Write-Host "========================================`n" -ForegroundColor Magenta

    Write-Host "Cleanup Level: " -NoNewline
    Write-Host $CleanupLevel -ForegroundColor Yellow
    Write-Host "Distro: " -NoNewline
    Write-Host $DistroName -ForegroundColor Yellow
    Write-Host "Azure Resources: " -NoNewline
    Write-Host $(if ($DestroyAzureResources) { "YES" } else { "NO" }) -ForegroundColor $(if ($DestroyAzureResources) { "Red" } else { "Green" })
    Write-Host "Mode: " -NoNewline
    Write-Host "Dry Run" -ForegroundColor Cyan

    Write-Host "`nCleanup Levels:" -ForegroundColor White
    Write-Host "  - Minimal:  Delete all resources in app namespace except PVCs" -ForegroundColor Gray
    Write-Host "  - Standard: Delete all namespaces + remove port-forwards (default)" -ForegroundColor Gray
    Write-Host "  - Complete: + Uninstall K3s + remove local docker registry" -ForegroundColor Gray
    Write-Host "  - Full:     + Unregister WSL distro (WARNING: DELETES ALL DATA)" -ForegroundColor Gray

    if ($DestroyAzureResources) {
        Write-Host "`n========================================" -ForegroundColor Cyan
        Write-Host "STEP 1: Destroying Azure Resources via Terraform" -ForegroundColor Cyan
        Write-Host "========================================`n" -ForegroundColor Cyan
        Write-Host "  -> Would run: terraform destroy -auto-approve" -ForegroundColor Yellow
        Write-Host "  -> Would remove Terraform state files" -ForegroundColor Yellow
    } else {
        Write-Host "`nSkipping Azure resource destruction (use -DestroyAzureResources to enable)" -ForegroundColor Gray
    }

    if ($CleanupLevel -eq "Minimal") {
        Write-Host "`n========================================" -ForegroundColor Cyan
        Write-Host "STEP 1: Removing Non-Azure Resources from Terraform State" -ForegroundColor Cyan
        Write-Host "========================================`n" -ForegroundColor Cyan
        Write-Host "  -> Would remove Helm/Vault/K8s resources from Terraform state (if any)" -ForegroundColor Yellow

        Write-Host "`n========================================" -ForegroundColor Cyan
        Write-Host "STEP 2: Cleaning Kubernetes Resources" -ForegroundColor Cyan
        Write-Host "========================================`n" -ForegroundColor Cyan
        Write-Host "  -> Would delete all resources in namespace `$APP_NAMESPACE (except PVCs)" -ForegroundColor Yellow
        Write-Host "`n[OK] Minimal cleanup complete! (Dry Run)" -ForegroundColor Green
        exit 0
    }

    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "STEP 1: Removing Non-Azure Resources from Terraform State + Deleting Namespaces" -ForegroundColor Cyan
    Write-Host "========================================`n" -ForegroundColor Cyan
    Write-Host "  -> Would remove Helm/Vault/K8s resources from Terraform state (if any)" -ForegroundColor Yellow
    Write-Host "  -> Would delete each non-system namespaces" -ForegroundColor Yellow

    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "STEP 2: Removing Port-Forwarding Rules" -ForegroundColor Cyan
    Write-Host "========================================`n" -ForegroundColor Cyan
    if (-not (Test-Administrator)) {
        Write-Host "  WARNING: Administrator privileges required for port-forwarding cleanup." -ForegroundColor Yellow
        Write-Host "  Skipping port-forwarding removal. Run as Administrator to clean these up." -ForegroundColor Yellow
    } else {
        Write-Host "  -> Would remove all WSL port forwards (netsh interface portproxy)" -ForegroundColor Yellow
        Write-Host "  -> Would remove all WSL-related firewall rules" -ForegroundColor Yellow
        Write-Host "  -> Would verify port-forward removal" -ForegroundColor Yellow
    }
    if ($CleanupLevel -eq "Standard") {
        Write-Host "`n[OK] Standard cleanup complete! (Dry Run)" -ForegroundColor Green
        Write-Host "  All namespaces deleted, port-forwards removed." -ForegroundColor Gray
        exit 0
    }

    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "STEP 3: Uninstalling K3s and Docker Registry" -ForegroundColor Cyan
    Write-Host "========================================`n" -ForegroundColor Cyan
    Write-Host "  -> Would run k3s-uninstall.sh (if exists)" -ForegroundColor Yellow
    Write-Host "  -> Would remove k3s binaries and related files" -ForegroundColor Yellow
    Write-Host "  -> Would verify K3s removal" -ForegroundColor Yellow
    Write-Host "  -> Would remove local-registry docker container (if exists)" -ForegroundColor Yellow
    Write-Host "  -> Would remove docker registry data directory" -ForegroundColor Yellow
    if ($CleanupLevel -eq "Complete") {
        Write-Host "`n[OK] Complete cleanup finished! (Dry Run)" -ForegroundColor Green
        Write-Host "  K3s uninstalled, local docker registry removed." -ForegroundColor Gray
        exit 0
    }

    Write-Host "`n========================================" -ForegroundColor Cyan
    Write-Host "STEP 4: Unregistering WSL Distro" -ForegroundColor Cyan
    Write-Host "========================================`n" -ForegroundColor Cyan
    Write-Host "  *** WARNING ***" -ForegroundColor Red
    Write-Host "  This will PERMANENTLY DELETE:" -ForegroundColor Red
    Write-Host "    - All files and data in $DistroName" -ForegroundColor Red
    Write-Host "    - All installed packages and configurations" -ForegroundColor Red
    Write-Host "    - All user data and home directories" -ForegroundColor Red
    Write-Host "  This action CANNOT be undone!" -ForegroundColor Red
    Write-Host "  -> Would list current WSL distros" -ForegroundColor Yellow
    Write-Host "  -> Would unregister WSL distro: $DistroName" -ForegroundColor Yellow
    Write-Host "  -> Would verify distro removal" -ForegroundColor Yellow
    Write-Host "`n[OK] FULL cleanup complete! (Dry Run)" -ForegroundColor Green
    Write-Host "  Everything has been removed including the WSL distro." -ForegroundColor Gray
    exit 0
}
# Confirm cleanup
if (-not $Force -and -not $WhatIf) {
    Write-Host "`r`nWARNING: This will remove deployed resources and services." -ForegroundColor Yellow
    if ($CleanupLevel -eq "Full") {
        Write-Host "WARNING: FULL cleanup will PERMANENTLY DELETE the WSL distro and all its data!" -ForegroundColor Red
    }
    if ($DestroyAzureResources) {
        Write-Host "WARNING: Azure resources will be DESTROYED via Terraform!" -ForegroundColor Red
    }
    
    if (-not (Confirm-Action "`nProceed with cleanup?")) {
        Write-Host "`nCleanup cancelled by user." -ForegroundColor Yellow
        exit 0
    }
}

# ==========================================
# STEP 1: Destroy Azure Resources (if requested)
# ==========================================
if ($DestroyAzureResources) {
    Write-CleanupHeader "STEP 1: Destroying Azure Resources via Terraform"
    
    # Check if terraform exists before trying to use it
    $terraformExists = wsl -d $DistroName -- bash -c "command -v terraform >/dev/null 2>&1 && echo exists || echo missing" 2>$null
    if ($terraformExists -ne "exists") {
        Write-Host "  -> Terraform not found in WSL, skipping Terraform destroy." -ForegroundColor Yellow
        Write-Host "  -> Azure resources may need to be manually removed from Azure Portal." -ForegroundColor Yellow
    } else {
        Invoke-CleanupCommand -Description "Running terraform destroy" -Command {
            wsl -d $DistroName -- bash -c 'cd terraform && terraform destroy -auto-approve'
        }
    }
    
    Invoke-CleanupCommand -Description "Removing Terraform state files" -Command {
        wsl -d $DistroName -- bash -c 'cd terraform && rm -f terraform.tfstate terraform.tfstate.backup .terraform.lock.hcl && rm -rf .terraform'
    }
}
else {
    Write-Host "`nSkipping Azure resource destruction (use -DestroyAzureResources to enable)" -ForegroundColor Gray
}

# ==========================================
# STEP 1: Destroy Non-Azure Terraform Resources (if not destroying Azure)
# ==========================================
if (-not $DestroyAzureResources) {
    Write-CleanupHeader "STEP 1: Removing Non-Azure Resources from Terraform State"
    
    # Check if terraform exists before trying to use it
    $terraformExists = wsl -d $DistroName -- bash -c "command -v terraform >/dev/null 2>&1 && echo exists || echo missing" 2>$null
    if ($terraformExists -ne "exists") {
        Write-Host "  -> Terraform not found in WSL, skipping Terraform state cleanup." -ForegroundColor Yellow
    } else {
    # Dynamically remove all non-Azure resources from Terraform state
    $nonAzurePatterns = @('^helm_release\\.', '^vault_', '^kubernetes_namespace_v1\\.', '^kubernetes_config_map\\.', '^kubernetes_secret\\.', '^kubernetes_service_account\\.', '^kubernetes_role\\.', '^kubernetes_role_binding\\.', '^kubernetes_cluster_role\\.', '^kubernetes_cluster_role_binding\\.')
    $tfStateList = wsl -d $DistroName -- bash -c "cd terraform && terraform state list" 2>$null
    if ($tfStateList) {
        $tfStateResources = $tfStateList -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
        $resourcesToRemove = $tfStateResources | Where-Object {
            $line = $_
            $nonAzurePatterns | Where-Object { $line -match $_ }
        }
        if ($resourcesToRemove.Count -gt 0) {
            foreach ($resource in $resourcesToRemove) {
                Invoke-CleanupCommand -Description "Removing $resource from Terraform state" -Command {
                    wsl -d $DistroName -- bash -c "cd terraform && terraform state rm $resource"
                }
            }
        } else {
            Write-Host "  -> No non-Azure Terraform resources to remove from state for CleanupLevel: $CleanupLevel" -ForegroundColor Yellow
        }
    } else {
        Write-Host "  -> No Terraform state found or state is empty." -ForegroundColor Yellow
    }
    } # End of terraform exists check
    # Now delete namespaces with kubectl after state rm (only for Standard+ levels)
    # Skip namespace deletion for Minimal cleanup level
    if ($CleanupLevel -ne "Minimal") {
        # First check if kubectl exists
        $kubectlExists = wsl -d $DistroName -- bash -c "command -v kubectl >/dev/null 2>&1 && echo exists || echo missing"
        if ($kubectlExists -eq "exists") {
            # Get all namespaces except kube-* and default
            # Use full path for kubeconfig to avoid issues with $HOME in non-login shells
            $kubeConfigPath = "/home/$(wsl -d $DistroName -- bash -c 'echo $USER')/.kube/config"
            $getNamespacesCmd = "export KUBECONFIG=$kubeConfigPath; kubectl get namespaces -o jsonpath='{.items[*].metadata.name}'"
            $allNamespaces = wsl -d $DistroName -- bash -c "$getNamespacesCmd" 2>$null
            if ($allNamespaces) {
            $namespaceList = $allNamespaces -split ' ' | Where-Object { $_ -and $_ -notmatch '^kube-' -and $_ -ne 'default' }
            foreach ($ns in $namespaceList) {
                Invoke-CleanupCommand -Description "Deleting namespace $ns with kubectl" -Command {
                    wsl -d $DistroName -- bash -c "export KUBECONFIG=$kubeConfigPath; kubectl delete namespace $ns --ignore-not-found=true --timeout=60s"
                }
            }
            } else {
                Write-Host "  -> No namespaces found or unable to query namespaces." -ForegroundColor Yellow
            }
        } else {
            Write-Host "  -> kubectl not found, skipping namespace deletion." -ForegroundColor Yellow
        }
    } # End of Minimal check
}

# ==========================================
# STEP 2: Clean Kubernetes Resources (MINIMAL ONLY)
# ==========================================
# Only run for Minimal cleanup - Standard+ already deletes namespaces in STEP 1b
if ($CleanupLevel -eq "Minimal") {
    if ($k3sNodesAvailable -or (-not $DestroyAzureResources)) {
        Write-CleanupHeader "STEP 2: Cleaning Kubernetes Resources"
        
        $kubectlExists = wsl -d $DistroName -- bash -c "command -v kubectl >/dev/null 2>&1 && echo exists || echo missing"
        if ($kubectlExists -eq "exists") {
            Invoke-CleanupCommand -Description "Deleting all resources in app namespace (except PVCs)" -Command {
                # Use a here-document script to run all cleanup commands in a single bash session
                $tempScript = [System.IO.Path]::GetTempFileName() + ".sh"
                $cleanupScript = @'
#!/bin/bash
# Get APP_NAMESPACE from bashrc (first match only, trimmed)
APP_NAMESPACE=$(grep "^export APP_NAMESPACE=" ~/.bashrc 2>/dev/null | head -1 | sed 's/export APP_NAMESPACE=//' | tr -d '"' | tr -d "'" | tr -d '\n' | tr -d '\r' | xargs)

if [ -z "$APP_NAMESPACE" ]; then
    echo "[ERROR] APP_NAMESPACE not found in ~/.bashrc"
    exit 1
fi

echo "[INFO] Found APP_NAMESPACE: $APP_NAMESPACE"

# Set KUBECONFIG for non-login shell
export KUBECONFIG="$HOME/.kube/config"

# Check if namespace exists
if ! kubectl get namespace "$APP_NAMESPACE" >/dev/null 2>&1; then
    echo "[WARN] Namespace $APP_NAMESPACE does not exist. Skipping."
    exit 0
fi

echo "[INFO] Deleting all resources in $APP_NAMESPACE namespace (except PVCs)..."
echo

# Delete all standard resources
echo "  -> Deleting deployments, replicasets, pods, services..."
kubectl delete all --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting configmaps..."
kubectl delete configmaps --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting secrets..."
kubectl delete secrets --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting serviceaccounts..."
kubectl delete serviceaccounts --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting roles..."
kubectl delete roles --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting rolebindings..."
kubectl delete rolebindings --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting jobs..."
kubectl delete jobs --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "  -> Deleting statefulsets..."
kubectl delete statefulsets --all -n "$APP_NAMESPACE" --ignore-not-found=true --timeout=60s 2>/dev/null || true

echo "[OK] All resources deleted (PVCs preserved)"
'@
                # Write with Unix line endings and UTF8 (no BOM)
                $utf8NoBom = New-Object System.Text.UTF8Encoding $false
                [System.IO.File]::WriteAllText($tempScript, ($cleanupScript -replace "`r`n", "`n"), $utf8NoBom)
                
                # Copy script to WSL and execute
                Get-Content $tempScript | wsl -d $DistroName -- bash -c "cat > /tmp/minimal-cleanup.sh"
                wsl -d $DistroName -- bash -c "dos2unix /tmp/minimal-cleanup.sh 2>/dev/null || true"
                wsl -d $DistroName -- bash -c "chmod +x /tmp/minimal-cleanup.sh"
                wsl -d $DistroName -- bash /tmp/minimal-cleanup.sh
                wsl -d $DistroName -- rm -f /tmp/minimal-cleanup.sh
                Remove-Item $tempScript
            }
        } else {
            Write-Host "  -> kubectl not found, skipping resource deletion." -ForegroundColor Yellow
        }
        Write-Host "`n[OK] Minimal cleanup complete!" -ForegroundColor Green
        exit 0
    }
    else {
        Write-Host "`nSkipping Kubernetes resource cleanup (no active K3s cluster found)" -ForegroundColor Gray
        Write-Host "`n[OK] Minimal cleanup complete!" -ForegroundColor Green
        exit 0
    }
}


# ==========================================
# STEP 2: Remove Port-Forwarding Rules (STANDARD+)
# ==========================================
Write-CleanupHeader "STEP 2: Removing Port-Forwarding Rules"

if (-not (Test-Administrator)) {
    Write-Host "  WARNING: Administrator privileges required for port-forwarding cleanup." -ForegroundColor Yellow
    Write-Host "  Skipping port-forwarding removal. Run as Administrator to clean these up." -ForegroundColor Yellow
}
else {
    Invoke-CleanupCommand -Description "Removing all WSL port forwards" -Command {
        Write-Host "    Getting all existing port forwards..." -ForegroundColor Gray
        $proxies = netsh interface portproxy show v4tov4
        
        if ($proxies) {
            # Parse the output to extract port forwards
            $lines = $proxies -split "`n" | Select-Object -Skip 4 | Where-Object { $_ -match '\S' }
            $removedCount = 0
            
            foreach ($line in $lines) {
                if ($line -match '^\s*(\S+)\s+(\d+)\s+(\S+)\s+(\d+)') {
                    $listenAddress = $matches[1]
                    $listenPort = $matches[2]
                    
                    Write-Host "    Removing port forward: $listenAddress`:$listenPort" -ForegroundColor Gray
                    netsh interface portproxy delete v4tov4 listenaddress=$listenAddress listenport=$listenPort 2>$null
                    $removedCount++
                }
            }
            
            if ($removedCount -gt 0) {
                Write-Host "    Removed $removedCount port forward(s)" -ForegroundColor Gray
            } else {
                Write-Host "    No port forwards found to remove" -ForegroundColor Gray
            }
        } else {
            Write-Host "    No port forwards found" -ForegroundColor Gray
        }
    }
    
    Invoke-CleanupCommand -Description "Removing all WSL-related firewall rules" -Command {
        Write-Host "    Getting WSL-related firewall rules..." -ForegroundColor Gray
        $wslRules = Get-NetFirewallRule | Where-Object { $_.DisplayName -like "WSL*" }
        
        if ($wslRules) {
            $removedCount = 0
            foreach ($rule in $wslRules) {
                Write-Host "    Removing firewall rule: $($rule.DisplayName)" -ForegroundColor Gray
                Remove-NetFirewallRule -DisplayName $rule.DisplayName -ErrorAction SilentlyContinue
                $removedCount++
            }
            Write-Host "    Removed $removedCount firewall rule(s)" -ForegroundColor Gray
        } else {
            Write-Host "    No WSL firewall rules found" -ForegroundColor Gray
        }
    }
    
    Invoke-CleanupCommand -Description "Verifying port-forward removal" -Command {
        $proxies = netsh interface portproxy show v4tov4
        $lines = $proxies -split "`n" | Select-Object -Skip 4 | Where-Object { $_ -match '\S' }
        
        if ($lines) {
            Write-Host "    WARNING: Some port-forwards still exist" -ForegroundColor Yellow
        }
        else {
            Write-Host "    All port-forwards removed successfully" -ForegroundColor Green
        }
    }
}

if ($CleanupLevel -eq "Standard") {
    Write-Host "`n[OK] Standard cleanup complete!" -ForegroundColor Green
    Write-Host "  All namespaces deleted, port-forwards removed." -ForegroundColor Gray
    exit 0
}

# ==========================================
# STEP 3: Uninstall K3s and Docker Registry (COMPLETE+)
# ==========================================
Write-CleanupHeader "STEP 3: Uninstalling K3s and Docker Registry"

if ($CleanupLevel -eq "Complete" -or $CleanupLevel -eq "Full") {
    if (-not $Force -and -not $WhatIf) {
        if (-not (Confirm-Action "Completely uninstall Kubernetes and Docker registry from $DistroName?")) {
            Write-Host "`nSkipping K3s and Docker registry uninstall." -ForegroundColor Yellow
            Write-Host "`n[OK] Cleanup complete (without K3s uninstall)!" -ForegroundColor Green
            exit 0
        }
    }
    Invoke-CleanupCommand -Description "Uninstalling K3s and Docker registry" -Command {
        # Use a here-document script to run all uninstall commands in a single bash session
        $tempScript = [System.IO.Path]::GetTempFileName() + ".sh"
        $uninstallScript = @'
#!/bin/bash
echo "[INFO] Starting K3s and Docker registry uninstall..."

# Run k3s-uninstall.sh if it exists
if [ -f /usr/local/bin/k3s-uninstall.sh ]; then
    echo "  -> Running k3s-uninstall.sh..."
    sudo /usr/local/bin/k3s-uninstall.sh 2>/dev/null || true
else
    echo "  -> k3s-uninstall.sh not found, skipping..."
fi

# Remove k3s binaries and related files
echo "  -> Removing k3s binaries and related files..."
sudo rm -rf /usr/local/bin/k3s-network 2>/dev/null || true
sudo rm -f /usr/local/bin/k3s /usr/local/bin/k3s-uninstall.sh /usr/local/bin/k3s-killall.sh /usr/local/bin/kubectl /usr/local/bin/helm /usr/local/bin/crictl /usr/local/bin/ctr 2>/dev/null || true

# Verify K3s removal
if command -v k3s >/dev/null 2>&1; then
    echo "  -> WARNING: K3s binary still exists"
else
    echo "  -> K3s fully removed"
fi

# Remove local Docker registry container
echo "  -> Checking for local-registry container..."
if sudo docker ps -a --format '{{.Names}}' 2>/dev/null | grep -q '^local-registry$'; then
    echo "  -> Stopping and removing local-registry container..."
    sudo docker rm -f local-registry 2>/dev/null || true
    echo "  -> Local registry container removed."
else
    echo "  -> No local-registry container found, skipping..."
fi

# Remove registry data directory
echo "  -> Removing docker registry data directory ~/docker-registry..."
sudo rm -rf ~/docker-registry 2>/dev/null || true
if [ -d ~/docker-registry ]; then
    echo "  -> WARNING: Failed to remove ~/docker-registry"
else
    echo "  -> Docker registry data removed."
fi

echo "[OK] K3s and Docker registry uninstall complete"
'@
        # Write with Unix line endings and UTF8 (no BOM)
        $utf8NoBom = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($tempScript, ($uninstallScript -replace "`r`n", "`n"), $utf8NoBom)
        
        # Copy script to WSL and execute
        Get-Content $tempScript | wsl -d $DistroName -- bash -c "cat > /tmp/k3s-uninstall.sh"
        wsl -d $DistroName -- bash -c "dos2unix /tmp/k3s-uninstall.sh 2>/dev/null || true"
        wsl -d $DistroName -- bash -c "chmod +x /tmp/k3s-uninstall.sh"
        wsl -d $DistroName -- bash /tmp/k3s-uninstall.sh
        wsl -d $DistroName -- rm -f /tmp/k3s-uninstall.sh
        Remove-Item $tempScript
    }
}

if ($CleanupLevel -eq "Complete") {
    Write-Host "`n[OK] Complete cleanup finished!" -ForegroundColor Green
    Write-Host "  K3s uninstalled, local docker registry removed." -ForegroundColor Gray
    exit 0
}

# ==========================================
# STEP 4: Unregister WSL Distro (FULL ONLY)
# ==========================================
if ($CleanupLevel -eq "Full") {
    Write-CleanupHeader "STEP 4: Unregistering WSL Distro"
    
    Write-Host "  *** WARNING ***" -ForegroundColor Red
    Write-Host "  This will PERMANENTLY DELETE:" -ForegroundColor Red
    Write-Host "    - All files and data in $DistroName" -ForegroundColor Red
    Write-Host "    - All installed packages and configurations" -ForegroundColor Red
    Write-Host "    - All user data and home directories" -ForegroundColor Red
    Write-Host "  This action CANNOT be undone!" -ForegroundColor Red
    
    if (-not $Force -and -not $WhatIf) {
        Write-Host "`n  Type the distro name exactly to confirm: " -NoNewline -ForegroundColor Yellow
        $confirmation = Read-Host
        
        if ($confirmation -ne $DistroName) {
            Write-Host "`n[CANCELLED] Distro name did not match. Skipping WSL unregister." -ForegroundColor Yellow
            Write-Host "`n[OK] Cleanup complete (distro preserved)!" -ForegroundColor Green
            exit 0
        }
    }
    
    Invoke-CleanupCommand -Description "Listing current WSL distros" -Command {
        $distros = wsl --list --verbose
        Write-Host "    Current distros:`n$distros" -ForegroundColor Gray
    }
    
    Invoke-CleanupCommand -Description "Unregistering WSL distro: $DistroName" -Command {
        wsl --unregister $DistroName
    }
    
    Invoke-CleanupCommand -Description "Verifying distro removal" -Command {
        $remainingDistros = (wsl -l -q | Out-String).Trim() -split "`r?`n" | Where-Object { $_ -match '\S' } | ForEach-Object { $_.Trim() -replace '\x00', '' }
        if ($remainingDistros -contains $DistroName) {
            Write-Host "    WARNING: Distro still exists!" -ForegroundColor Red
        }
        else {
            Write-Host "    Distro successfully removed" -ForegroundColor Gray
        }
    }
    
    Write-Host "`n[OK] FULL cleanup complete!" -ForegroundColor Green
    Write-Host "  Everything has been removed including the WSL distro." -ForegroundColor Gray
}

# Final summary
Write-Host "`n========================================" -ForegroundColor Green
Write-Host "  Cleanup Completed Successfully" -ForegroundColor Green
Write-Host "========================================`n" -ForegroundColor Green
