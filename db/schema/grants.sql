BEGIN;
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'inspector') THEN
        CREATE ROLE inspector LOGIN PASSWORD 'NetoSQL2025';
    END IF;
END $$;
GRANT ALL PRIVILEGES ON SCHEMA ozerova_food TO inspector;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA ozerova_food TO inspector;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA ozerova_food TO inspector;
GRANT EXECUTE ON ALL ROUTINES IN SCHEMA ozerova_food TO inspector;
GRANT USAGE ON SCHEMA exts, information_schema, pg_catalog TO inspector;
GRANT EXECUTE ON FUNCTION exts.uuid_generate_v4() TO inspector;
ALTER ROLE inspector SET search_path TO ozerova_food, exts, pg_catalog;
COMMIT;
