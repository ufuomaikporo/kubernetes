$WSL_IP = (wsl hostname -I).Split(" ")[0]

# Set up port forwarding from Windows to WSL2 for PostgreSQL and Jupyter Notebook
#netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=5432 connectaddress=$WSL_IP  connectport=31500
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=5432 connectaddress=$WSL_IP  connectport=31500
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=8888 connectaddress=$WSL_IP  connectport=31504
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=30777 connectaddress=$WSL_IP  connectport=30777
netsh interface portproxy add v4tov4 listenaddress=0.0.0.0 listenport=30779 connectaddress=$WSL_IP  connectport=30779

# check result of portproxy change
netsh interface portproxy show v4tov4
