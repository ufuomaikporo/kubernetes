#
# Licensed to the Apache Software Foundation (ASF) under one or more
# contributor license agreements.  See the NOTICE file distributed with
# this work for additional information regarding copyright ownership.
# The ASF licenses this file to You under the Apache License, Version 2.0
# (the "License"); you may not use this file except in compliance with
# the License.  You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
#
ARG java_image_tag=21

FROM azul/zulu-openjdk:${java_image_tag}
LABEL org.opencontainers.image.authors="Apache Spark project <dev@spark.apache.org>"
LABEL org.opencontainers.image.licenses="Apache-2.0"
LABEL org.opencontainers.image.ref.name="Apache Spark Scala/Java Image"
LABEL org.opencontainers.image.version="2026.1"

# --- USER CONFIGURATION ---
# Standard Spark UID used in official images
ARG spark_uid=185
ARG spark_user=sparkuser

# Before building the docker image, first build and make a Spark distribution following
# the instructions in https://spark.apache.org/docs/latest/building-spark.html.
# If this docker file is being used in the context of building your images from a Spark
# distribution, the docker build command should be invoked from the top level directory
# of the Spark distribution. E.g.:
# docker build -t spark:latest -f kubernetes/dockerfiles/spark/Dockerfile .

# Set USER and HOME globally so they are available to all subsequent layers
ENV USER=${spark_user}
ENV HOME=/home/${USER}
# --------------------------

# 1. Install OS Dependencies
RUN apt-get update && \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    bash tini libc6 libpam-modules krb5-user libnss3 procps jq curl \
    net-tools logrotate libssl-dev python3 python3-pip python3-venv postgresql-common curl ca-certificates && \
    rm -rf /var/lib/apt/lists/* && \
    rm /bin/sh && \
    ln -sv /bin/bash /bin/sh

# Install PostgreSQL Client 18
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    ca-certificates \
    postgresql-common \
    gnupg \
    lsb-release && \
    # Automate repo setup
    /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y && \
    apt-get update && \
    apt-get install -y postgresql-client-18 && \
    # Clean up to keep image small
    rm -rf /var/lib/apt/lists/*

# 2. Setup Spark User and Directories
# Uses the variables defined above to create the user and home directory
RUN groupadd -g 0 -o root_group || true && \
    useradd -u ${spark_uid} -g 0 -m -d ${HOME} -s /bin/bash ${USER} && \
    mkdir -p /opt/spark/logs /opt/spark/work-dir /tmp/jupyter_runtime && \
    chmod g+rw /etc/passwd && \
    chown -R ${spark_uid}:0 /opt/spark /tmp/jupyter_runtime 

# 3. Optimized Python Dependency Installation
ENV VIRTUAL_ENV=/opt/venv
RUN python3 -m venv $VIRTUAL_ENV
ENV PATH="$VIRTUAL_ENV/bin:$PATH"
RUN pip install --no-cache-dir notebook jupyterlab ipykernel pyspark \
    delta-spark sparksql-magic pandas numpy
RUN chmod g+rw /opt/venv && \
    chown -R ${spark_uid}:0 /opt/venv

# 4. Copy Spark Distribution
WORKDIR /opt/spark
COPY --chown=${spark_uid}:0 . /opt/spark

# Move the hive folder out of the spark folder
RUN mv hive /opt/hive

# 5. Setup Entrypoints and Permissions
COPY --chown=${spark_uid}:0 kubernetes/dockerfiles/spark/entrypoint.sh /opt/spark/work-dir
COPY --chown=${spark_uid}:0 kubernetes/dockerfiles/spark/decom.sh /opt/spark/work-dir
RUN chmod a+x /opt/spark/work-dir/decom.sh /opt/spark/work-dir/entrypoint.sh

RUN if [ -d "/opt/spark/examples/jars" ]; then \
    ln -s $(basename /opt/spark/examples/jars/spark-examples_*.jar) /opt/spark/examples/jars/spark-examples.jar; \
    fi

# 6. Final Environment Configuration
ENV SPARK_HOME=/opt/spark \
    HADOOP_HOME=/opt/spark \
    PYSPARK_PYTHON=$VIRTUAL_ENV/bin/python3 \
    PYSPARK_DRIVER_PYTHON=$VIRTUAL_ENV/bin/python3 \
    JUPYTER_RUNTIME_DIR=/tmp/jupyter_runtime 
    
ENV SPARK_CONF_DIR=$SPARK_HOME/conf \
    JUPYTER_CONFIG_DIR=$SPARK_HOME/conf \
    HADOOP_CONF_DIR=HADOOP_HOME/conf

# Set working directory to the user's Spark work dir
WORKDIR /opt/spark/work-dir

# Use Tini as the init process
ENTRYPOINT [ "/usr/bin/tini", "--", "/opt/spark/work-dir/entrypoint.sh" ]

# Switch to the UID (best practice for K8s)
USER ${spark_uid}