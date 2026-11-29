-- DCMS M2.3 pilot SQL reference
-- Remote migration already applied: 20261129053426_dcms_pilot_create_charger_atomic_idempotent_rpc
-- Stored for version control and future local schema restoration.
-- DO NOT apply this file to the existing Supabase DCMS project again.
-- For repeatable migrations on a fresh environment, use the Supabase CLI
-- migration workflow and review the remote history/tenant bootstrap separately.

create table public.charger_create_operations (
  organization_id uuid not null references public.organizations(id),
  operation_id uuid not null,
  actor_user_id uuid not null references auth.users(id),
  request_payload jsonb not null check(jsonb_typeof(request_payload)='object'),
  charger_id uuid,
  created_at timestamptz not null default now(),
  primary key (organization_id,operation_id),
  foreign key (organization_id,charger_id)
    references public.chargers(organization_id,id)
);
create index idx_dcms_create_ops_actor on public.charger_create_operations(actor_user_id);
create index idx_dcms_create_ops_charger on public.charger_create_operations(organization_id,charger_id);
alter table public.charger_create_operations enable row level security;
revoke all on public.charger_create_operations from public,anon,authenticated;
create policy dcms_create_ops_deny_client_read on public.charger_create_operations
  for select to authenticated using (false);

-- This SQL function was retrieved from pg_get_functiondef on 2026-11-29;
-- SECURITY INVOKER is the PostgreSQL default (not SECURITY DEFINER).
CREATE OR REPLACE FUNCTION public.dcms_register_charger_pilot(p_organization_id uuid, p_actor_user_id uuid, p_operation_id uuid, p_fields jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_name text;
  v_brand text;
  v_model text;
  v_serial text;
  v_type text;
  v_notes text;
  v_voltage numeric;
  v_current numeric;
  v_key text;
  v_existing public.charger_create_operations%rowtype;
  v_count integer;
  v_sequence bigint;
  v_charger_id uuid;
  v_code text;
  v_result jsonb;
begin
  if p_organization_id is null or p_actor_user_id is null or p_operation_id is null then
    raise exception 'Missing organization, actor or operation' using errcode='22023';
  end if;
  select o.name into v_name from public.organizations o where o.id=p_organization_id;
  if v_name is distinct from 'DCMS Pilot' then
    raise exception 'Cloud pilot registration is restricted to DCMS Pilot' using errcode='42501';
  end if;
  select m.role into v_role
  from public.organization_members m
  where m.organization_id=p_organization_id and m.user_id=p_actor_user_id
    and m.is_active and m.role in ('technician','supervisor','admin');
  if v_role is null then
    raise exception 'Active organization membership is required' using errcode='42501';
  end if;
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' then
    raise exception 'Invalid fields object' using errcode='22023';
  end if;

  for v_key in select jsonb_object_keys(p_fields) loop
    if v_key not in ('brand','model','serial_number','charger_type','voltage','current','notes') then
      raise exception 'Unexpected field: %', v_key using errcode='22023';
    end if;
  end loop;
  v_brand := btrim(coalesce(p_fields->>'brand',''));
  v_model := nullif(btrim(coalesce(p_fields->>'model','')),'');
  v_serial := nullif(btrim(coalesce(p_fields->>'serial_number','')),'');
  v_type := nullif(btrim(coalesce(p_fields->>'charger_type','')),'');
  v_notes := nullif(btrim(coalesce(p_fields->>'notes','')),'');
  if length(v_brand) not between 1 and 160
    or length(coalesce(v_model,'')) > 160
    or length(coalesce(v_serial,'')) > 160
    or length(coalesce(v_type,'')) > 80
    or length(coalesce(v_notes,'')) > 2000 then
      raise exception 'Field length is invalid' using errcode='22023';
  end if;
  if p_fields ? 'voltage' and jsonb_typeof(p_fields->'voltage') not in ('number','null') then
    raise exception 'Voltage must be numeric' using errcode='22023';
  end if;
  if p_fields ? 'current' and jsonb_typeof(p_fields->'current') not in ('number','null') then
    raise exception 'Current must be numeric' using errcode='22023';
  end if;
  v_voltage := (p_fields->>'voltage')::numeric;
  v_current := (p_fields->>'current')::numeric;
  if (v_voltage is not null and (v_voltage <= 0 or v_voltage > 999999999.999))
    or (v_current is not null and (v_current <= 0 or v_current > 999999999.999)) then
    raise exception 'Voltage/current out of allowed range' using errcode='22023';
  end if;

  -- Insert first: a concurrent retry for the same operation ID blocks on
  -- its UNIQUE index until the first request commits, then replays its result.
  insert into public.charger_create_operations(
    organization_id,operation_id,actor_user_id,request_payload
  ) values (p_organization_id,p_operation_id,p_actor_user_id,p_fields)
  on conflict (organization_id,operation_id) do nothing;
  get diagnostics v_count = row_count;

  if v_count = 0 then
    select * into v_existing from public.charger_create_operations
    where organization_id=p_organization_id and operation_id=p_operation_id
    for update;
    if not found then raise exception 'Operation not found after concurrent write'; end if;
    if v_existing.actor_user_id is distinct from p_actor_user_id
      or v_existing.request_payload is distinct from p_fields then
      raise exception 'Operation ID already used with different request' using errcode='23505';
    end if;
    select c.asset_code into v_code from public.chargers c
      where c.id = v_existing.charger_id and c.organization_id=p_organization_id;
    if v_code is null then
      raise exception 'Original operation did not complete' using errcode='23514';
    end if;
    return jsonb_build_object(
      'id',v_existing.charger_id,'asset_code',v_code,
      'row_version',1,'replayed',true
    );
  end if;

  -- One serialized counter update per organization; no two online clients
  -- can allocate the same asset_code.
  insert into public.asset_counters(organization_id,last_seq)
  values (p_organization_id,1)
  on conflict (organization_id) do update
  set last_seq = public.asset_counters.last_seq + 1
  returning last_seq into v_sequence;

  v_code := 'CHG-' || case when length(v_sequence::text) <= 4
    then lpad(v_sequence::text,4,'0') else v_sequence::text end;
  v_charger_id := gen_random_uuid();
  insert into public.chargers (
    id,organization_id,asset_code,brand,model,serial_number,charger_type,
    voltage,current,notes,row_version,created_by
  ) values (
    v_charger_id,p_organization_id,v_code,v_brand,v_model,v_serial,v_type,
    v_voltage,v_current,v_notes,1,p_actor_user_id
  );
  insert into public.charger_events(
    id,organization_id,charger_id,event_type,actor_user_id,details
  ) values (
    gen_random_uuid(),p_organization_id,v_charger_id,'created',
    p_actor_user_id,'Registered through online DCMS Pilot'
  );
  update public.charger_create_operations
    set charger_id=v_charger_id
    where organization_id=p_organization_id and operation_id=p_operation_id;

  return jsonb_build_object(
    'id',v_charger_id,'asset_code',v_code,'row_version',1,'replayed',false
  );
end;
$function$;

revoke all on function public.dcms_register_charger_pilot(uuid,uuid,uuid,jsonb)
  from public,anon,authenticated;
grant execute on function public.dcms_register_charger_pilot(uuid,uuid,uuid,jsonb)
  to service_role;
