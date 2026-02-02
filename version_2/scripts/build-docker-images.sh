#!/bin/bash
set -e

# Accept BUILD_VERSION as first argument, or from environment, or default to 1.0
if [ -n "$1" ]; then
	BUILD_VERSION="$1"
elif [ -n "$BUILD_VERSION" ]; then
	BUILD_VERSION="$BUILD_VERSION"
else
	BUILD_VERSION="1.0"
fi

# Accept SKIP_IMAGE_REBUILD as second argument or from environment
if [ -n "$2" ]; then
	SKIP_IMAGE_REBUILD="$2"
elif [ -z "$SKIP_IMAGE_REBUILD" ]; then
	SKIP_IMAGE_REBUILD="false"
fi

# Define image name
SPARK_IMAGE="spark-delta:4.0.1-Build-v$BUILD_VERSION"

# Check if image already exists when skip is enabled
SHOULD_BUILD=true

SPARK_EXISTS=$(sudo docker images -q "localhost:5000/$SPARK_IMAGE" 2>/dev/null)

if [ "$SKIP_IMAGE_REBUILD" = "true" ]; then
    
    if [ -n "$SPARK_EXISTS" ]; then
        echo
        echo "SkipImageRebuild is enabled. An existing Docker image was found for the following."
        echo "  - localhost:5000/$SPARK_IMAGE"
        echo "Skipping docker image rebuild."
        echo
        SHOULD_BUILD=false
    else
        echo
        echo "SkipImageRebuild is enabled but an existing Docker image was not found for the following."
        echo "  Missing: localhost:5000/$SPARK_IMAGE"
        echo "Building docker image..."
        echo
    fi
fi

# Only proceed with build if SHOULD_BUILD is true
if [ "$SHOULD_BUILD" = "true" ]; then

	#------------------------------------ Copy spark files into home directory ----------------------------

	# Get the directory where this script is located
	BUILD_SCRIPT_DIR=$( cd -- "$( dirname -- "${BASH_SOURCE[0]}" )" &> /dev/null && pwd )

	# Set working directory to docker/spark (relative to the script's parent directory)
	cd "$BUILD_SCRIPT_DIR/../docker/spark"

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


	#-------------------------------------- Build Spark image with Docker --------------------------------

	cd ~/spark

	# Build the spark + delta + jupyter notebook Docker image with tag
	echo "Building Docker image: $SPARK_IMAGE"
	sudo docker build -t localhost:5000/$SPARK_IMAGE -f Dockerfile --no-cache --progress=plain .

	# Push the image to the local registry
	echo "Pushing image to local registry..."
	sudo docker push localhost:5000/$SPARK_IMAGE 
fi