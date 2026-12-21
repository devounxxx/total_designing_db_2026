DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'inspector') THEN
        CREATE USER inspector WITH PASSWORD 'NetoSQL2025';
    END IF;
END;
$$;

GRANT ALL PRIVILEGES ON SCHEMA ozerova_food TO inspector;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA ozerova_food TO inspector;
GRANT ALL PRIVILEGES ON ALL ROUTINES IN SCHEMA ozerova_food TO inspector;
GRANT USAGE ON SCHEMA information_schema, pg_catalog, exts TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;
