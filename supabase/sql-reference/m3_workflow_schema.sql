
-- M3 workflow storage. All writes are server-owned. No existing rows updated.
create table public.charger_inspections (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 charger_id uuid not null,
 result text not null check(result in ('pass','fail','incomplete')),
 battery_type text,
 compatibility_confirmed boolean not null default false,
 procedure_reference text,
 duration_minutes int check(duration_minutes>0),
 measured_voltage numeric check(measured_voltage>0),
 measured_current numeric check(measured_current>0),
 notes text check(length(notes)<=2000),
 inspected_by uuid not null references auth.users(id),
 inspected_at timestamptz not null default now(),
 foreign key(organization_id,charger_id) references public.chargers(organization_id,id),
 check(result <> 'pass' or
   (compatibility_confirmed and length(btrim(coalesce(procedure_reference,'')))>=3
    and duration_minutes is not null))
);
create index idx_ci_asset on public.charger_inspections(organization_id,charger_id,inspected_at desc);
create index idx_ci_actor on public.charger_inspections(inspected_by);

create table public.charger_readiness (
 organization_id uuid not null,
 charger_id uuid not null,
 status text not null check(status in ('not_ready','hold','ready_for_use')),
 review_notes text check(length(review_notes)<=2000),
 reviewed_by uuid references auth.users(id),
 reviewed_at timestamptz not null default now(),
 primary key(organization_id,charger_id),
 foreign key(organization_id,charger_id) references public.chargers(organization_id,id)
);

create table public.charger_repairs (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 charger_id uuid not null,
 title text not null check(length(btrim(title)) between 3 and 160),
 description text check(length(description)<=2000),
 priority text not null check(priority in ('low','normal','high','critical')),
 status text not null default 'open'
   check(status in ('open','diagnosing','in_progress','waiting_parts','completed','cancelled')),
 opened_by uuid not null references auth.users(id),
 updated_by uuid not null references auth.users(id),
 opened_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 closed_at timestamptz,
 foreign key(organization_id,charger_id) references public.chargers(organization_id,id)
);
create index idx_rep_asset on public.charger_repairs(organization_id,charger_id,opened_at desc);
create index idx_rep_opener on public.charger_repairs(opened_by);
create index idx_rep_updater on public.charger_repairs(updated_by);

create table public.components (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 owner_id uuid,
 part_number text not null check(length(btrim(part_number)) between 1 and 100),
 name text not null check(length(btrim(name)) between 2 and 160),
 category text not null default 'other' check(length(category) between 1 and 80),
 specifications text check(length(specifications)<=2000),
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 unique(organization_id,id),
 unique(organization_id,part_number),
 foreign key(organization_id,owner_id) references public.owners(organization_id,id)
);
create index idx_comp_owner on public.components(organization_id,owner_id);
create index idx_comp_actor on public.components(created_by);

create table public.component_stock (
 organization_id uuid not null,
 component_id uuid not null,
 location_id uuid not null,
 quantity integer not null default 0 check(quantity>=0),
 updated_at timestamptz not null default now(),
 primary key(organization_id,component_id,location_id),
 foreign key(organization_id,component_id) references public.components(organization_id,id),
 foreign key(organization_id,location_id) references public.locations(organization_id,id)
);
create index idx_stock_location on public.component_stock(organization_id,location_id);

create table public.component_shortages (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 charger_id uuid not null,
 component_id uuid,
 requested_name text not null check(length(btrim(requested_name)) between 2 and 160),
 required_quantity integer not null check(required_quantity between 1 and 1000000),
 status text not null default 'open'
  check(status in ('open','ordered','resolved','cancelled')),
 notes text check(length(notes)<=2000),
 reported_by uuid not null references auth.users(id),
 resolved_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 unique(organization_id,id),
 foreign key(organization_id,charger_id) references public.chargers(organization_id,id),
 foreign key(organization_id,component_id) references public.components(organization_id,id)
);
create index idx_short_asset on public.component_shortages(organization_id,charger_id,status);
create index idx_short_comp on public.component_shortages(organization_id,component_id);
create index idx_short_reporter on public.component_shortages(reported_by);
create index idx_short_resolver on public.component_shortages(resolved_by);

create table public.component_transfers (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 component_id uuid not null,
 from_location_id uuid not null,
 to_location_id uuid not null,
 charger_id uuid,
 quantity integer not null check(quantity between 1 and 1000000),
 compatibility_verified boolean not null check(compatibility_verified),
 reason text not null check(length(btrim(reason)) between 3 and 2000),
 approved_by uuid not null references auth.users(id),
 occurred_at timestamptz not null default now(),
 foreign key(organization_id,component_id) references public.components(organization_id,id),
 foreign key(organization_id,from_location_id) references public.locations(organization_id,id),
 foreign key(organization_id,to_location_id) references public.locations(organization_id,id),
 foreign key(organization_id,charger_id) references public.chargers(organization_id,id),
 check(from_location_id<>to_location_id)
);
create index idx_transfer_component on public.component_transfers(organization_id,component_id,occurred_at desc);
create index idx_transfer_from on public.component_transfers(organization_id,from_location_id);
create index idx_transfer_to on public.component_transfers(organization_id,to_location_id);
create index idx_transfer_charger on public.component_transfers(organization_id,charger_id);
create index idx_transfer_approver on public.component_transfers(approved_by);

create table public.purchase_requests (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.organizations(id),
 component_id uuid not null,
 shortage_id uuid,
 target_location_id uuid not null,
 quantity integer not null check(quantity between 1 and 1000000),
 status text not null default 'requested'
  check(status in ('requested','approved','ordered','received','cancelled')),
 note text check(length(note)<=2000),
 requested_by uuid not null references auth.users(id),
 approved_by uuid references auth.users(id),
 received_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 foreign key(organization_id,component_id) references public.components(organization_id,id),
 foreign key(organization_id,shortage_id) references public.component_shortages(organization_id,id),
 foreign key(organization_id,target_location_id) references public.locations(organization_id,id),
 unique(organization_id,id)
);
create index idx_purchase_comp on public.purchase_requests(organization_id,component_id);
create index idx_purchase_location on public.purchase_requests(organization_id,target_location_id);
create index idx_purchase_requester on public.purchase_requests(requested_by);
create index idx_purchase_approver on public.purchase_requests(approved_by);
create index idx_purchase_receiver on public.purchase_requests(received_by);

create table public.dcms_workflow_operations (
 organization_id uuid not null references public.organizations(id),
 operation_id uuid not null,
 actor_user_id uuid not null references auth.users(id),
 action text not null,
 request_payload jsonb not null,
 result jsonb,
 created_at timestamptz not null default now(),
 primary key(organization_id,operation_id)
);
create index idx_workflow_actor on public.dcms_workflow_operations(actor_user_id);

do $$
declare t text;
begin
 for t in select unnest(array[
  'charger_inspections','charger_readiness','charger_repairs','components',
  'component_stock','component_shortages','component_transfers','purchase_requests',
  'dcms_workflow_operations'
 ]) loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on public.%I from public,anon,authenticated',t);
  if t<>'dcms_workflow_operations' then
   execute format('grant select on public.%I to authenticated',t);
   execute format(
     'create policy dcms_member_read on public.%I for select to authenticated using(
       exists(select 1 from public.organization_members m where
       m.organization_id=%I.organization_id and m.user_id=(select auth.uid())
         and m.is_active)
     )',t,t);
  else
   execute format('create policy dcms_deny_client_read on public.%I
    for select to authenticated using(false)',t);
  end if;
 end loop;
end $$;
