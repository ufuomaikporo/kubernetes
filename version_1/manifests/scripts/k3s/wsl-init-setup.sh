#!/bin/bash
set -e

#------------------------------------ Install Prerequisite apps -------------------------

# install tree command for directory structure visualization
sudo apt update
sudo apt install tree -y

# Ensure your local Certificate Authority (CA) bundle is up to date 
sudo apt update && sudo apt install --reinstall ca-certificates

# install Docker
sudo snap install docker

# install postgreSQL client CLI
sudo apt install -y postgresql-client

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

# Install using Helm
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

# Install Vault CLI
sudo snap install vault

# Install jq for JSON parsing
sudo apt install -y jq

# allows conversion of windows files to linux line ending
sudo apt install dos2unix

# install java version 17
sudo apt install -y openjdk-17-jre-headless

# Install python, python package manager "pip", and python virtual environment
sudo apt install -y python3-full python3-pip python3-venv 

#---------------------------------------- Setup Local Docker Registry ----------------------------------------

# Setup a local docker registry
if [ ! "$(sudo docker ps -a -q -f name=^local-registry$)" ]; then
    sudo docker run -d -p 5000:5000 --name local-registry \
      --restart=always \
      -e REGISTRY_STORAGE_DELETE_ENABLED=true \
      -v /home/ufuoma/docker-registry:/var/lib/registry \
      registry:2
else
    echo "Container 'local-registry' already exists. Skipping..."
fi

# Verify the registry is running
sudo docker ps | grep local-registry

# List docker images in registry (should be none at this point since no images have been pushed yet)
sudo docker images

#--------------------------- Setup WSL Virtual environment ----------------------------

# Install pyspark and delta-spark
# sudo pip install pyspark==4.0.1 delta-spark=4.0.1



# # Create function that allows activation of virtual environment with "venv myvenv". Add this to bash config file
# cat << 'EOF' >> ~/.bashrc
# # Function to activate a virtual environment
# venv() {
#     local name="$1"

#     if [ -z "$name" ]; then
#         echo "Usage: venv <name>"
#         return 1
#     fi

#     # Check project-local venv first
#     if [ -f "./$name/bin/activate" ]; then
#         source "./$name/bin/activate"
#         echo "Activated local venv ./$name"
#         return 0
#     fi

#     # Check ~/venvs directory
#     if [ -f "$HOME/venvs/$name/bin/activate" ]; then
#         source "$HOME/venvs/$name/bin/activate"
#         echo "Activated venv ~/venvs/$name"
#         return 0
#     fi

#     echo "Virtual environment '$name' not found in ./ or ~/venvs"
#     return 1
# }
# EOF

# # Reload bash config
# source ~/.bashrc

# # Create a virtual environment called myvenv
# python3 -m venv ~/venvs/myvenv

# # # Activate the virtual environment (use "deactivate" to exit virtual environment)
# #source ~/venvs/myenv/bin/activate
# # OR
# venv myvenv # If you've added the function from earlier into yoyr bash config 

# # install jupyter notebook, jupyterLab, ipykernel (allows VS Code to use this Python environment as a kernel),
# # Pyspark (python API for Apache Spark) and delta-spark (Python library for Delta Lake that allows you to read and write delta tabled from pyspark)
# pip install notebook ipykernel jupyterlab 

# # Add the venv as a Jupyter kernel
# python -m ipykernel install --user --name=myvenv --display-name "Python (mysparkvenv)"


: <<'END_COMMENT'

# Open VSCode in WSL. Install WSL extension in VS code (You may need to install vscode in wsl as well using "sudo apt install code")
code .

# # Install the following Extensions in VSCode
#  1) Python (From Microsoft)
#  2) Jupyter extension
#  3) Press Ctrl+Shift+P to open the command palette then type "Jupyter: Select Interpreter to Start Jupyter Server"

# # Get the Jupyter notebook URL with token with the following commands
# kubectl get pods -n data-platform-dev
# kubectl logs -n data-platform-dev jupyter-notebook-7958556755-x9wtn

# - You can now create a file with a .ipynb file extension to start using Jupyter notebook in VSCode
# - Or copy the generated url and token into your web browser and use Jupyter notebook in the browser

END_COMMENT