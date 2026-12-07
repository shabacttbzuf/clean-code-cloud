BEGIN;
SELECT plan(1);

SELECT ok(
  position('IF FOUND THEN' in prosrc) > 0
  AND position('private.can_access_branch(v_actor_id, _tenant_id, v_sale.branch_id)' in prosrc)
      < position('RETURN v_sale;' in prosrc),
  'idempotent void replay validates branch access before returning the sale'
)
FROM pg_proc
WHERE oid = 'private.void_sale_idempotent(uuid,uuid,text,uuid)'::regprocedure;

SELECT * FROM finish();
ROLLBACK;
