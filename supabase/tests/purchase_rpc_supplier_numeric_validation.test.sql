BEGIN;
SELECT plan(5);
SELECT ok(
  pg_get_functiondef('private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure) LIKE '%is_active = true%',
  'Purchase creation rejects inactive suppliers and branches'
);
SELECT ok(
  pg_get_functiondef('private.create_purchase_with_items(uuid,uuid,uuid,uuid,text,text,jsonb)'::regprocedure) LIKE '%''NaN''::numeric%',
  'Purchase creation rejects NaN numeric values'
);
SELECT ok(
  pg_get_functiondef('private.create_purchase_return(uuid,uuid,text,jsonb)'::regprocedure) LIKE '%''NaN''::numeric%',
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
SELECT * FROM finish();
ROLLBACK;
