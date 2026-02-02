## Kubernetes + Vault + Spark Data Platform Bootstrap

End-to-end automation to provision K3s on WSL, deploy infrastructure with Terraform/Helm, bootstrap Vault with Kubernetes auth and dynamic database secrets, and deploy Apache Spark with JupyterLab.

### Prerequisites
- Windows 10/11 with WSL enabled; Ubuntu-22.04 distro available or installable
- PowerShell 7+
- Azure subscription ID and tenant ID (for Terraform service principal creation)

### Quick Start

**Complete Platform Deployment**

The `setup.ps1` script handles everything - from initial WSL setup to full deployment.

**First-time deployment** (automatically sets up WSL if needed):
```powershell
PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
    -PostgresAdminUsername "postgres" `
    -PostgresAdminPassword "password" `
    -PostgresAdminDbName "postgres"
```

**Note:** If Ubuntu is not installed, the script will launch the WSL Ubuntu installation interactively. You'll be prompted to create a Unix username and password. After completing the setup, type `exit` to return to PowerShell and continue the installation.

**Subsequent deployments** (skips WSL setup and Docker image rebuild):
```powershell
PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
    -PostgresAdminUsername "postgres" `
    -PostgresAdminPassword "password" `
    -PostgresAdminDbName "postgres" `
    -SkipInitialSetup `
    -SkipImageRebuild
```

**Advanced usage** (custom build version and metastore database):
```powershell
PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
    -PostgresAdminUsername "postgres" `
    -PostgresAdminPassword "password" `
    -PostgresAdminDbName "postgres" `
    -MetastoreDbName "spark_metastore" `
    -BuildVersion "1.0" `
    -SkipInitialSetup `
    -SkipImageRebuild
```

**What the script does:**
1. **Auto-detects** if WSL Ubuntu distro exists; launches interactive installation if needed (prompts for Unix username/password)
2. Runs initial WSL setup if needed (installs K3s, kubectl, helm, terraform, Docker, local registry, Azure CLI)
3. Checks for existing Docker images and skips rebuild if `-SkipImageRebuild` is specified and images exist
4. Builds and pushes Spark Docker images to local registry (if not skipped)
5. Deploys Spark with Hive Metastore via Helm
6. Queries Kubernetes for NodePort services and exports configuration to `~/portforward_config.txt`
7. Configures Windows-to-WSL port-forwarding for external access using the exported configuration

**Parameters:**
- `-PostgresAdminUsername` (Required): Postgres admin username
- `-PostgresAdminPassword` (Required): Postgres admin password
- `-PostgresAdminDbName` (Required): Postgres admin database name
- `-MetastoreDbName` (Optional): Hive Metastore database name (default: "spark_metastore")
- `-DistroName` (Optional): WSL distribution name (default: "Ubuntu")
- `-BuildVersion` (Optional): Docker image build version tag (default: "1.0")
- `-SkipInitialSetup` (Optional): Skip WSL initialization (assumes K3s already installed)
- `-SkipImageRebuild` (Optional): Skip Docker image rebuild if images with specified version exist

**Notes:**
- First-time setup launches interactive Ubuntu installation if not present
- Use `-SkipInitialSetup` for subsequent deployments (assumes WSL already configured)
- Use `-SkipImageRebuild` to save time when images are already built
- Docker images are tagged with build version: `spark-delta:4.0.1-Build-v{BuildVersion}`
- Error messages include exit code explanations (127 = command not found, etc.)

### Advanced Operations

**Force Docker image rebuild** (even with `-SkipImageRebuild`):
```bash
wsl -d Ubuntu bash scripts/build-docker-images.sh "1.0" "false"
```

**Check existing Docker images**:
```bash
wsl -d Ubuntu docker images | grep spark-delta
```

**Manual Helm deployment** (if needed):
```bash
wsl -d Ubuntu bash -c "cd charts/vault && helm dependency build && helm upgrade --install vault-dev . -f values.yaml --namespace vault-dev --create-namespace"
```

### What Gets Deployed

- **Spark**: Apache Spark 4.0.1 with Delta Lake, JupyterLab, Hive Metastore
- **Postgres**: StatefulSet for Hive Metastore backend
- **Networking**: Automatic port-forwarding for all NodePort services from Windows to WSL

### Access Services

After deployment:
- **JupyterLab**: http://localhost:8888 (token: `jupyter`)
- **Postgres**: localhost:5432 (user: postgres, password: as configured)

Port forwarding is automatically configured based on the NodePort services deployed in your namespace.

### Post-Installation Verification

**1. Check Pod Status**

