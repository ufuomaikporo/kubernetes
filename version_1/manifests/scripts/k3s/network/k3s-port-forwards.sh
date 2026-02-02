#!/bin/bash

# -----------------------------
# Global K3s Port-Forwards Script
# -----------------------------

set -e

NAMESPACE="data-platform-dev"
LOG_DIR="/var/log/k3s-port-forwards"

# Ensure log directory exists and is writable
sudo mkdir -p "$LOG_DIR"
sudo chmod 777 "$LOG_DIR"

# -----------------------------
# Functions
# -----------------------------

# # Wait for a Deployment or StatefulSet to exist and be ready
# wait_for_workload() {
#   local type=$1   # "deploy" or "sts"
#   local name=$2

#   echo "$(date) - Checking if $type $name exists..."

#   # Wait until resource exists
#   until kubectl get "$type" "$name" -n "$NAMESPACE" &>/dev/null; do
#     echo "$(date) - $type $name not found yet. Sleeping 5s..."
#     sleep 5
#   done

#   # Wait until resource is ready
#   echo "$(date) - Waiting for $type $name to be ready..."
#   if [ "$type" == "deploy" ]; then
#     kubectl rollout status deploy/"$name" -n "$NAMESPACE"
#   else
#     kubectl rollout status statefulset/"$name" -n "$NAMESPACE"
#   fi

#   echo "$(date) - $type $name is ready."
# }

# Port-forward a Service in background with logging
forward_svc() {
  local svc=$1
  local ports=$2
  local log_file="$LOG_DIR/${svc}-port-forward.log"

  echo "$(date) - Starting port-forward for Service $svc ($ports)..." | tee -a "$log_file"

  nohup kubectl port-forward -n "$NAMESPACE" svc/"$svc" $ports --address 0.0.0.0 \
    >> "$log_file" 2>&1 &

  local pid=$!
  echo "$(date) - Port-forward PID for service $svc: $pid" >> "$log_file"

  sleep 3

  if ps -p $pid > /dev/null; then
    echo "$(date) - Port-forward for service $svc is running." >> "$log_file"
  else
    echo "$(date) - ERROR: Port-forward for service $svc failed!" >> "$log_file"
  fi
}

# -----------------------------
# Wait for workloads
# -----------------------------
# wait_for_workload "sts" "postgres"
# wait_for_workload "sts" "spark-master"
# wait_for_workload "deploy" "spark-worker"
# wait_for_workload "deploy" "jupyter-notebook"

# -----------------------------
# Start port-forwards
# -----------------------------
forward_svc "postgres-svc" "5432:5432"
forward_svc "spark-notebook-svc" "8888:8888"
# forward_svc "spark-master-svc" "7077:7077 8080:8080"
# forward_svc "spark-worker-svc" "8081:8081"

echo "$(date) - All port-forwards started. Logs: $LOG_DIR/*-port-forward.log"

# Logs are in the following location ----> ls /var/log/k3s-port-forwards/

# Keep script running so systemd considers it alive
wait
