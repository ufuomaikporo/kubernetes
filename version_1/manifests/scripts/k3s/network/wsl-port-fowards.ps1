$WSL_IP = (wsl -d Ubuntu-22.04 hostname -I).Split(" ")[0]

# Set up port forwarding from Windows to WSL2 for PostgreSQL and Jupyter Notebook
#netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=5432 connectaddress=$WSL_IP  connectport=31500
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=5432 connectaddress=$WSL_IP  connectport=31500
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=8888 connectaddress=$WSL_IP  connectport=31504

# check result of portproxy change
netsh interface portproxy show v4tov4

# Create firewall rules to allow inbound traffic on the port being used for Jupyter Notebook
# Check if a rule with the display name already exists
if (-not (Get-NetFirewallRule -DisplayName "Jupyter Notebook" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "Jupyter Notebook" `
                        -Direction Inbound `
                        -Protocol TCP `
                        -LocalPort 8888 `
                        -Action Allow
} else {
    Write-Output "Firewall rule 'Jupyter Notebook' already exists. Skipping creation."
}

if (-not (Get-NetFirewallRule -DisplayName "PostgreSQL" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "PostgreSQL" `
                        -Direction Inbound `
                        -Protocol TCP `
                        -LocalPort 5433 `
                        -Action Allow
} else {
    Write-Output "Firewall rule 'PostgreSQL' already exists. Skipping creation."
}