Verify all pods are running:
```bash
kubectl get pods -n data-platform-dev
```

Expected output:
```
NAME                READY   STATUS    RESTARTS   AGE
postgres-0          2/2     Running   0          5m
spark-notebook-0    2/2     Running   0          3m
```

**2. Get Jupyter Notebook URL and Token**

Retrieve the JupyterLab access URL from the pod logs:
```bash
kubectl logs -n data-platform-dev spark-notebook-0 -c spark-notebook | grep "127.0.0.1:8888"
```

Look for output containing:
```
http://127.0.0.1:8888/lab?token=jupyter
```

**Copy the URL and paste it into your web browser.**

Access options:
- **Local access**: http://localhost:8888/lab?token=jupyter or http://127.0.0.1:8888/lab?token=jupyter
- **Remote access**: http://DRAS-AI-0003:8888/lab?token=jupyter (replace `DRAS-AI-0003` with your machine's hostname)

**3. Verify Metastore Database Connection and Initialization**

Using **pgAdmin 4** on your Windows host:
1. Create a new server connection:
   - Host: localhost
   - Port: 5432
   - Database: spark_metastore
   - Username: postgres
   - Password: (as configured during deployment)

2. Query the metastore tables:
```sql
-- Check databases
SELECT * FROM "DBS";

-- Check tables
SELECT * FROM "TBLS";
```

Initially, these tables should be empty or contain only default entries.

**4. Create Sample Delta Table**

In a new JupyterLab notebook cell, create a test Delta table:

```python
import os
import socket
from pyspark.sql import SparkSession
from delta.tables import DeltaTable

# Build the SparkSession with K8s and Hive configurations
spark = SparkSession.builder \
    .appName("spark-notebook-interactive") \
    .config("spark.driver.host", os.environ.get("POD_IP")) \
    .config("spark.hadoop.javax.jdo.option.ConnectionUserName", os.environ.get('HIVE_METASTORE_DB_USER')) \
    .config("spark.hadoop.javax.jdo.option.ConnectionPassword", os.environ.get('HIVE_METASTORE_DB_PASSWORD')) \
    .config("spark.kubernetes.executor.deleteOnTermination", "false") \
    .enableHiveSupport() \
    .getOrCreate()

# Create a schema
spark.sql("CREATE SCHEMA IF NOT EXISTS bronze")

# Create sample data
data = [(1, "A"), (2, "B")]
df = spark.createDataFrame(data, ["id", "value"])

# Write as a managed Delta table
df.write.format("delta").mode("overwrite").saveAsTable("bronze.managed_table")

# Verify the table
spark.table("bronze.managed_table").show()
```

After running this cell, **refresh your queries in pgAdmin 4**:
```sql
-- You should see a new entry in DBS for 'bronze' schema
SELECT * FROM "DBS";

-- You should see a new entry in TBLS for 'managed_table'
SELECT * FROM "TBLS";
```

**5. Delete the Test Table**

Clean up by dropping the test table:

```python
# Drop the table
spark.sql("DROP TABLE bronze.managed_table")

# Verify deletion
spark.sql("SHOW TABLES IN bronze").show()
```

**Verify in pgAdmin 4** that the table entry is removed from the `TBLS` table:
```sql
SELECT * FROM "TBLS" WHERE "TBL_NAME" = 'managed_table';
-- Should return no rows
```

This confirms that:
- ✅ Spark can connect to the Hive Metastore
- ✅ Delta Lake tables are properly registered
- ✅ Metadata is persisted in PostgreSQL
- ✅ Table lifecycle (create/drop) is working correctly

---

## Spark Helm Chart

Apache Spark with JupyterLab notebook integrated with HashiCorp Vault for secrets management.

### Features

- Apache Spark 4.0.1 with Delta Lake support
- JupyterLab interface for interactive development
- HashiCorp Vault integration for secure credential management
- Hive Metastore connection to PostgreSQL
- Persistent storage for notebooks, warehouse, and event logs
- RBAC configuration for Spark executor management

### Prerequisites

- Kubernetes cluster with kubectl configured
- Helm 3.x
- HashiCorp Vault deployed and configured (see charts/vault)
- PostgreSQL deployed for Hive Metastore (see charts/postgres)
- Local container registry at localhost:5000 with spark-delta image

### Manual Installation

If you need to install the Spark chart separately:

```bash
helm upgrade --install spark ./charts/spark \
  -n data-platform-dev \
  --create-namespace \
  --wait \
  --timeout 10m
```

### Configuration

Key values that can be customized in `values.yaml`:

