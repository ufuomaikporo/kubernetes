# Use latest official PostgreSQL
FROM postgres:latest

# Copy overlay configs
COPY conf/postgresql.conf /etc/postgresql/conf.d/postgresql.conf
COPY conf/pg_hba.conf /etc/postgresql/conf.d/pg_hba.conf

# Optional: initialization scripts
COPY init-scripts/ /docker-entrypoint-initdb.d/

# Optional: custom extensions
# COPY extensions/ /usr/share/postgresql/extension/

# Ensure correct permissions
RUN chmod 644 /etc/postgresql/conf.d/*.conf

# Use official entrypoint
ENTRYPOINT ["docker-entrypoint.sh"]

# Default command
CMD ["postgres", "-c", "config_file=/etc/postgresql/conf.d/postgresql.conf"]
