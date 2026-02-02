# Kubernetes Data Platform on k3s (WSL)

## Overview

This project provides two versions for deploying a local Kubernetes data platform on Windows Subsystem for Linux (WSL) with Apache Spark, Delta Lake, PostgreSQL, and JupyterLab.

### Core Components

- **Apache Spark** - Distributed computing framework with Delta Lake support
- **Delta Lake** - Data lake format with ACID transactions
- **PostgreSQL** - Hive metastore backend
- **JupyterLab** - Interactive data exploration environment
- **k3s** - Lightweight Kubernetes distribution

### Version Comparison

| Feature | Version 1 | Version 2 |
|---------|-----------|-----------|
| **Deployment Method** | Kustomize manifests | Helm charts + Terraform |
| **Complexity** | Manual, step-by-step | Automated, single-script |
| **Secrets Management** | Kubernetes Secrets | HashiCorp Vault (optional) |
| **Configuration** | Overlays (dev/prod/test) | values.yaml per chart |
| **Azure Integration** | No | Yes (optional) |
| **Setup Time** | 20-30 minutes | 10-15 minutes |
| **Best For** | Learning Kubernetes | Production-ready deployments |

---

## Quick Start Guide

### Choose Your Version

- **[Version 1](#version-1-kustomize-based-deployment)**: Manual, educational approach using Kustomize overlays
- **[Version 2](#version-2-helm--terraform-deployment)**: Automated, production-ready approach with Helm/Terraform

---

## Version 1: Kustomize-Based Deployment

**Location**: `version_1/`

A manual deployment approach using Kustomize manifests with overlays for different environments (dev/prod/test).

### Prerequisites

- Windows 10 or 11 with WSL 2 enabled
- Visual Studio Code installed
- Administrator access to your Windows machine
- At least 19 GB of available disk space
- Estimated time: 20-30 minutes

### Setup Instructions (Version 1)

### Step 1: Prepare Your Environment

1. **Navigate to Version 1 directory:**
   ```powershell
   cd version_1
   ```

2. **Open Visual Studio Code**
   - Open the `version_1` directory in the Explorer panel
   - Open a PowerShell terminal via **View > Terminal**

### Step 2: Install WSL and Ubuntu

1. **Update WSL to the latest version:**
   ```powershell
   wsl --update
   ```

2. **Check available Linux distributions:**
   ```powershell
   wsl --list --online
   ```

3. **Install Ubuntu 22.04** (or the latest available version):
   ```powershell
   wsl --install -d "Ubuntu-22.04"
   ```

   **Note:** To perform a clean restart, first unregister the distro:
   ```powershell
   wsl --unregister "Ubuntu-22.04"
   ```
   Then re-run the install command above.

### Step 3: Configure WSL User

1. When prompted, create a **root username** (e.g., `firstname_lastname`) and set a password
2. Remember your password - you'll need it in Step 5

### Step 4: Enter WSL Terminal

1. **Exit the current WSL terminal:**
   ```bash
   exit
   ```

2. **Re-enter WSL terminal** from your project directory:
   ```bash
   wsl
   ```

### Step 5: Deploy the Kubernetes Cluster

1. **Run the deployment script:**
   ```bash
   ./manifests/scripts/k3s/deploy-local-k3s.sh
   ```
   - Enter your WSL root user password when prompted
   - Let the deployment complete (this may take several minutes)

2. **Run the Windows port-forwarding script (PowerShell as Administrator):**

   ```powershell
   Set-Location "C:/path-to-folder/kubernetes"
   powershell.exe -ExecutionPolicy Bypass -File ".\manifests\scripts\k3s\network\wsl-port-fowards.ps1"
   ```
   - Open a new PowerShell terminal on Windows and select **Run as administrator** before executing the commands above

3. **Back in the WSL terminal, verify pod deployment:**
   ```bash
   export KUBECONFIG=$HOME/.kube/config
   cd manifests
   kubectl get pod -n data-platform-dev
   ```
   - Confirm that `postgres` and `spark-notebook` pods are in `Running` state

### Step 6: Access Jupyter Notebook

1. **Retrieve the Jupyter access token:**
   ```bash
   kubectl logs sts/spark-notebook -n data-platform-dev -c spark-notebook
   ```

2. **Find the notebook URL** that looks like:
   ```
   http://127.0.0.1:8888/lab?token=3801a8fcd588cb4431e33325532d9a999b147b8ad4363acd
   ```

3. **Copy the full URL and paste it into your web browser**

### Step 7: Test the Deployment

1. **Open a new Jupyter notebook cell and run (remove indentation after copying):**

   ```python
   import os
   from pyspark.sql import SparkSession
   from delta.tables import DeltaTable

   # Build the SparkSession with Kubernetes and Hive configurations
   spark = SparkSession.builder \
       .appName("spark-notebook-interactive") \
       .config("spark.driver.host", os.environ.get("POD_IP")) \
       .config("spark.hadoop.javax.jdo.option.ConnectionUserName", os.environ.get('HIVE_METASTORE_DB_USER')) \
       .config("spark.hadoop.javax.jdo.option.ConnectionPassword", os.environ.get('HIVE_METASTORE_DB_PASSWORD')) \
       .enableHiveSupport() \
       .getOrCreate()

   # Create a bronze schema
   spark.sql("CREATE SCHEMA IF NOT EXISTS bronze")

   # Create sample data
   data = [(1, "A"), (2, "B")]
   df = spark.createDataFrame(data, ["id", "value"])

   # Write as a managed Delta table
   df.write.format("delta").mode("overwrite").saveAsTable("bronze.test_table")

   # Verify the data
   spark.table("bronze.test_table").show()
   ```

2. **Expected output:** A table with columns `id` and `value` containing your sample data

---

## Troubleshooting

### Common Issues

- **Pods not starting?**
  - Check pod logs: `kubectl describe pod <pod-name> -n data-platform-dev`
  - Check events: `kubectl get events -n data-platform-dev`

- **WSL issues?**
  - Restart WSL: `wsl --terminate Ubuntu-22.04` then `wsl`
  - If WSL is unresponsive, restart via PowerShell: `wsl --shutdown`

- **Jupyter connection refused?**
  - Ensure port 8888 is not in use on your Windows machine
  - Check pod logs for startup errors

- **kubectl command not found?**
  - Ensure you're in the WSL terminal, not PowerShell
  - Check that kubeconfig is set: `echo $KUBECONFIG`

- **Permission denied errors?**
  - Check WSL user permissions: `whoami`
  - Ensure you're using the correct WSL user credentials

---

## Version 2: Helm + Terraform Deployment

**Location**: `version_2/`

An automated, production-ready deployment using Helm charts with optional Terraform/Azure integration and HashiCorp Vault for secrets management.

### Prerequisites

- Windows 10/11 with WSL 2 enabled
- PowerShell 7+
- Azure subscription (optional, for Terraform deployment)
- Estimated time: 10-15 minutes

### Quick Start (Version 2)

**Complete Platform Deployment**

Navigate to the version_2 directory and run the setup script:

```powershell
cd version_2

# First-time deployment (automatically sets up WSL if needed)
PowerShell -ExecutionPolicy Bypass -File .\setup.ps1 `
    -PostgresAdminUsername "postgres" `
    -PostgresAdminPassword "password" `
    -PostgresAdminDbName "postgres"
```

**Note:** If Ubuntu is not installed, the script will launch WSL Ubuntu installation interactively. You'll be prompted to create a Unix username and password. After setup, type `exit` to return to PowerShell and continue installation.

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

### What the Script Does (Version 2)

1. **Auto-detects** if WSL Ubuntu distro exists; launches interactive installation if needed
2. Runs initial WSL setup (installs K3s, kubectl, helm, terraform, Docker, local registry, Azure CLI)
3. Checks for existing Docker images and skips rebuild if specified
4. Builds and pushes Spark Docker images to local registry
5. Deploys Postgres and Spark via Helm charts
6. Queries Kubernetes for NodePort services and exports configuration
7. Configures Windows-to-WSL port-forwarding for external access

**Parameters:**
- `-PostgresAdminUsername` (Required): Postgres admin username
- `-PostgresAdminPassword` (Required): Postgres admin password
- `-PostgresAdminDbName` (Required): Postgres admin database name
- `-MetastoreDbName` (Optional): Hive Metastore database name (default: "spark_metastore")
- `-DistroName` (Optional): WSL distribution name (default: "Ubuntu")
- `-BuildVersion` (Optional): Docker image build version tag (default: "1.0")
- `-SkipInitialSetup` (Optional): Skip WSL initialization (assumes K3s already installed)
- `-SkipImageRebuild` (Optional): Skip Docker image rebuild if images exist

### Access Services (Version 2)

After deployment:
- **JupyterLab**: http://localhost:8888 (token: `jupyter`)
- **Postgres**: localhost:5432 (user: postgres, password: as configured)

Port forwarding is automatically configured based on NodePort services.

### Post-Installation Verification (Version 2)

**1. Check Pod Status**

```bash
kubectl get pods -n data-platform-dev
```

Expected output:
```
NAME                READY   STATUS    RESTARTS   AGE
postgres-0          2/2     Running   0          5m
spark-notebook-0    2/2     Running   0          3m
```

**2. Get Jupyter Notebook URL**

```bash
kubectl logs -n data-platform-dev spark-notebook-0 -c spark-notebook | grep "127.0.0.1:8888"
```

Access at: http://localhost:8888/lab?token=jupyter

**3. Create Sample Delta Table**

In JupyterLab, run:

```python
import os
from pyspark.sql import SparkSession
from delta.tables import DeltaTable

# Build SparkSession
spark = SparkSession.builder \
    .appName("spark-notebook-interactive") \
    .config("spark.driver.host", os.environ.get("POD_IP")) \
    .config("spark.hadoop.javax.jdo.option.ConnectionUserName", os.environ.get('HIVE_METASTORE_DB_USER')) \
    .config("spark.hadoop.javax.jdo.option.ConnectionPassword", os.environ.get('HIVE_METASTORE_DB_PASSWORD')) \
    .enableHiveSupport() \
    .getOrCreate()

# Create schema and sample data
spark.sql("CREATE SCHEMA IF NOT EXISTS bronze")
data = [(1, "A"), (2, "B")]
df = spark.createDataFrame(data, ["id", "value"])

# Write as managed Delta table
df.write.format("delta").mode("overwrite").saveAsTable("bronze.managed_table")

# Verify
spark.table("bronze.managed_table").show()
```

### Cleanup (Version 2)

Use the automated cleanup script with different levels:

```powershell
cd version_2

# Preview what would be deleted (dry run)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Full -WhatIf

# Minimal: Delete resources except PVCs (preserves data)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Minimal

# Standard: Delete all namespaces + remove port-forwards (default)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Standard

# Complete: + Uninstall K3s + remove local docker registry
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Complete

# Full: + Unregister WSL distro (DELETES ALL DATA!)
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Full

# With Azure resource destruction
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Standard -DestroyAzureResources

# Force mode - skip confirmation prompts
PowerShell -ExecutionPolicy Bypass -File .\cleanup.ps1 -CleanupLevel Complete -Force
```

**Cleanup Levels:**
- **Minimal**: Deletes resources in app namespace (except PVCs) - preserves data
- **Standard**: Removes Terraform state + deletes namespaces + removes port-forwarding
- **Complete**: Standard + Uninstalls K3s + removes Docker registry
- **Full**: Complete + Unregisters WSL distro (⚠️ **permanently deletes all data**)

---

## Common Troubleshooting (Both Versions)

### Pod Issues

```bash
# Check pod status
kubectl get pods -n data-platform-dev

# Describe pod for detailed info
kubectl describe pod <pod-name> -n data-platform-dev

# View pod logs
kubectl logs <pod-name> -n data-platform-dev

# Check events
kubectl get events -n data-platform-dev
```

### WSL Issues

```bash
# Restart WSL
wsl --terminate Ubuntu-22.04
wsl

# If unresponsive
wsl --shutdown
```

### Port Forwarding Issues

**Version 1:**
```bash
# Check port forwards in WSL
ps aux | grep kubectl | grep port-forward
```

**Version 2:**
```powershell
# Check Windows netsh rules (PowerShell as Administrator)
netsh interface portproxy show v4tov4

# Check firewall rules
Get-NetFirewallRule -DisplayName "Jupyter*"
```

### Jupyter Connection Issues

- Ensure port 8888 is not in use on your Windows machine
- Check pod logs: `kubectl logs spark-notebook-0 -n data-platform-dev -c spark-notebook`
- Verify port forwarding is active

### kubectl Command Not Found

```bash
# Ensure KUBECONFIG is set
echo $KUBECONFIG

# Should output: /home/your-username/.kube/config
# If not set:
export KUBECONFIG=$HOME/.kube/config
```

---

## Architecture Comparison

### Version 1 Architecture

```
WSL (Ubuntu) 
├── k3s cluster
│   ├── data-platform-dev namespace
│   │   ├── postgres statefulset
│   │   └── spark-notebook statefulset
│   └── Kustomize overlays (dev/prod/test)
└── Port forwarding (kubectl port-forward)
```

**Key Features:**
- Declarative manifests with Kustomize
- Environment-specific overlays
- Direct kubectl port-forward
- Kubernetes Secrets for credentials

### Version 2 Architecture

```
WSL (Ubuntu)
├── k3s cluster
│   ├── data-platform-dev namespace
│   │   ├── postgres (Helm chart)
│   │   └── spark (Helm chart)
│   ├── vault-dev namespace (optional)
│   └── Local Docker registry (localhost:5000)
├── Terraform state
└── Windows netsh port forwarding
```

**Key Features:**
- Helm charts for templating
- Terraform for infrastructure (optional)
- HashiCorp Vault for secrets (optional)
- Automated setup and teardown
- Windows-native port forwarding

---

## Additional Resources

### Version 1 Resources

- **Manifests**: `version_1/manifests/`
- **Base configurations**: `version_1/manifests/base/`
- **Environment overlays**: `version_1/manifests/overlays/`
- **Scripts**: `version_1/manifests/scripts/k3s/`
- **Docker builds**: `version_1/docker/`

### Version 2 Resources

- **Helm charts**: `version_2/charts/`
- **Terraform modules**: `version_2/terraform/`
- **Setup script**: `version_2/setup.ps1`
- **Cleanup script**: `version_2/cleanup.ps1`
- **Docker builds**: `version_2/docker/`
- **Bootstrap scripts**: `version_2/scripts/`

### Documentation

- **Full Version 2 README**: [version_2/README.md](version_2/README.md)
- **Kubernetes Documentation**: https://kubernetes.io/docs/
- **Helm Documentation**: https://helm.sh/docs/
- **Terraform Documentation**: https://www.terraform.io/docs/

---

## Contributing

When making changes:
1. Test both versions independently
2. Update relevant README files
3. Ensure backward compatibility where possible
4. Document breaking changes clearly

---

## License

This project is for internal use and educational purposes.

---

## Support

For issues or questions:
1. Check the troubleshooting sections above
2. Review pod logs and events
3. Consult version-specific documentation
4. Verify prerequisites are met

**Last Updated**: February 2026