- `spark.image.repository`: Spark Docker image repository
- `spark.image.tag`: Spark Docker image tag
- `vault.address`: Vault service address
- `pvc.size`: Size of persistent volumes
- `service.type`: Service type (ClusterIP, NodePort, LoadBalancer)

### Vault Integration

**Note:** Vault integration is currently commented out in the deployment scripts. To enable:
1. Uncomment the Vault deployment sections in `bootstrap.sh`
2. The chart includes a Vault agent sidecar that:
   - Authenticates using Kubernetes auth method
   - Fetches PostgreSQL credentials from Vault
   - Renders templates with database connection info
   - Auto-refreshes credentials on rotation

### Components

- **StatefulSet**: Runs JupyterLab with Spark and Vault agent sidecar
- **Service**: Exposes JupyterLab interface
- **ServiceAccounts**: spark-notebook-sa, postgres-sa
- **RBAC**: Role and RoleBinding for Spark executor pod management
- **PVCs**: Persistent storage for notebooks, warehouse, event logs
- **ConfigMaps**: Spark, Hive, JupyterLab, and Vault configurations

### Spark Troubleshooting

Check pod status:
```bash
kubectl get pods -n data-platform-dev
kubectl describe pod spark-notebook-0 -n data-platform-dev
```

View logs:
```bash
kubectl logs -n data-platform-dev spark-notebook-0 -c spark-notebook
kubectl logs -n data-platform-dev spark-notebook-0 -c vault-agent
```

Verify Vault secrets:
```bash
kubectl exec -n data-platform-dev spark-notebook-0 -c spark-notebook -- cat /etc/secrets/postgres/metastore-admin-creds.env
```

---

### File Structure

**Infrastructure:**
- `terraform/` - Terraform modules (main.tf, kubernetes.tf, vault.tf)
- `charts/` - Helm charts (postgres, spark, vault-token-reviewer, blob-csi-driver)

**Automation Scripts:**
- `setup.ps1` - Main deployment orchestrator with parameter validation and error handling (Windows PowerShell)
- `scripts/bootstrap.sh` - Orchestrates WSL initialization, Docker builds, and Helm deployments (WSL bash)
- `scripts/wsl-port-fowards.ps1` - Configures Windows-to-WSL port forwarding for NodePort services
- `scripts/wsl-init.sh` - Initializes WSL environment with K3s and required tools
- `scripts/build-docker-images.sh` - Builds and pushes Docker images to local registry

**Port Forwarding:**
The deployment automatically sets up port forwarding from Windows to WSL2:
1. `bootstrap.sh` queries Kubernetes for all NodePort services
2. Exports configuration to `~/portforward_config.txt` in format: `service|port|nodeport`
3. `wsl-port-fowards.ps1` reads this file and creates Windows netsh portproxy rules
4. Falls back to direct kubectl queries if config file is not found
- `scripts/wsl-init.sh` - Installs K3s, Docker, kubectl, helm, vault CLI, Azure CLI in WSL
- `scripts/build-docker-images.sh` - Build and push Spark images with version tagging and skip logic
- `scripts/setup-port-forwarding.sh` - Setup K3s service port-forwards in WSL
- `scripts/wsl-port-fowards.ps1` - Configure Windows netsh port-forwarding rules
- `cleanup.ps1` - Automated teardown with multiple cleanup levels

### Troubleshooting

**Exit Code Errors:**
- **Exit code 127**: Command not found - check if required tools are installed (docker, helm, kubectl)
- **Exit code 126**: Command cannot execute - check file permissions
- **Exit code 1-125**: Script-specific error - review error output above the exit message

**Ubuntu Installation:**
- If WSL installation hangs, ensure Windows features are enabled: `dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart`
- After Ubuntu installation completes, type `exit` to return to PowerShell
- If installation fails, manually run: `wsl --install Ubuntu`

**Docker Image Build Issues:**
- Check if Docker is running: `wsl -d Ubuntu docker ps`
- Verify local registry: `wsl -d Ubuntu docker ps | grep local-registry`
- Check build logs in bootstrap.sh output
- Force rebuild: remove `-SkipImageRebuild` flag

**Helm Repository Errors:**
- "no repository definition" error: HashiCorp repo added automatically in bootstrap.sh
- Manually add if needed: `helm repo add hashicorp https://helm.releases.hashicorp.com && helm repo update`

**Port-forwarding issues:**
- Check Windows firewall rules: `Get-NetFirewallRule -DisplayName "Jupyter Notebook"`
- Verify netsh proxy: `netsh interface portproxy show v4tov4`
- Check K3s port-forwards: `wsl -d Ubuntu sudo ps aux | grep kubectl | grep port-forward`

