-- Database-backed idempotency for POS checkout and purchase creation.
-- The wrapper functions serialize the same key, compare a canonical request
-- hash, and return the original committed row on a retry.
BEGIN;

ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

ALTER TABLE public.purchases
  ADD COLUMN IF NOT EXISTS idempotency_key uuid,
  ADD COLUMN IF NOT EXISTS idempotency_hash text;

CREATE UNIQUE INDEX IF NOT EXISTS sales_tenant_cashier_idempotency_key_uidx
  ON public.sales (tenant_id, cashier_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS purchases_tenant_user_idempotency_key_uidx
  ON public.purchases (tenant_id, user_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

COMMENT ON COLUMN public.sales.idempotency_key IS
  'Client-generated request key used to make POS checkout retries return the original sale.';
COMMENT ON COLUMN public.sales.idempotency_hash IS
  'Canonical SHA-256 request fingerprint used to reject accidental idempotency-key reuse with a different sale payload.';
COMMENT ON COLUMN public.purchases.idempotency_key IS
  'Client-generated request key used to make purchase creation retries return the original purchase.';
COMMENT ON COLUMN public.purchases.idempotency_hash IS
  'Canonical SHA-256 request fingerprint used to reject accidental idempotency-key reuse with a different purchase payload.';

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

DROP TRIGGER IF EXISTS trg_guard_sales_idempotency_insert ON public.sales;
CREATE TRIGGER trg_guard_sales_idempotency_insert
  BEFORE INSERT ON public.sales
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchases_idempotency_insert ON public.purchases;
CREATE TRIGGER trg_guard_purchases_idempotency_insert
  BEFORE INSERT ON public.purchases
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_sales_idempotency_metadata ON public.sales;
CREATE TRIGGER trg_guard_sales_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.sales
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

DROP TRIGGER IF EXISTS trg_guard_purchases_idempotency_metadata ON public.purchases;
CREATE TRIGGER trg_guard_purchases_idempotency_metadata
  BEFORE UPDATE OF idempotency_key, idempotency_hash ON public.purchases
  FOR EACH ROW EXECUTE FUNCTION private.guard_idempotency_metadata_update();

REVOKE ALL ON FUNCTION private.guard_idempotency_metadata_update()
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.pos_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = pg_catalog
AS $function$
  SELECT pg_catalog.encode(extensions.digest(pg_catalog.convert_to(jsonb_build_object(
    'tenant_id', _tenant_id,
    'branch_id', _branch_id,
    'cashier_id', _cashier_id,
    'session_id', _session_id,
    'discount', _discount,
    'customer_id', _customer_id,
    'paid_amount', _paid_amount,
    'paid_method', _paid_method::text,
    'items', _items,
    'order_type', _order_type,
    'table_id', _table_id,
    'delivery_customer_name', _delivery_customer_name,
    'delivery_customer_phone', _delivery_customer_phone,
    'delivery_address', _delivery_address,
    'delivery_fee', _delivery_fee,
    'promotion_id', _promotion_id
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

CREATE OR REPLACE FUNCTION private.purchase_request_hash(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb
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
    'supplier_id', _supplier_id,
    'reference', _reference,
    'notes', _notes,
    'items', _items
  )::text, 'UTF8'), 'sha256'), 'hex');
$function$;

REVOKE ALL ON FUNCTION private.pos_request_hash(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.purchase_request_hash(uuid,uuid,uuid,uuid,text,text,jsonb)
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.create_pos_order_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_sale public.sales;
BEGIN
  IF v_actor_id IS NULL OR _cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'POS cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'POS idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission' USING ERRCODE = '42501';
  END IF;
  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'POS branch is outside the authenticated user scope' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.pos_request_hash(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, NULL
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':pos:' || _cashier_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
    AND s.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_sale.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'POS idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_sale;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'POS branch does not exist or is inactive' USING ERRCODE = '23503';
  END IF;

  v_sale := private.create_pos_order(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address, _delivery_fee
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sales', v_sale.id);

  UPDATE public.sales s
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE s.id = v_sale.id
    AND s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
  RETURNING s.* INTO v_sale;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist POS idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_sale;
END;
$function$;

CREATE OR REPLACE FUNCTION private.create_pos_order_with_promotion_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _cashier_id uuid,
  _session_id uuid,
  _discount numeric,
  _customer_id uuid,
  _paid_amount numeric,
  _paid_method public.payment_method,
  _items jsonb,
  _order_type text,
  _table_id uuid,
  _delivery_customer_name text,
  _delivery_customer_phone text,
  _delivery_address text,
  _delivery_fee numeric,
  _promotion_id uuid,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_sale public.sales;
BEGIN
  IF v_actor_id IS NULL OR _cashier_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'POS cashier must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'POS idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT public.has_permission(v_actor_id, _tenant_id, 'pos.create_sale') THEN
    RAISE EXCEPTION 'Missing pos.create_sale permission' USING ERRCODE = '42501';
  END IF;
  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'POS branch is outside the authenticated user scope' USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.pos_request_hash(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, _promotion_id
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':pos:' || _cashier_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT s.* INTO v_sale
  FROM public.sales s
  WHERE s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
    AND s.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_sale.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'POS idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_sale;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'POS branch does not exist or is inactive' USING ERRCODE = '23503';
  END IF;

  v_sale := private.create_pos_order_with_promotion(
    _tenant_id, _branch_id, _cashier_id, _session_id, _discount, _customer_id,
    _paid_amount, _paid_method, _items, _order_type, _table_id,
    _delivery_customer_name, _delivery_customer_phone, _delivery_address,
    _delivery_fee, _promotion_id
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.sales', v_sale.id);

  UPDATE public.sales s
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE s.id = v_sale.id
    AND s.tenant_id = _tenant_id
    AND s.cashier_id = _cashier_id
  RETURNING s.* INTO v_sale;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist POS idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_sale;
END;
$function$;

CREATE OR REPLACE FUNCTION private.create_purchase_with_items_idempotent(
  _tenant_id uuid,
  _branch_id uuid,
  _user_id uuid,
  _supplier_id uuid,
  _reference text,
  _notes text,
  _items jsonb,
  _idempotency_key uuid
)
RETURNS public.purchases
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_request_hash text;
  v_purchase public.purchases;
BEGIN
  IF v_actor_id IS NULL OR _user_id IS DISTINCT FROM v_actor_id THEN
    RAISE EXCEPTION 'Purchase creator must match the authenticated user'
      USING ERRCODE = '42501';
  END IF;
  IF _idempotency_key IS NULL THEN
    RAISE EXCEPTION 'Purchase idempotency key is required' USING ERRCODE = '22023';
  END IF;
  IF NOT (
    public.has_permission(v_actor_id, _tenant_id, 'purchases.create')
    OR public.has_permission(v_actor_id, _tenant_id, 'purchases.manage')
  ) THEN
    RAISE EXCEPTION 'Missing purchase create permission' USING ERRCODE = '42501';
  END IF;

  IF _branch_id IS NULL OR NOT private.can_access_branch(v_actor_id, _tenant_id, _branch_id) THEN
    RAISE EXCEPTION 'Purchase branch is outside the authenticated user scope'
      USING ERRCODE = '42501';
  END IF;

  v_request_hash := private.purchase_request_hash(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );

  PERFORM pg_advisory_xact_lock(hashtextextended(
    _tenant_id::text || ':purchase:' || _user_id::text || ':' || _idempotency_key::text, 0
  ));

  SELECT p.* INTO v_purchase
  FROM public.purchases p
  WHERE p.tenant_id = _tenant_id
    AND p.user_id = _user_id
    AND p.idempotency_key = _idempotency_key
  FOR UPDATE;

  IF FOUND THEN
    IF v_purchase.idempotency_hash IS DISTINCT FROM v_request_hash THEN
      RAISE EXCEPTION 'Purchase idempotency key was already used with a different request'
        USING ERRCODE = '22023';
    END IF;
    RETURN v_purchase;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.branches b
    WHERE b.id = _branch_id AND b.tenant_id = _tenant_id AND b.is_active = true
  ) THEN
    RAISE EXCEPTION 'Purchase branch does not exist or is inactive'
      USING ERRCODE = '23503';
  END IF;

  v_purchase := private.create_purchase_with_items(
    _tenant_id, _branch_id, _user_id, _supplier_id, _reference, _notes, _items
  );

  INSERT INTO private.idempotency_write_contexts(transaction_id, backend_pid, actor_id, table_name, row_id)
  VALUES (txid_current(), pg_backend_pid(), v_actor_id, 'public.purchases', v_purchase.id);

  UPDATE public.purchases p
  SET idempotency_key = _idempotency_key,
      idempotency_hash = v_request_hash
  WHERE p.id = v_purchase.id
    AND p.tenant_id = _tenant_id
    AND p.user_id = _user_id
  RETURNING p.* INTO v_purchase;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not persist purchase idempotency key' USING ERRCODE = '40001';
  END IF;

  RETURN v_purchase;
END;
$function$;

REVOKE ALL ON FUNCTION private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  TO authenticated;


-- Public PostgREST entry points are SECURITY INVOKER only. The actual
-- privileged work stays in the non-exposed private schema, where each
-- SECURITY DEFINER function validates auth.uid() and the operation scope.
CREATE OR REPLACE FUNCTION public.create_pos_order_idempotent(
  _tenant_id uuid, _branch_id uuid, _cashier_id uuid, _session_id uuid,
  _discount numeric, _customer_id uuid, _paid_amount numeric,
  _paid_method public.payment_method, _items jsonb, _order_type text,
  _table_id uuid, _delivery_customer_name text, _delivery_customer_phone text,
  _delivery_address text, _delivery_fee numeric, _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_pos_order_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16
  );
$function$;

CREATE OR REPLACE FUNCTION public.create_pos_order_with_promotion_idempotent(
  _tenant_id uuid, _branch_id uuid, _cashier_id uuid, _session_id uuid,
  _discount numeric, _customer_id uuid, _paid_amount numeric,
  _paid_method public.payment_method, _items jsonb, _order_type text,
  _table_id uuid, _delivery_customer_name text, _delivery_customer_phone text,
  _delivery_address text, _delivery_fee numeric, _promotion_id uuid,
  _idempotency_key uuid
)
RETURNS public.sales
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_pos_order_with_promotion_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17
  );
$function$;

CREATE OR REPLACE FUNCTION public.create_purchase_with_items_idempotent(
  _tenant_id uuid, _branch_id uuid, _user_id uuid, _supplier_id uuid,
  _reference text, _notes text, _items jsonb, _idempotency_key uuid
)
RETURNS public.purchases
LANGUAGE sql
SECURITY INVOKER
SET search_path = pg_catalog, public, private, auth, pg_temp
AS $function$
  SELECT private.create_purchase_with_items_idempotent(
    $1,$2,$3,$4,$5,$6,$7,$8
  );
$function$;



REVOKE ALL ON FUNCTION public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_pos_order_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_pos_order_with_promotion_idempotent(uuid,uuid,uuid,uuid,numeric,uuid,numeric,public.payment_method,jsonb,text,uuid,text,text,text,numeric,uuid,uuid)
  TO authenticated;

REVOKE ALL ON FUNCTION public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_purchase_with_items_idempotent(uuid,uuid,uuid,uuid,text,text,jsonb,uuid)
  TO authenticated;

COMMIT;
