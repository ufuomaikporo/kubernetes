#!/bin/bash
set -e

#------------------------------------ Install Prerequisite apps -------------------------

# Update package lists and install ca-certificates first
echo "Updating CA certificates..."
sudo apt update
sudo apt install -y ca-certificates curl gnupg lsb-release tree

# Update CA certificate store
sudo update-ca-certificates

# Remove any broken snap Docker installation
echo "Removing any existing snap Docker installation..."
sudo snap remove docker 2>/dev/null || true

# Install Docker from Docker's official repository
echo "Installing Docker from official repository..."
sudo install -m 0755 -d /etc/apt/keyrings
sudo rm -f /etc/apt/keyrings/docker.gpg
if ! curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --batch --yes --dearmor -o /etc/apt/keyrings/docker.gpg 2>/dev/null; then
    echo "SSL verification failed, retrying with --insecure flag..."
    sudo rm -f /etc/apt/keyrings/docker.gpg
    curl -fsSL --insecure https://download.docker.com/linux/ubuntu/gpg | sudo gpg --batch --yes --dearmor -o /etc/apt/keyrings/docker.gpg
fi
sudo chmod a+r /etc/apt/keyrings/docker.gpg

echo \
  "deb [arch="$(dpkg --print-architecture)" signed-by=/etc/apt/keyrings/docker.gpg trusted=yes] https://download.docker.com/linux/ubuntu \
  "$(. /etc/os-release && echo "$VERSION_CODENAME")" stable" | \
  sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

# Configure apt to not verify SSL for Docker repository (corporate environments)
echo 'Acquire::https::download.docker.com::Verify-Peer "false";' | sudo tee /etc/apt/apt.conf.d/99docker-no-check-certificate > /dev/null

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Start Docker service
sudo service docker start

# Add current user to docker group
sudo usermod -aG docker $USER

# install postgreSQL client CLI
sudo apt install -y postgresql-client

# install Azure CLI (only if not already installed)
echo "Installing Azure CLI ..."
curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash
echo "Azure CLI already installed. Skipping..."

# Install Kubernetes K3s
curl -sfL https://get.k3s.io | sh -

# Copy kubeconfig to user home directory (allows running kubectl commands without sudo)
mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown $(whoami):$(whoami) ~/.kube/config
chmod 600 ~/.kube/config

# Set it as an environment variable for the script
export KUBECONFIG=$HOME/.kube/config

# Make it a permanant environment variable for future shell sessions
echo 'export KUBECONFIG=~/.kube/config' >> ~/.bashrc

# Install Helm 3 (package manager for Kubernetes)
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Install jq for JSON parsing
sudo apt install -y jq

# Allows conversion of windows files to linux line ending
sudo apt install -y dos2unix

# install tcpdump for network packet analysis
sudo apt install -y tcpdump

# install java version 17
sudo apt install -y openjdk-17-jre-headless

# Install python, python package manager "pip", and python virtual environment
sudo apt install -y python3-full python3-pip python3-venv 

# Remove any broken snap Vault installation
sudo snap remove vault 2>/dev/null || true

# Install Vault CLI and Terraform from HashiCorp repository
echo "Installing Vault and Terraform from HashiCorp repository..."
if ! curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/hashicorp.gpg 2>/dev/null; then
    echo "SSL verification failed for HashiCorp GPG key, retrying with --insecure flag..."
    curl -fsSL --insecure https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor --yes -o /usr/share/keyrings/hashicorp.gpg
fi
echo "deb [signed-by=/usr/share/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list

sudo apt update
sudo apt install -y vault terraform

#---------------------------------------- Setup Local Docker Registry ----------------------------------------

# Check if local registry already exists and is running
if sudo docker ps -q -f name=^local-registry$ | grep -q .; then
    echo "Local Docker registry already exists and is running. Skipping setup..."
else
    echo "Setting up local Docker registry..."

    # Create registry data directory with proper permissions
    mkdir -p $HOME/docker-registry
    chmod -R 755 $HOME/docker-registry

    # Kill any process using port 5000
    if sudo fuser 5000/tcp >/dev/null 2>&1; then
        echo "Port 5000 is in use. Killing process..."
        sudo fuser -k 5000/tcp 2>/dev/null || true
        sleep 2
    fi

    # Force remove any existing local-registry container (running or stopped)
    if [ "$(sudo docker ps -a -q -f name=^local-registry$)" ]; then
        echo "Removing existing local-registry container..."
        sudo docker rm -f local-registry 2>/dev/null || true
        sleep 2
    fi

    # Create fresh registry container
    echo "Creating new local registry container..."
    sudo docker run -d -p 5000:5000 --name local-registry \
      --restart=always \
      -e REGISTRY_STORAGE_DELETE_ENABLED=true \
      -v $HOME/docker-registry:/var/lib/registry \
      registry:2
    sleep 3

    # Verify the registry is running
    if sudo docker ps | grep -q local-registry; then
        echo "Local registry is running on port 5000"
    else
        echo "WARNING: Local registry is not running"
    fi
fi

echo "Setup complete! Note: You may need to log out and back in for docker group membership to take effect."

