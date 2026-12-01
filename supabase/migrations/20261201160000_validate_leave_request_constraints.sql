-- Validate existing leave-request invariants after read-only production reconciliation.
-- Production data check on 2026-12-01 found no invalid day counts, date ranges, or rejected_by references.
BEGIN;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_positive_days;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_valid_date_range;

ALTER TABLE public.leave_requests
  VALIDATE CONSTRAINT leave_requests_rejected_by_fkey;

COMMIT;
