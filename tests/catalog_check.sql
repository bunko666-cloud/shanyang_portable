-- Catalog parity: signatures, defaults, volatility, parallel safety, strictness, language; dependency check.
\pset pager off
BEGIN;
SET LOCAL statement_timeout = '30s';
SET LOCAL temp_file_limit = '64MB';
WITH f AS (
  SELECT n.nspname, p.proname, pg_get_function_identity_arguments(p.oid) AS args,
         pg_get_function_arguments(p.oid) AS args_defaults,
         pg_get_function_result(p.oid) AS result,
         p.provolatile, p.proparallel, p.proisstrict, l.lanname
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace JOIN pg_language l ON l.oid = p.prolang
  WHERE n.nspname = ANY (string_to_array(:'schemas', ',')) AND p.proname LIKE 'shanyang\_%'
)
SELECT nspname, count(*) AS public_functions,
       count(*) FILTER (WHERE provolatile = 'i') AS immutable,
       count(*) FILTER (WHERE proparallel = 's') AS parallel_safe,
       count(*) FILTER (WHERE proisstrict) AS strict_functions,
       string_agg(DISTINCT lanname, ',') AS languages
FROM f GROUP BY nspname ORDER BY nspname;

\echo === signature/default/attribute differences vs Rust (public)
WITH f AS (
  SELECT n.nspname, p.proname, pg_get_function_arguments(p.oid) AS args_defaults,
         pg_get_function_result(p.oid) AS result, p.provolatile, p.proparallel, p.proisstrict
  FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
  WHERE n.nspname = ANY (string_to_array(:'schemas', ',')) AND p.proname LIKE 'shanyang\_%'
)
SELECT s.nspname, r.proname, r.args_defaults AS rust_args, s.args_defaults AS portable_args
FROM f r JOIN f s ON s.proname = r.proname AND s.nspname <> 'public'
WHERE r.nspname = 'public'
  AND (r.args_defaults, r.result, r.provolatile, r.proparallel, r.proisstrict)
      IS DISTINCT FROM (s.args_defaults, s.result, s.provolatile, s.proparallel, s.proisstrict)
ORDER BY 1, 2;

\echo === full catalog listing
SELECT n.nspname, p.proname, pg_get_function_arguments(p.oid) AS args, pg_get_function_result(p.oid) AS returns,
       p.provolatile, p.proparallel, p.proisstrict, l.lanname
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace JOIN pg_language l ON l.oid = p.prolang
WHERE n.nspname = ANY (string_to_array(:'schemas', ',')) AND p.proname LIKE 'shanyang\_%'
ORDER BY n.nspname, p.proname;

\echo === extensions installed in this database (pgcrypto dependency check)
SELECT extname, extversion FROM pg_extension ORDER BY extname;
\echo === objects the portable functions depend on outside their own schema (should be pg_catalog only)
SELECT DISTINCT dn.nspname AS depends_on_schema, dp.proname
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
JOIN pg_depend d ON d.objid = p.oid AND d.classid = 'pg_proc'::regclass
JOIN pg_proc dp ON d.refobjid = dp.oid AND d.refclassid = 'pg_proc'::regclass
JOIN pg_namespace dn ON dn.oid = dp.pronamespace
WHERE n.nspname = ANY (string_to_array(:'schemas', ',')) AND n.nspname <> 'public' AND dn.nspname <> n.nspname
ORDER BY 1, 2;
ROLLBACK;
