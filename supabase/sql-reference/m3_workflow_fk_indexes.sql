-- Applied remotely after M3 advisor review. Do not reapply without migration history.
create index if not exists idx_dcms_ready_reviewer on public.charger_readiness(reviewed_by);
create index if not exists idx_dcms_purchase_shortage on public.purchase_requests(organization_id,shortage_id);
