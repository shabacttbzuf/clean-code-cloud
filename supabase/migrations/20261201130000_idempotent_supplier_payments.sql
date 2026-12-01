-- Idempotent supplier-payment ledger writes; a retry must not duplicate a
-- payable settlement or its audit entry after a lost network response.
BEGIN;

ALTER TABLE public.supplier_payments
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS supplier_payments_tenant_actor_idempotency_key_uidx
  ON public.supplier_payments (tenant_id, created_by, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_supplier_payments_idempotency_insert ON public.supplier_payments;
CREATE TRIGGER trg_guard_supplier_payments_idempotency_insert
  BEFORE INSERT ON public.supplier_payments
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_supplier_payments_idempotency_metadata ON public.supplier_payments;
CREATE TRIGGER trg_guard_supplier_payments_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.supplier_payments
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.supplier_payments.idempotency_key IS
  'Client request key preventing duplicate supplier payments after a lost response.';
COMMENT ON COLUMN public.supplier_payments.idempotency_hash IS
  'SHA-256 request fingerprint for safe supplier-payment retries.';

CREATE OR REPLACE FUNCTION private.supplier_payment_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _actor_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'supplier_id', _supplier_id,
    'actor_id', _actor_id,
    'amount', _amount,
    'payment_method', _payment_method,
    'cash_session_id', _cash_session_id,
    'reference', NULLIF(pg_catalog.btrim(_reference), ''),
    'notes', NULLIF(pg_catalog.btrim(_notes), '')
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.supplier_payment_request_hash(uuid,uuid,uuid,uuid,numeric,text,uuid,text,text)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_supplier_payment_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _supplier_id uuid,
  _amount numeric,
  _payment_method text,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.supplier_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_payment public.supplier_payments;
  v_supplier public.suppliers%ROWTYPE;
  v_session public.cash_sessions%ROWTYPE;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '28000';
  END IF;
  IF _idempotency_key IS NULL OR _tenant_id IS NULL OR _branch_id IS NULL
     OR _supplier_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _payment_method IS NULL
     OR _payment_method NOT IN ('cash', 'card', 'transfer', 'cheque', 'other')
     OR (_payment_method = 'cash' AND _cash_session_id IS NULL)
     OR (_payment_method <> 'cash' AND _cash_session_id IS NOT NULL) THEN
    RAISE EXCEPTION 'Invalid supplier payment details'
      USING ERRCODE = '22023';
  END IF;

  IF NOT (
    public.is_super_owner(v_actor_id)
    OR public.has_permission(v_actor_id, _tenant_id, 'suppliers.manage')
  ) THEN
    RAISE EXCEPTION 'Missing suppliers.manage permission'
      USING ERRCODE = '42501';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Supplier payment branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Supplier payment branch does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;
  v_request_hash := private.supplier_payment_request_hash(
    _tenant_id, _branch_id, _supplier_id, v_actor_id, _amount,
    _payment_method, _cash_session_id, _reference, _notes
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':supplier-payment:' || v_actor_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT p.* INTO v_payment
  FROM public.supplier_payments p
  WHERE p.tenant_id = _tenant_id
    AND p.created_by = v_actor_id
    AND p.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_payment.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Supplier payment idempotency key was reused with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_payment;
  END IF;

  SELECT * INTO v_supplier
  FROM public.suppliers s
  WHERE s.id = _supplier_id AND s.tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND OR NOT v_supplier.is_active THEN
    RAISE EXCEPTION 'Supplier is missing or inactive'
      USING ERRCODE = '23503';
  END IF;

  IF _payment_method = 'cash' THEN
    SELECT * INTO v_session
    FROM public.cash_sessions cs
    WHERE cs.id = _cash_session_id
      AND cs.tenant_id = _tenant_id
      AND cs.branch_id = _branch_id
    FOR UPDATE;
    IF NOT FOUND OR v_session.status <> 'open' THEN
      RAISE EXCEPTION 'Cash session is not open for this branch'
        USING ERRCODE = '55000';
    END IF;
    IF v_session.cashier_id <> v_actor_id
       AND NOT private.is_tenant_admin(v_actor_id, _tenant_id)
       AND NOT public.is_super_owner(v_actor_id) THEN
      RAISE EXCEPTION 'Cannot use another cashier session'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.supplier_payments (
    tenant_id, branch_id, supplier_id, amount, payment_method,
    reference, notes, created_by, cash_session_id
  ) VALUES (
    _tenant_id, _branch_id, _supplier_id, _amount, _payment_method,
    NULLIF(pg_catalog.btrim(_reference), ''),
    NULLIF(pg_catalog.btrim(_notes), ''),
    v_actor_id, _cash_session_id
  )
  RETURNING * INTO v_payment;

  INSERT INTO private.idempotency_write_contexts(
    transaction_id, backend_pid, actor_id, table_name, row_id
  ) VALUES (
    txid_current(), pg_backend_pid(), v_actor_id, 'public.supplier_payments', v_payment.id
  );

  UPDATE public.supplier_payments p
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE p.id = v_payment.id
     AND p.tenant_id = _tenant_id
     AND p.created_by = v_actor_id
  RETURNING p.* INTO v_payment;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist supplier payment idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_payment;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid)
  TO authenticated;

COMMIT;
