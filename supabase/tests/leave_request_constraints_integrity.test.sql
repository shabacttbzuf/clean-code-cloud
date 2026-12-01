BEGIN;
SELECT plan(6);

SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.leave_requests'::regclass AND conname='leave_requests_positive_days' AND contype='c' AND convalidated),
  'leave request day count constraint is validated'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.leave_requests'::regclass AND conname='leave_requests_valid_date_range' AND contype='c' AND convalidated),
  'leave request date range constraint is validated'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='public.leave_requests'::regclass AND conname='leave_requests_rejected_by_fkey' AND contype='f' AND convalidated),
  'leave request rejected_by foreign key is validated'
);
SELECT is(
  (SELECT count(*)::integer FROM public.leave_requests WHERE days_count <= 0 OR days_count::text IN ('NaN','Infinity','-Infinity')),
  0,
  'all leave request day counts are finite and positive'
);
SELECT is(
  (SELECT count(*)::integer FROM public.leave_requests WHERE start_date > end_date),
  0,
  'all leave request date ranges are ordered'
);
SELECT is(
  (SELECT count(*)::integer FROM public.leave_requests lr WHERE lr.rejected_by IS NOT NULL AND NOT EXISTS (SELECT 1 FROM auth.users u WHERE u.id=lr.rejected_by)),
  0,
  'all rejected_by references point to existing auth users'
);

SELECT * FROM finish();
ROLLBACK;
