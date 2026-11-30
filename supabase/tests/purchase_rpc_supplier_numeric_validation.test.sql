BEGIN;
SELECT plan(7);
SELECT ok(
  pg_get_functiondef('private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure)
    LIKE '%WHERE id = _supplier_id AND tenant_id = _tenant_id AND is_active = true%',
  'Purchase creation rejects inactive or cross-tenant suppliers'
);
SELECT ok(
  pg_get_functiondef('private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure)
    LIKE '%v_quantity = ''NaN''::numeric%',
  'Purchase creation rejects NaN quantities'
);
SELECT ok(
  pg_get_functiondef('private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure)
    LIKE '%v_cost_price = ''NaN''::numeric%',
  'Purchase creation rejects NaN cost prices'
);
SELECT ok(
  pg_get_functiondef('private.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure)
    LIKE '%v_qty = ''NaN''::numeric%',
  'Purchase returns reject NaN quantities'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure),
  'Purchase implementation remains SECURITY DEFINER'
);
SELECT ok(
  (SELECT prosecdef FROM pg_proc WHERE oid='private.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure),
  'Purchase return implementation remains SECURITY DEFINER'
);
SELECT ok(
  (SELECT proconfig @> ARRAY['search_path=pg_catalog, public, private, pg_temp']
   FROM pg_proc WHERE oid='private.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure),
  'Purchase return keeps a fixed search_path'
);
SELECT * FROM finish();
ROLLBACK;