**Vault connection failures:**
- Verify Vault pod: `kubectl get pods -n vault-dev`
- Check DNS resolution: `kubectl exec postgres-0 -n data-platform-dev -- nslookup vault-dev.vault-dev`
- Review logs: `kubectl logs postgres-0 -n data-platform-dev -c vault-agent`

### Teardown

**Quick Cleanup with Script**

Use the provided cleanup script for automated teardown with different cleanup levels:

```powershell
# Test first with dry run to see what would happen
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Full -WhatIf

# Minimal: Delete all resources in app namespace except PVCs (preserves namespace)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Minimal

# Standard: Delete all namespaces + remove port-forwards (default)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Standard

# Complete: + Uninstall K3s + remove local docker registry
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Complete

# Full: + Unregister WSL distro (DELETES ALL DATA!)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Full

# With Azure resource destruction (runs terraform destroy first)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Standard -DestroyAzureResources

# Force mode - skip all confirmation prompts
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Complete -Force

# Custom distro name
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Standard -DistroName "Ubuntu"

# Complete cleanup with Azure resources (requires Administrator for port-forwards)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Full -DestroyAzureResources -Force
```

**Cleanup Levels:**
- **Minimal**: Deletes all resources in app namespace (deployments, pods, services, configmaps, secrets, etc.) **except PVCs** - preserves data for quick redeployment
- **Standard**: Removes non-Azure Terraform state + deletes all namespaces + removes Windows port-forwarding rules
- **Complete**: Standard + Completely uninstalls K3s + removes local Docker registry container and data
- **Full**: Complete + Unregisters WSL distro (⚠️ **permanently deletes all data**)

**Parameters:**
- `-CleanupLevel`: `Minimal`, `Standard`, `Complete`, or `Full` (default: `Standard`)
- `-DestroyAzureResources`: Runs `terraform destroy` to remove Azure resources before cleanup
- `-DistroName`: WSL distro name (default: `Ubuntu`)
- `-Force`: Skip all confirmation prompts (use with caution!)
- `-WhatIf`: Dry run mode - shows what would be executed without making changes

**What Each Level Does:**

| Step | Minimal | Standard | Complete | Full |
|------|---------|----------|----------|------|
| Remove non-Azure Terraform state | ✓ | ✓ | ✓ | ✓ |
| Delete resources in app namespace (except PVCs) | ✓ | - | - | - |
| Delete all namespaces | - | ✓ | ✓ | ✓ |
| Remove port-forwarding rules | - | ✓ | ✓ | ✓ |
| Uninstall K3s | - | - | ✓ | ✓ |
| Remove local Docker registry | - | - | ✓ | ✓ |
| Unregister WSL distro | - | - | - | ✓ |

**Important Notes:**
- Port-forwarding removal requires **Administrator privileges**
- Complete cleanup removes the local Docker registry container (`local-registry`) and data directory (`~/docker-registry`)
- Full cleanup requires typing the distro name exactly to confirm
- Use `-WhatIf` first to preview actions before executing
- Azure resource destruction is optional and must be explicitly enabled
- Minimal cleanup is ideal for quick redeployment - preserves PVCs so data persists

---

#### Manual Cleanup - Without Azure Provisioning

If you deployed **without Azure resources** (no `-AzureSubscriptionId` or `-TenantId` provided):

**1. Clean Kubernetes resources:**
```bash
# Delete all namespaces and deployed resources
wsl -d Ubuntu -- kubectl delete namespace vault-dev data-platform-dev --ignore-not-found=true

# Verify removal
wsl -d Ubuntu -- kubectl get namespaces
```

**2. Stop K3s service:**
```bash
wsl -d Ubuntu -- sudo service k3s stop
```

**3. Remove port-forwarding rules (Windows PowerShell as Administrator):**
```powershell
# Remove port proxy rules
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=8888
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=5433
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=8200

# Remove firewall rules
Remove-NetFirewallRule -DisplayName "Jupyter Notebook" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "Postgres" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "Vault" -ErrorAction SilentlyContinue

# Verify removal
netsh interface portproxy show v4tov4
```

**4. (Optional) Completely remove K3s installation:**
```bash
wsl -d Ubuntu -- /usr/local/bin/k3s-uninstall.sh
```

**5. (Optional) Remove local Docker registry:**
```bash
# Remove the registry container
wsl -d Ubuntu -- sudo docker rm -f local-registry

# Remove the registry data directory
wsl -d Ubuntu -- sudo rm -rf ~/docker-registry
```

