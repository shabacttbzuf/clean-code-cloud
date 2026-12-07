-- Prevent cross-branch disclosure through idempotent sale-void retries.
BEGIN;

CREATE OR REPLACE FUNCTION private.void_sale_idempotent(
  _tenant_id uuid,
  _sale_id uuid,
  _reason text,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_sale public.sales%ROWTYPE;
  v_line record;
  v_request_hash text;
BEGIN
  IF v_actor_id IS NULL THEN
    RAISE EXCEPTION 'Authentication is required to void a sale'
      USING ERRCODE = '28000';
  END IF;

  IF _tenant_id IS NULL OR _sale_id IS NULL OR _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Tenant, sale, and idempotency key are required'
      USING ERRCODE = '22023';
  END IF;

  IF _reason IS NULL OR length(btrim(_reason)) NOT BETWEEN 2 AND 500 THEN
    RAISE EXCEPTION 'Void reason must be between 2 and 500 characters'
      USING ERRCODE = '22023';
  END IF;

  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'sales.void')
    OR public.has_permission(v_actor_id, _tenant_id, 'sales.refund')
    OR public.is_super_owner(v_actor_id)
  ) THEN
    RAISE EXCEPTION 'Missing sales.void permission'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.sale_void_request_hash(_tenant_id, _sale_id, _reason);

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':sale-void:' || _idempotency_key::text, 0
  ));

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.tenant_id = _tenant_id
    AND s.void_idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    -- An idempotent replay must not disclose a sale from another branch.
    IF NOT (
      private.can_access_branch(v_actor_id, _tenant_id, v_sale.branch_id)
      OR public.is_super_owner(v_actor_id)
    ) THEN
      RAISE EXCEPTION 'You cannot access this sale in the requested branch'
        USING ERRCODE = '42501';
    END IF;
    IF v_sale.void_idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Void idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_sale;
  END IF;

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.id = _sale_id
    AND s.tenant_id = _tenant_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found in this tenant'
      USING ERRCODE = 'P0002';
  END IF;

  IF NOT (
    private.can_access_branch(v_actor_id, _tenant_id, v_sale.branch_id)
    OR public.is_super_owner(v_actor_id)
  ) THEN
    RAISE EXCEPTION 'You cannot void sales in this branch'
      USING ERRCODE = '42501';
  END IF;

  IF v_sale.status = 'void' THEN
    RAISE EXCEPTION 'Sale is already voided'
      USING ERRCODE = '55000';
  END IF;

  IF v_sale.status <> 'completed' THEN
    RAISE EXCEPTION 'Only completed sales without refunds can be voided'
      USING ERRCODE = '55000';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sale_refunds r
    WHERE r.sale_id = _sale_id AND r.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Cannot void a sale with existing refunds; complete via sale refund instead'
      USING ERRCODE = '55000';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.customer_payments cp
    WHERE cp.sale_id = _sale_id AND cp.tenant_id = _tenant_id
  ) THEN
    RAISE EXCEPTION 'Cannot void a sale that already has collected customer payments'
      USING ERRCODE = '55000';
  END IF;

  IF v_sale.session_id IS NOT NULL
     AND EXISTS (
       SELECT 1 FROM public.payments p
       WHERE p.sale_id = _sale_id AND p.tenant_id = _tenant_id
         AND p.method = 'cash' AND p.amount > 0
     )
     AND EXISTS (
       SELECT 1 FROM public.cash_sessions cs
       WHERE cs.id = v_sale.session_id AND cs.tenant_id = _tenant_id
         AND cs.status = 'closed'
     ) THEN
    RAISE EXCEPTION 'Cannot void a cash sale from a closed cash session; issue a refund instead'
      USING ERRCODE = '55000';
  END IF;

  FOR v_line IN
    SELECT si.id, si.product_id, si.quantity
    FROM public.sale_items si
    WHERE si.sale_id = _sale_id
      AND si.tenant_id = _tenant_id
      AND si.product_id IS NOT NULL
      AND si.quantity > 0
    ORDER BY si.product_id, si.id
  LOOP
    PERFORM public.apply_stock_change(_tenant_id, v_line.product_id, v_sale.branch_id, v_line.quantity);
    INSERT INTO public.inventory_transactions (
      tenant_id, product_id, branch_id, user_id, txn_type, quantity,
      reference_type, reference_id, reason
    ) VALUES (
      _tenant_id, v_line.product_id, v_sale.branch_id, v_actor_id, 'refund', v_line.quantity,
      'sale_void', v_sale.id, 'إلغاء فاتورة بيع #' || v_sale.invoice_no::text || ': ' || btrim(_reason)
    );
  END LOOP;

  UPDATE public.sales
     SET status = 'void',
         voided_at = now(),
         voided_by = v_actor_id,
         void_reason = btrim(_reason),
         void_idempotency_key = _idempotency_key,
         void_idempotency_hash = v_request_hash,
         updated_at = now()
   WHERE id = _sale_id
     AND tenant_id = _tenant_id
  RETURNING * INTO v_sale;

  RETURN v_sale;
END;
$function$;

REVOKE ALL ON FUNCTION private.void_sale_idempotent(uuid, uuid, text, uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.void_sale_idempotent(uuid, uuid, text, uuid)
  TO authenticated;

COMMIT;
