#!/bin/bash
set -e

#------------------------------------ Copy spark files into home directory ----------------------------

# Set working directory to docker/spark
cd "../docker/spark"

# Set spark and hive versions
SPARK_VERSION="4.0.1"
HIVE_VERSION="2.3.10"

mkdir -p ~/spark/hive

# Extract spark and hive tarballs into local spark directory in wsl
tar -xzf ./tarballs/spark/${SPARK_VERSION}/spark-${SPARK_VERSION}-bin-hadoop3.tgz -C ~/spark --strip-components=1 
tar -xzf ./tarballs/hive/${HIVE_VERSION}/apache-hive-${HIVE_VERSION}-bin.tar.gz -C ~/spark/hive --strip-components=1 

# Copy required jars into local spark directory in wsl
cp -r ./jars/delta-lake/*.jar ~/spark/jars/
cp -r ./jars/hive/*.jar ~/spark/hive/lib
cp -r ./jars/postgres/*.jar ~/spark/jars/
cp -r ./jars/postgres/*.jar ~/spark/hive/lib

# Move old postgresql jar to old folder
mkdir -p ~/spark/hive/lib/old/
mv ~/spark/hive/lib/postgresql-9.4.1208.jre7.jar ~/spark/hive/lib/old/

# Copy Dockerfile to local spark directory in wsl
cp Dockerfile ~/spark

#------------------------------------------- Build Docker image --------------------------------

cd ~/spark 

BUILD_VERSION="1.0"

SPARK_IMAGE="spark-delta:4.0.1-Build-v$BUILD_VERSION"
POSTGRES_IMAGE="postgres:18.1-Build-v$BUILD_VERSION"

# Build the spark + delta + jupyter notebook Docker image with tag
sudo docker build -t localhost:5000/$SPARK_IMAGE -f Dockerfile --no-cache --progress=plain .

# Push the image to the local registry
sudo docker push localhost:5000/$SPARK_IMAGE 