**6. (Optional) Uninstall WSL distro:**

⚠️ **WARNING**: This permanently deletes all data in the WSL distro including files, configurations, and installed packages.

```powershell
# List all WSL distros to verify the name
wsl --list --verbose

# Unregister (delete) the distro
wsl --unregister Ubuntu

# Verify removal
wsl --list --verbose
```

---

#### With Azure Provisioning

If you deployed **with Azure resources** (provided `-AzureSubscriptionId` and `-TenantId`):

**1. Destroy Terraform-managed Azure resources:**
```bash
wsl -d Ubuntu -- bash -c "cd terraform && terraform destroy -auto-approve"
```

**2. Clean remaining Kubernetes resources:**
```bash
# Delete all namespaces and deployed resources
wsl -d Ubuntu -- kubectl delete namespace vault-dev data-platform-dev --ignore-not-found=true

# Remove any lingering PVCs
wsl -d Ubuntu -- kubectl delete pvc --all -n data-platform-dev --ignore-not-found=true
```

**3. Delete Azure Service Principal (if desired):**
```powershell
# Login to Azure
az login

# List service principals (find the one created during setup)
az ad sp list --display-name "data-platform-dev-tf-sp" --query "[].{Name:displayName, AppId:appId}" -o table

# Delete the service principal
az ad sp delete --id <app-id-from-above>
```

**4. Stop K3s service:**
```bash
wsl -d Ubuntu -- sudo service k3s stop
```

**5. Remove port-forwarding rules (Windows PowerShell as Administrator):**
```powershell
# Remove port proxy rules
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=8888
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=5433
netsh interface portproxy delete v4tov4 listenaddress=0.0.0.0 listenport=8200

# Remove firewall rules
Remove-NetFirewallRule -DisplayName "Jupyter Notebook" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "Postgres" -ErrorAction SilentlyContinue
Remove-NetFirewallRule -DisplayName "Vault" -ErrorAction SilentlyContinue

# Verify removal
netsh interface portproxy show v4tov4
```

**6. (Optional) Remove Terraform state files:**
```bash
wsl -d Ubuntu -- bash -c "cd terraform && rm -f terraform.tfstate terraform.tfstate.backup .terraform.lock.hcl && rm -rf .terraform"
```

**7. (Optional) Completely remove K3s installation:**
```bash
wsl -d Ubuntu -- /usr/local/bin/k3s-uninstall.sh
```

**8. (Optional) Remove local Docker registry:**
```bash
# Remove the registry container
wsl -d Ubuntu -- sudo docker rm -f local-registry

# Remove the registry data directory
wsl -d Ubuntu -- sudo rm -rf ~/docker-registry
```

**9. (Optional) Uninstall WSL distro:**

⚠️ **WARNING**: This permanently deletes all data in the WSL distro including files, configurations, and installed packages.

```powershell
# List all WSL distros to verify the name
wsl --list --verbose

# Unregister (delete) the distro
wsl --unregister Ubuntu

# Verify removal
wsl --list --verbose
```

**Important Notes:**
- Always run `terraform destroy` **before** deleting Kubernetes resources to ensure Azure resources are properly cleaned up
- Deleting the service principal will revoke access for any other systems using those credentials
- Unregistering the WSL distro will permanently delete all data inside it
- Check Azure Portal to verify all resources have been removed from your subscription
- Review Azure costs to ensure no lingering resources are accruing charges

### Advanced Docker Image Build Control

You can control Docker image rebuilds and specify the build version:

- **Force Docker image rebuild:**
  ```powershell
  PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
      -SkipInitialSetup `
      -PostgresAdminPassword "password" `
      -RebuildDockerImages
  ```
- **Specify build version:**
  ```powershell
  PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
      -SkipInitialSetup `
      -PostgresAdminPassword "password" `
      -RebuildDockerImages `
      -BuildVersion "2.0"
  ```
  If not specified, the default build version is `1.0`.

- The script will only rebuild Docker images if:
  - The image does not exist, or
  - You specify `-RebuildDockerImages`.

- The build version is passed to the Docker build process and used in the image tag (e.g., `spark-delta:4.0.1-Build-v2.0`).

### Debugging and Script Traceability

- The setup.ps1 script now prints the exact script and arguments it is about to run before each major step (e.g., wsl-init.sh, build-docker-images.sh, bootstrap.sh, etc.).
- This makes it easier to trace and debug the automation process. Check the log output for lines starting with `About to run:` and `Executing:` for full command details.

---
