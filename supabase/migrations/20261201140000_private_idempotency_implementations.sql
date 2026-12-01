-- Keep exposed PostgREST entry points SECURITY INVOKER; privileged work lives in private functions.
BEGIN;

CREATE OR REPLACE FUNCTION private.create_sale_refund_idempotent(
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

REVOKE ALL ON FUNCTION private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_purchase_return_idempotent(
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

REVOKE ALL ON FUNCTION private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_expense_idempotent(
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

REVOKE ALL ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION private.create_supplier_payment_idempotent(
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

REVOKE ALL ON FUNCTION private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) TO authenticated;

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
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_sale_refund_idempotent($1, $2, $3, $4, $5, $6);
$function$;

REVOKE ALL ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_sale_refund_idempotent(uuid,uuid,text,public.payment_method,jsonb,uuid) TO authenticated;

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
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_purchase_return_idempotent($1, $2, $3, $4, $5);
$function$;

REVOKE ALL ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_return_idempotent(uuid,uuid,text,jsonb,uuid) TO authenticated;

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
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_expense_idempotent($1, $2, $3, $4, $5, $6, $7, $8);
$function$;

REVOKE ALL ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_expense_idempotent(uuid,uuid,uuid,numeric,uuid,text,date,uuid) TO authenticated;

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
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_supplier_payment_idempotent($1, $2, $3, $4, $5, $6, $7, $8, $9);
$function$;

REVOKE ALL ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_supplier_payment_idempotent(uuid,uuid,uuid,numeric,text,uuid,text,text,uuid) TO authenticated;

COMMIT;
