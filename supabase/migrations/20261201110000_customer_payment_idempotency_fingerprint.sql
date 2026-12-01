-- Make customer collection retries idempotent by request payload, not only key.
-- Serialize same-key requests before reading the prior result or invoice balance.
BEGIN;

ALTER TABLE public.customer_payments
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE OR REPLACE FUNCTION private.customer_payment_request_hash(
  _tenant_id uuid,
  _sale_id uuid,
  _actor_id uuid,
  _amount numeric,
  _method public.payment_method,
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
    'sale_id', _sale_id,
    'actor_id', _actor_id,
    'amount', _amount,
    'method', _method::text,
    'cash_session_id', _cash_session_id,
    'reference', NULLIF(pg_catalog.btrim(_reference), ''),
    'notes', NULLIF(pg_catalog.btrim(_notes), '')
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.customer_payment_request_hash(uuid,uuid,uuid,numeric,public.payment_method,uuid,text,text)
  FROM PUBLIC, anon, authenticated, service_role;

-- Backfill fingerprints for payments created by the previous key-only RPC.
UPDATE public.customer_payments cp
SET idempotency_hash = private.customer_payment_request_hash(
  cp.tenant_id, cp.sale_id, cp.created_by, cp.amount, cp.method,
  cp.cash_session_id, cp.reference, cp.notes
)
WHERE cp.idempotency_hash IS NULL;

ALTER TABLE public.customer_payments
  ALTER COLUMN idempotency_hash SET NOT NULL;

CREATE OR REPLACE FUNCTION private.record_customer_payment(
  _tenant_id uuid,
  _sale_id uuid,
  _amount numeric,
  _method public.payment_method,
  _cash_session_id uuid,
  _reference text,
  _notes text,
  _idempotency_key uuid
)
RETURNS public.customer_payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_sale public.sales%ROWTYPE;
  v_customer public.customers%ROWTYPE;
  v_existing public.customer_payments%ROWTYPE;
  v_paid numeric(14,2);
  v_due numeric(14,2);
  v_session public.cash_sessions%ROWTYPE;
  v_result public.customer_payments%ROWTYPE;
  v_request_hash text;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;
  IF _tenant_id IS NULL OR _sale_id IS NULL
     OR _amount IS NULL OR _amount <= 0
     OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _idempotency_key IS NULL OR _method IS NULL
     OR _method NOT IN ('cash','card','transfer') THEN
    RAISE EXCEPTION 'Invalid customer payment data' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'customers.manage') THEN
    RAISE EXCEPTION 'Permission denied: customers.manage' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.customer_payment_request_hash(
    _tenant_id, _sale_id, v_actor_id, _amount, _method,
    _cash_session_id, _reference, _notes
  );

  -- A same-key retry must wait for the first transaction to commit before
  -- looking up its result. Locking only the sale row is insufficient because
  -- two concurrent partial payments can both pass the balance check.
  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':customer-payment:' || _idempotency_key::text, 0
  ));

  SELECT * INTO v_existing
  FROM public.customer_payments
  WHERE tenant_id = _tenant_id
    AND idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.created_by IS DISTINCT FROM v_actor_id
       OR v_existing.sale_id IS DISTINCT FROM _sale_id
       OR NOT private.can_access_branch(v_actor_id, _tenant_id, v_existing.branch_id) THEN
      RAISE EXCEPTION 'Idempotency key is already used by another payment context'
        USING ERRCODE = '42501';
    END IF;
    IF v_existing.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Customer payment idempotency key was reused with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_existing;
  END IF;

  SELECT * INTO v_sale
  FROM public.sales
  WHERE id = _sale_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND OR v_sale.customer_id IS NULL OR v_sale.status <> 'completed' THEN
    RAISE EXCEPTION 'Customer invoice not found or not collectible'
      USING ERRCODE = 'P0002';
  END IF;
  IF NOT private.can_access_branch(v_actor_id, _tenant_id, v_sale.branch_id) THEN
    RAISE EXCEPTION 'Branch access denied' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_customer
  FROM public.customers
  WHERE id = v_sale.customer_id AND tenant_id = _tenant_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Customer not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT COALESCE(sum(p.amount), 0) INTO v_paid
  FROM public.payments p
  WHERE p.sale_id = _sale_id AND p.tenant_id = _tenant_id;

  SELECT v_paid + COALESCE(sum(cp.amount), 0) INTO v_paid
  FROM public.customer_payments cp
  WHERE cp.sale_id = _sale_id AND cp.tenant_id = _tenant_id;

  SELECT COALESCE(sum(r.total), 0) INTO v_due
  FROM public.sale_refunds r
  WHERE r.sale_id = _sale_id AND r.tenant_id = _tenant_id;

  v_due := greatest(round(v_sale.total - v_paid - v_due, 2), 0);
  IF _amount > v_due THEN
    RAISE EXCEPTION 'Payment exceeds outstanding invoice balance'
      USING ERRCODE = '22023';
  END IF;

  IF _method = 'cash' THEN
    IF _cash_session_id IS NULL THEN
      RAISE EXCEPTION 'Cash collection requires an open cashier session'
        USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_session
    FROM public.cash_sessions
    WHERE id = _cash_session_id
      AND tenant_id = _tenant_id
      AND branch_id = v_sale.branch_id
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
  ELSIF _cash_session_id IS NOT NULL THEN
    RAISE EXCEPTION 'Only cash collections can use a cash session'
      USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.customer_payments(
    tenant_id, branch_id, customer_id, sale_id, amount, method,
    cash_session_id, reference, notes, idempotency_key, idempotency_hash, created_by
  ) VALUES (
    _tenant_id, v_sale.branch_id, v_sale.customer_id, _sale_id, _amount, _method,
    _cash_session_id, NULLIF(pg_catalog.btrim(_reference), ''),
    NULLIF(pg_catalog.btrim(_notes), ''), _idempotency_key, v_request_hash, v_actor_id
  )
  RETURNING * INTO v_result;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.record_customer_payment(uuid,uuid,numeric,public.payment_method,uuid,text,text,uuid)
  TO authenticated, service_role;

COMMIT;
