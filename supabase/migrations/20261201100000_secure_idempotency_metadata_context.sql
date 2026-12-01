-- A client can set arbitrary custom GUCs; never use a GUC as an authorization capability.
BEGIN;
CREATE TABLE IF NOT EXISTS private.idempotency_write_contexts (
  transaction_id bigint NOT NULL,
  backend_pid integer NOT NULL,
  actor_id uuid NOT NULL,
  table_name text NOT NULL,
  row_id uuid NOT NULL,
  PRIMARY KEY (transaction_id, backend_pid, table_name, row_id)
);
REVOKE ALL ON TABLE private.idempotency_write_contexts FROM PUBLIC, anon, authenticated, service_role;
COMMENT ON TABLE private.idempotency_write_contexts IS
  'One-time transaction-local capabilities consumed by idempotency metadata triggers; no API role can read or write this table.';
CREATE OR REPLACE FUNCTION private.guard_idempotency_metadata_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.idempotency_key IS NULL AND NEW.idempotency_hash IS NULL THEN
      RETURN NEW;
    END IF;
    RAISE EXCEPTION 'Authenticated clients cannot set idempotency metadata during insert'
      USING ERRCODE = '42501';
  END IF;
  IF NEW.idempotency_key IS NOT DISTINCT FROM OLD.idempotency_key
     AND NEW.idempotency_hash IS NOT DISTINCT FROM OLD.idempotency_hash THEN
    RETURN NEW;
  END IF;
  IF OLD.idempotency_key IS NOT NULL
     OR NEW.idempotency_key IS NULL
     OR NEW.idempotency_hash IS NULL THEN
    RAISE EXCEPTION 'Idempotency metadata can only be initialized once'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.idempotency_write_contexts c
    WHERE c.transaction_id = txid_current()
      AND c.backend_pid = pg_backend_pid()
      AND c.actor_id = auth.uid()
      AND c.table_name = TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME
      AND c.row_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Idempotency metadata can only be initialized by a trusted transaction wrapper'
      USING ERRCODE = '42501';
  END IF;
  DELETE FROM private.idempotency_write_contexts c
  WHERE c.transaction_id = txid_current()
    AND c.backend_pid = pg_backend_pid()
    AND c.actor_id = auth.uid()
    AND c.table_name = TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME
    AND c.row_id = NEW.id;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION private.guard_idempotency_metadata_update() FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
