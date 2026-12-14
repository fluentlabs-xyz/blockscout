-- Read-only inspection of the explorer database; does not change upgrade state.
BEGIN READ ONLY;

SELECT key, value
FROM constants
WHERE key = 'current_backend_version';

SELECT required.migration_name, COALESCE(actual.status, 'not started') AS status
FROM (VALUES
  ('heavy_indexes_create_internal_transactions_pkey'),
  ('fill_internal_transactions_address_ids')
) AS required(migration_name)
LEFT JOIN migrations_status AS actual USING (migration_name)
ORDER BY required.migration_name;

COMMIT;
