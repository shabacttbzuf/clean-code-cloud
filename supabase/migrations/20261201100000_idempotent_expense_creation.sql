-- Prevent a lost response from creating duplicate expense records.
BEGIN;

ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS expenses_tenant_user_idempotency_key_uidx
  ON public.expenses (tenant_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_guard_expenses_idempotency_insert ON public.expenses;
CREATE TRIGGER trg_guard_expenses_idempotency_insert
  BEFORE INSERT ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_expenses_idempotency_metadata ON public.expenses;
CREATE TRIGGER trg_guard_expenses_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

COMMENT ON COLUMN public.expenses.idempotency_key IS
  'Client request key preventing duplicate expense entries after a lost response.';
COMMENT ON COLUMN public.expenses.idempotency_hash IS
  'Canonical request fingerprint used to validate expense retries.';

CREATE OR REPLACE FUNCTION private.require_expense_idempotency()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM private.idempotency_write_contexts c
    WHERE c.transaction_id = txid_current()
      AND c.backend_pid = pg_backend_pid()
      AND c.actor_id = auth.uid()
      AND c.table_name = 'public.expenses.insert'
      AND c.row_id = NEW.id
  ) THEN
    RAISE EXCEPTION 'Expenses must be created through the idempotent expense RPC'
      USING ERRCODE = '42501';
  END IF;
  DELETE FROM private.idempotency_write_contexts c
  WHERE c.transaction_id = txid_current()
    AND c.backend_pid = pg_backend_pid()
    AND c.actor_id = auth.uid()
    AND c.table_name = 'public.expenses.insert'
    AND c.row_id = NEW.id;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION private.require_expense_idempotency()
  FROM PUBLIC, anon, authenticated, service_role;

DROP TRIGGER IF EXISTS trg_require_expense_idempotency ON public.expenses;
CREATE TRIGGER trg_require_expense_idempotency
  BEFORE INSERT ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION private.require_expense_idempotency();

CREATE OR REPLACE FUNCTION private.expense_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'user_id', _user_id,
    'amount', _amount,
    'category_id', _category_id,
    'description', _description,
    'paid_at', _paid_at
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.expense_request_hash(uuid,uuid,uuid,numeric,uuid,text,date)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.create_expense_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _amount numeric,
  _category_id uuid,
  _description text,
  _paid_at date,
  _idempotency_key uuid
)
RETURNS public.expenses
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_expense_id uuid := gen_random_uuid();
  v_expense public.expenses;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Expense creator must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Expense idempotency key is required'
      USING ERRCODE = '22023';
  END IF;
  IF _tenant_id IS NULL OR _amount IS NULL
     OR _amount <= 0 OR _amount::text IN ('NaN', 'Infinity', '-Infinity')
     OR _paid_at IS NULL THEN
    RAISE EXCEPTION 'Invalid expense amount or date'
      USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'expenses.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'expenses.manage')
  ) THEN
    RAISE EXCEPTION 'Missing expense create permission'
      USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NOT NULL THEN
    IF NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id)
       OR NOT EXISTS (
         SELECT 1 FROM public.branches b
         WHERE b.id = _branch_id AND b.tenant_id = _tenant_id
       ) THEN
      RAISE EXCEPTION 'Expense branch is outside the authenticated user scope'
        USING ERRCODE = '42501';
    END IF;
  ELSIF NOT private.can_manage_expenses(v_actor_id, _tenant_id)
     OR NOT private.can_access_creator_company(_tenant_id, v_actor_id) THEN
    RAISE EXCEPTION 'Company-wide expense is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  IF _category_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.expense_categories ec
    WHERE ec.id = _category_id AND ec.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Expense category does not belong to this tenant'
      USING ERRCODE = '23503';
  END IF;

  v_request_hash := private.expense_request_hash(
    _tenant_id, _branch_id, _user_id, _amount, _category_id, _description, _paid_at
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':expense:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT e.* INTO v_expense
  FROM public.expenses e
  WHERE e.tenant_id = _tenant_id
    AND e.user_id = _user_id
    AND e.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_expense.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Expense idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_expense;
  END IF;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses.insert', v_expense_id);

  INSERT INTO public.expenses (
    id, tenant_id, branch_id, user_id, amount, category_id, description, paid_at
  ) VALUES (
    v_expense_id, _tenant_id, _branch_id, _user_id, _amount, _category_id, NULLIF(btrim(_description), ''), _paid_at
  )
  RETURNING * INTO v_expense;

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.expenses', v_expense.id);

  UPDATE public.expenses e
     SET idempotency_key = _idempotency_key,
         idempotency_hash = v_request_hash
   WHERE e.id = v_expense.id
     AND e.tenant_id = _tenant_id
     AND e.user_id = _user_id
  RETURNING e.* INTO v_expense;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist expense idempotency key'
      USING ERRCODE = '40001';
  END IF;

  RETURN v_expense;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid)
  TO authenticated;

COMMIT;
