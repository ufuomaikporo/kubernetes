# jupyter_lab_config.py

# Allow running as root (needed in many container setups)
c.NotebookApp.allow_root = True

# Set the default notebook directory
c.NotebookApp.notebook_dir = '$HOME/notebooks'

# Disable launching a browser inside the container
c.NotebookApp.open_browser = False

# Set the port Jupyter Lab will listen on
c.NotebookApp.port = 8888

# Use a fixed token for access (replace with your own secret if desired)
#c.NotebookApp.token = 'my-secret-token'

# Optional: set the runtime directory to avoid permission issues
c.NotebookApp.runtime_dir = '/tmp/jupyter_runtime'

# Optional: logging settings
c.NotebookApp.log_level = 'INFO'

# Optional: allow all IPs (needed for remote access)
c.NotebookApp.ip = '0.0.0.0'
