-- Idempotent refund and supplier-return requests. A lost network response
-- must never turn a retry into a second refund or a second stock deduction.
BEGIN;

ALTER TABLE public.sale_refunds
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

ALTER TABLE public.purchase_returns
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS sale_refunds_tenant_actor_idempotency_key_uidx
  ON public.sale_refunds (tenant_id, processed_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS purchase_returns_tenant_actor_idempotency_key_uidx
  ON public.purchase_returns (tenant_id, processed_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_sale_refunds_idempotency_insert ON public.sale_refunds;
CREATE TRIGGER trg_guard_sale_refunds_idempotency_insert
  BEFORE INSERT ON public.sale_refunds
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchase_returns_idempotency_insert ON public.purchase_returns;
CREATE TRIGGER trg_guard_purchase_returns_idempotency_insert
  BEFORE INSERT ON public.purchase_returns
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_sale_refunds_idempotency_metadata ON public.sale_refunds;
CREATE TRIGGER trg_guard_sale_refunds_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.sale_refunds
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchase_returns_idempotency_metadata ON public.purchase_returns;
CREATE TRIGGER trg_guard_purchase_returns_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.purchase_returns
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.sale_refunds.idempotency_key IS
  'Client request key preventing a retry from creating a duplicate refund or restock.';
COMMENT ON COLUMN public.sale_refunds.idempotency_hash IS
  'Canonical SHA-256 request fingerprint for safe refund retries.';
COMMENT ON COLUMN public.purchase_returns.idempotency_key IS
  'Client request key preventing a retry from creating a duplicate supplier return or stock deduction.';
COMMENT ON COLUMN public.purchase_returns.idempotency_hash IS
  'Canonical SHA-256 request fingerprint for safe supplier-return retries.';

CREATE OR REPLACE FUNCTION private.sale_refund_request_hash(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'sale_id', _sale_id,
    'reason', _reason,
    'refund_method', _refund_method::text,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

CREATE OR REPLACE FUNCTION private.purchase_return_request_hash(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'purchase_id', _purchase_id,
    'reason', _reason,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.sale_refund_request_hash(uuid,uuid,text,public.payment_method,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.purchase_return_request_hash(uuid,uuid,text,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_sale_refund_idempotent(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _refund_method public.payment_method,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.sale_refunds
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_refund public.sale_refunds;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to issue a refund'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Refund idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'sales.refund') THEN
    RAISE EXCEPTION 'Missing sales.refund permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT s.branch_id INTO v_branch_id
  FROM public.sales s
  WHERE s.id = _sale_id AND s.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot refund sales in this branch' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.sale_refund_request_hash(
    _tenant_id, _sale_id, btrim(_reason), _refund_method, _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':sale-refund:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_refund
  FROM public.sale_refunds r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_refund.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Refund idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_refund;
  END IF;

  v_refund := private.create_sale_refund(
    _tenant_id, _sale_id, _reason, _refund_method, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sale_refunds', v_refund.id);
  UPDATE public.sale_refunds r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_refund.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_refund;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist refund idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_refund;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_return_idempotent(
  _tenant_id uuid,
  _purchase_id uuid,
  _reason text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchase_returns
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_branch_id uuid;
  v_request_hash text;
  v_return public.purchase_returns;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to return a purchase'
      USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Purchase-return idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'purchases.returns.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'purchases.manage')
  ) THEN
    RAISE EXCEPTION 'Missing purchase-return permission'
      USING ERRCODE = '42501';
  END IF;

  SELECT p.branch_id INTO v_branch_id
  FROM public.purchases p
  WHERE p.id = _purchase_id AND p.tenant_id = _tenant_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Purchase not found in this tenant' USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_branch_id) THEN
    RAISE EXCEPTION 'You cannot return purchases from this branch'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.purchase_return_request_hash(
    _tenant_id, _purchase_id, btrim(_reason), _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':purchase-return:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT r.* INTO v_return
  FROM public.purchase_returns r
  WHERE r.tenant_id = _tenant_id
    AND r.processed_by = v_actor_id
    AND r.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_return.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Purchase-return idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_return;
  END IF;

  v_return := private.create_purchase_return(
    _tenant_id, _purchase_id, _reason, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.purchase_returns', v_return.id);
  UPDATE public.purchase_returns r
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE r.id = v_return.id
     AND r.tenant_id = _tenant_id
     AND r.processed_by = v_actor_id
  RETURNING r.* INTO v_return;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist purchase-return idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_return;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid)
  TO authenticated;

COMMIT;
