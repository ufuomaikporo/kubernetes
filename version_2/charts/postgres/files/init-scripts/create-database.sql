-- Create the database if it doesn't exist
CREATE DATABASE spark_metastore; 

\c spark_metastore;

-- 1. Create the Group Role (No Login). Use INHERIT so users assigned to this group automatically get its powers
CREATE ROLE metastore_admin_group NOLOGIN INHERIT;

-- 2. Database Connectivity
GRANT CONNECT, TEMPORARY ON DATABASE spark_metastore TO metastore_admin_group;

-- 3. Schema Ownership. Making the group the owner ensures that objects created by members 
-- are manageable by the group as a whole.
ALTER SCHEMA public OWNER TO metastore_admin_group;
GRANT USAGE, CREATE ON SCHEMA public TO metastore_admin_group;

-- 4. Set Session Defaults for the Group
-- This ensures any user in this group can find 'DBS', 'TBLS', etc.
ALTER ROLE metastore_admin_group SET search_path TO public, pg_catalog;

-- 5. Grant Privileges on Existing Objects (Post-schematool)
-- This covers the tables already created during initialization
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO metastore_admin_group;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO metastore_admin_group;
GRANT ALL PRIVILEGES ON ALL ROUTINES IN SCHEMA public TO metastore_admin_group;

-- 6. Global Default Privileges (The "Future Objects" Fix)
-- It ensures that if 'user_A' creates a table, 'user_B' can see/update it.
ALTER DEFAULT PRIVILEGES FOR ROLE metastore_admin_group IN SCHEMA public 
    GRANT ALL ON TABLES TO metastore_admin_group;
ALTER DEFAULT PRIVILEGES FOR ROLE metastore_admin_group IN SCHEMA public 
    GRANT ALL ON SEQUENCES TO metastore_admin_group;
ALTER DEFAULT PRIVILEGES FOR ROLE metastore_admin_group IN SCHEMA public 
    GRANT ALL ON ROUTINES TO metastore_admin_group;
