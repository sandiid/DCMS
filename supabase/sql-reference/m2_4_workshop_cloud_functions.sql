-- DCMS workshop Supabase source/reference snapshot, 2026-11-29.
-- Already applied to project liokietykricwhdgohsd through migrations.
-- Do NOT reapply this file directly to the live project.
-- Migrations on remote project:
--   20261129055031_dcms_workshop_cloud_crud_secure_atomic
--   20261129055235_dcms_workshop_private_photo_upload_and_audit
--   20261129055337_dcms_workshop_excel_atomic_import_idempotency
--   20261129055459_dcms_legacy_sqlite_snapshot_import_and_photo_reconciliation
--   20261129055916_dcms_block_operational_writes_during_legacy_photo_cutover
-- Tables defined in those migrations:
-- charger_import_operations; dcms_legacy_migrations; charger_create_operations
-- (last is shared with the pilot). All have RLS and client write grants revoked.
-- Storage: charger-photos private with organization+charger-scoped INSERT/SELECT policies.
-- Each function below is SECURITY INVOKER (PostgreSQL default) and EXECUTE
-- must be granted ONLY to service_role; never authenticated/anon.
-- Restore/rebuild by pulling remote Supabase migrations and validating all
-- grants, triggers, policies, tables and dependencies, not by running this alone.

-- public.dcms_workshop_command(uuid,text,uuid,jsonb,uuid)
CREATE OR REPLACE FUNCTION public.dcms_workshop_command(p_actor uuid, p_action text, p_org uuid, p_payload jsonb, p_operation uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_name text;
  v_id uuid;
  v_old public.chargers%rowtype;
  v_code text;
  v_counter bigint;
  v_previous public.charger_create_operations%rowtype;
  v_count integer;
  v_result jsonb;
  v_fields jsonb;
  v_field text;
  v_brand text;
  v_model text;
  v_serial text;
  v_type text;
  v_notes text;
  v_volt numeric;
  v_amp numeric;
  v_owner uuid;
  v_location uuid;
  v_version bigint;
  v_changed boolean;
  v_owner_changed boolean;
  v_location_changed boolean;
begin
  if p_actor is null or p_org is null or p_payload is null
    or jsonb_typeof(p_payload) <> 'object' then
    raise exception 'Malformed request' using errcode='22023';
  end if;
  select o.name into v_name from public.organizations o where o.id=p_org;
  if v_name is distinct from 'DCMS Workshop' then
    raise exception 'Only DCMS Workshop is supported' using errcode='42501';
  end if;
  select m.role into v_role from public.organization_members m
  where m.organization_id=p_org and m.user_id=p_actor and m.is_active;
  if v_role not in ('technician','supervisor','admin') or v_role is null then
    raise exception 'No active verified membership' using errcode='42501';
  end if;

  if exists(select 1 from public.dcms_legacy_migrations where organization_id=p_org and status='pending_photos') then
    raise exception 'Complete legacy photo migration before workshop writes' using errcode='42501';
  end if;

  if p_action in ('add_owner','add_location') then
    if p_action='add_owner' and v_role not in ('supervisor','admin') then
      raise exception 'Only Supervisor/Admin may add owners' using errcode='42501';
    end if;
    v_name := btrim(coalesce(p_payload->>'name',''));
    v_type := p_payload->>'type';
    if length(v_name) not between 1 and 100 then
      raise exception 'Invalid catalog name' using errcode='22023';
    end if;
    if (p_action='add_owner' and v_type not in ('company','customer'))
      or (p_action='add_location' and v_type not in ('workshop','customer_site','internal','other')) then
      raise exception 'Invalid catalog type' using errcode='22023';
    end if;
    if p_action='add_owner' then
      select id into v_id from public.owners where organization_id=p_org
       and lower(name)=lower(v_name) and owner_type=v_type limit 1;
      if v_id is null then
        v_id:=gen_random_uuid();
        insert into public.owners(id,organization_id,name,owner_type)
          values(v_id,p_org,v_name,v_type);
      end if;
    else
      select id into v_id from public.locations where organization_id=p_org
       and lower(name)=lower(v_name) and location_type=v_type limit 1;
      if v_id is null then
        v_id:=gen_random_uuid();
        insert into public.locations(id,organization_id,name,location_type)
          values(v_id,p_org,v_name,v_type);
      end if;
    end if;
    return jsonb_build_object('id',v_id,'name',v_name,'type',v_type);
  end if;
  if p_action not in ('create','update') then
    raise exception 'Unsupported workshop command' using errcode='22023';
  end if;

  for v_field in select jsonb_object_keys(p_payload) loop
    if v_field not in ('id','expected_row_version','brand','model','serial_number',
         'charger_type','notes','voltage','current','owner_id','location_id') then
      raise exception 'Unexpected field' using errcode='22023';
    end if;
  end loop;
  v_brand:=btrim(coalesce(p_payload->>'brand',''));
  v_model:=nullif(btrim(coalesce(p_payload->>'model','')),'');
  v_serial:=nullif(btrim(coalesce(p_payload->>'serial_number','')),'');
  v_type:=nullif(btrim(coalesce(p_payload->>'charger_type','')),'');
  v_notes:=nullif(btrim(coalesce(p_payload->>'notes','')),'');
  if length(v_brand) not between 1 and 160
    or length(coalesce(v_model,''))>160
    or length(coalesce(v_serial,''))>160
    or length(coalesce(v_type,''))>80
    or length(coalesce(v_notes,''))>2000 then
    raise exception 'Invalid charger field length' using errcode='22023';
  end if;
  if (p_payload ? 'voltage' and jsonb_typeof(p_payload->'voltage') not in ('number','null'))
    or (p_payload ? 'current' and jsonb_typeof(p_payload->'current') not in ('number','null')) then
    raise exception 'Voltage/current must be numeric' using errcode='22023';
  end if;
  v_volt:=(p_payload->>'voltage')::numeric;
  v_amp:=(p_payload->>'current')::numeric;
  if (v_volt is not null and (v_volt<=0 or v_volt>999999999.999))
    or (v_amp is not null and (v_amp<=0 or v_amp>999999999.999)) then
    raise exception 'Voltage/current out of range' using errcode='22023';
  end if;
  v_owner:=nullif(p_payload->>'owner_id','')::uuid;
  v_location:=nullif(p_payload->>'location_id','')::uuid;
  if v_owner is not null and not exists(
    select 1 from public.owners where organization_id=p_org and id=v_owner
  ) then raise exception 'Owner not in workshop' using errcode='23503'; end if;
  if v_location is not null and not exists(
    select 1 from public.locations where organization_id=p_org and id=v_location
  ) then raise exception 'Location not in workshop' using errcode='23503'; end if;

  if p_action='create' then
    if p_operation is null then raise exception 'operation_id required' using errcode='22023'; end if;
    if p_payload ? 'id' or p_payload ? 'expected_row_version' then
      raise exception 'Cannot choose charger identity' using errcode='22023';
    end if;
    if v_owner is not null and v_role='technician' then
      raise exception 'Technician cannot assign owner' using errcode='42501';
    end if;
    insert into public.charger_create_operations(
       organization_id, operation_id, actor_user_id, request_payload
    ) values (p_org,p_operation,p_actor,p_payload)
      on conflict (organization_id,operation_id) do nothing;
    get diagnostics v_count=row_count;
    if v_count=0 then
      select * into v_previous from public.charger_create_operations
      where organization_id=p_org and operation_id=p_operation for update;
      if not found or v_previous.actor_user_id is distinct from p_actor
        or v_previous.request_payload is distinct from p_payload then
        raise exception 'operation conflict' using errcode='23505';
      end if;
      select asset_code into v_code from public.chargers
       where id=v_previous.charger_id and organization_id=p_org;
      if v_code is null then raise exception 'Incomplete prior operation'; end if;
      return jsonb_build_object('id',v_previous.charger_id,'asset_code',v_code,'row_version',1,'replayed',true);
    end if;
    insert into public.asset_counters(organization_id,last_seq)
    values(p_org,1)
    on conflict(organization_id) do update set last_seq=public.asset_counters.last_seq+1
      returning last_seq into v_counter;
    v_code:='CHG-'||case when length(v_counter::text)<4 then lpad(v_counter::text,4,'0') else v_counter::text end;
    v_id:=gen_random_uuid();
    insert into public.chargers(id,organization_id,asset_code,brand,model,
      serial_number,charger_type,voltage,current,notes,owner_id,location_id,created_by)
    values(v_id,p_org,v_code,v_brand,v_model,v_serial,v_type,v_volt,v_amp,v_notes,v_owner,v_location,p_actor);
    insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_id,'created',p_actor,'Registered via DCMS Cloud');
    update public.charger_create_operations set charger_id=v_id
      where organization_id=p_org and operation_id=p_operation;
    return jsonb_build_object('id',v_id,'asset_code',v_code,'row_version',1,'replayed',false);
  end if;

  -- Optimistic locking: lock row, check submitted version from edit-form load.
  if not p_payload ? 'id' or not p_payload ? 'expected_row_version' then
    raise exception 'ID and version required' using errcode='22023';
  end if;
  v_id:=(p_payload->>'id')::uuid;
  v_version:=(p_payload->>'expected_row_version')::bigint;
  select * into v_old from public.chargers where id=v_id and organization_id=p_org for update;
  if not found then raise exception 'Charger not found' using errcode='P0002'; end if;
  if v_version is distinct from v_old.row_version then
    raise exception 'Stale charger row version' using errcode='40001';
  end if;
  if v_role='technician' and v_owner is distinct from v_old.owner_id then
    raise exception 'Technician cannot change ownership' using errcode='42501';
  end if;
  v_owner_changed := v_owner is distinct from v_old.owner_id;
  v_location_changed := v_location is distinct from v_old.location_id;
  v_changed := v_brand is distinct from v_old.brand
    or v_model is distinct from v_old.model
    or v_serial is distinct from v_old.serial_number
    or v_type is distinct from v_old.charger_type
    or v_volt is distinct from v_old.voltage
    or v_amp is distinct from v_old.current
    or v_notes is distinct from v_old.notes
    or v_owner_changed or v_location_changed;
  if not v_changed then
    return jsonb_build_object('id',v_old.id,'asset_code',v_old.asset_code,'row_version',v_old.row_version,'unchanged',true);
  end if;
  update public.chargers set
    brand=v_brand,model=v_model,serial_number=v_serial,
    charger_type=v_type,voltage=v_volt,current=v_amp,notes=v_notes,
    owner_id=v_owner,location_id=v_location,
    row_version=row_version+1, updated_at=now()
  where id=v_id and organization_id=p_org
    returning row_version into v_version;
  insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
    values(gen_random_uuid(),p_org,v_id,'updated',p_actor,'Specifications updated in cloud');
  if v_owner_changed then
    insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_id,'ownership_changed',p_actor,'Owner changed in cloud');
  end if;
  if v_location_changed then
    insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_id,'location_changed',p_actor,'Location changed in cloud');
  end if;
  return jsonb_build_object('id',v_id,'asset_code',v_old.asset_code,'row_version',v_version,'unchanged',false);
end;
$function$;

-- public.dcms_workshop_import_xlsx(uuid,uuid,uuid,jsonb)
CREATE OR REPLACE FUNCTION public.dcms_workshop_import_xlsx(p_actor uuid, p_org uuid, p_operation uuid, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_member text;
 v_existing public.charger_import_operations%rowtype;
 v_row jsonb;
 v_count integer;
 v_added integer:=0;
 v_skipped integer:=0;
 v_brand text;
 v_model text;
 v_serial text;
 v_type text;
 v_notes text;
 v_volt numeric;
 v_amp numeric;
 v_isduplicate boolean;
 v_seq bigint;
 v_code text;
 v_id uuid;
 v_result jsonb;
begin
 if p_actor is null or p_org is null or p_operation is null or
    jsonb_typeof(p_rows)<>'array' or jsonb_array_length(p_rows) not between 1 and 500 then
   raise exception 'Invalid import payload' using errcode='22023';
 end if;
 if not exists(select 1 from public.organizations where id=p_org and name='DCMS Workshop') then
   raise exception 'Not a workshop tenant' using errcode='42501';
 end if;
 select role into v_member from public.organization_members
   where user_id=p_actor and organization_id=p_org and is_active;
 if v_member not in ('supervisor','admin') or v_member is null then
   raise exception 'Supervisor/Admin permission required' using errcode='42501';
 end if;

 if exists(select 1 from public.dcms_legacy_migrations where organization_id=p_org and status='pending_photos') then
   raise exception 'Complete legacy migration before Excel import' using errcode='42501';
 end if;

 insert into public.charger_import_operations(
    organization_id,operation_id,actor_user_id,request_payload
 ) values (p_org,p_operation,p_actor,p_rows)
 on conflict(organization_id,operation_id) do nothing;
 get diagnostics v_count=row_count;
 if v_count=0 then
   select * into v_existing from public.charger_import_operations
   where organization_id=p_org and operation_id=p_operation for update;
   if v_existing.actor_user_id is distinct from p_actor
    or v_existing.request_payload is distinct from p_rows then
      raise exception 'Duplicate import operation ID with different payload' using errcode='23505';
   end if;
   return v_existing.result;
 end if;

 for v_row in select value from jsonb_array_elements(p_rows) loop
   if jsonb_typeof(v_row)<>'object' then raise exception 'Invalid import row' using errcode='22023'; end if;
   v_brand:=btrim(coalesce(v_row->>'brand',''));
   v_model:=nullif(btrim(coalesce(v_row->>'model','')),'');
   v_serial:=nullif(btrim(coalesce(v_row->>'serial_number','')),'');
   v_type:=nullif(btrim(coalesce(v_row->>'charger_type','')),'');
   v_notes:=nullif(btrim(coalesce(v_row->>'notes','')),'');
   if length(v_brand) not between 1 and 160
      or length(coalesce(v_model,''))>160
      or length(coalesce(v_serial,''))>160
      or length(coalesce(v_type,''))>80
      or length(coalesce(v_notes,''))>2000 then
      raise exception 'Invalid import row text length' using errcode='22023';
   end if;
   if (v_row ? 'voltage' and jsonb_typeof(v_row->'voltage') not in ('number','null'))
      or (v_row ? 'current' and jsonb_typeof(v_row->'current') not in ('number','null')) then
     raise exception 'Invalid numeric import columns' using errcode='22023';
   end if;
   v_volt:=(v_row->>'voltage')::numeric;
   v_amp:=(v_row->>'current')::numeric;
   if (v_volt is not null and (v_volt<=0 or v_volt>999999999.999))
      or (v_amp is not null and (v_amp<=0 or v_amp>999999999.999)) then
      raise exception 'Invalid voltage/current import' using errcode='22023';
   end if;
   v_isduplicate:=false;
   if v_serial is not null then
     select exists(select 1 from public.chargers c
        where c.organization_id=p_org
        and lower(btrim(c.brand))=lower(v_brand)
        and lower(btrim(c.serial_number))=lower(v_serial))
     into v_isduplicate;
   elsif v_model is not null and v_volt is not null and v_amp is not null then
     select exists(select 1 from public.chargers c
        where c.organization_id=p_org
        and lower(btrim(c.brand))=lower(v_brand)
        and lower(btrim(c.model))=lower(v_model)
        and c.voltage=v_volt and c.current=v_amp)
     into v_isduplicate;
   end if;
   if v_isduplicate then
     v_skipped:=v_skipped+1;
     continue;
   end if;
   insert into public.asset_counters(organization_id,last_seq)
      values(p_org,1)
      on conflict(organization_id) do update set last_seq=public.asset_counters.last_seq+1
      returning last_seq into v_seq;
   v_code:='CHG-'||case when length(v_seq::text)<4 then lpad(v_seq::text,4,'0') else v_seq::text end;
   v_id:=gen_random_uuid();
   insert into public.chargers(
     id,organization_id,asset_code,brand,model,serial_number,charger_type,
     voltage,current,notes,row_version,created_by
   ) values(v_id,p_org,v_code,v_brand,v_model,v_serial,v_type,v_volt,v_amp,v_notes,1,p_actor);
   insert into public.charger_events(
      id,organization_id,charger_id,event_type,actor_user_id,details
   ) values(gen_random_uuid(),p_org,v_id,'excel_imported',p_actor,'Registered via cloud Excel import');
   v_added:=v_added+1;
 end loop;
 v_result:=jsonb_build_object('inserted',v_added,'skipped_duplicates',v_skipped);
 update public.charger_import_operations set result=v_result
  where organization_id=p_org and operation_id=p_operation;
 return v_result;
end;
$function$;

-- public.dcms_attach_charger_photo(uuid,uuid,uuid,uuid,text,text,text)
CREATE OR REPLACE FUNCTION public.dcms_attach_charger_photo(p_actor uuid, p_org uuid, p_charger uuid, p_photo uuid, p_path text, p_source text, p_sha256 text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_size bigint;
 v_mime text;
 v_count integer;
begin
 if p_actor is null or p_org is null or p_charger is null or p_photo is null
   or p_path is null or p_source not in ('camera','gallery') then
   raise exception 'Invalid photo payload' using errcode='22023';
 end if;
 if p_sha256 is not null and p_sha256 !~ '^[0-9a-f]{64}$' then
   raise exception 'Invalid hash' using errcode='22023';
 end if;
 if not exists(
    select 1 from public.organization_members m
    join public.organizations o on o.id=m.organization_id
    where m.user_id=p_actor and m.organization_id=p_org
     and m.is_active and m.role in ('technician','supervisor','admin')
     and o.name='DCMS Workshop'
 ) then raise exception 'Access denied' using errcode='42501'; end if;
 if exists(select 1 from public.dcms_legacy_migrations where organization_id=p_org and status='pending_photos') then
   raise exception 'Complete legacy migration before new photo uploads' using errcode='42501';
 end if;

 if not exists(select 1 from public.chargers
   where id=p_charger and organization_id=p_org) then
   raise exception 'Charger not found' using errcode='P0002'; end if;
 if p_path !~ ('^'||p_org::text||'/'||p_charger::text||'/'||p_photo::text||'\.(jpg|jpeg|png|webp|heic)$') then
   raise exception 'Invalid storage path' using errcode='22023';
 end if;
 select (metadata->>'size')::bigint,metadata->>'mimetype'
 into v_size,v_mime
 from storage.objects where bucket_id='charger-photos' and name=p_path;
 if v_size is null or v_size<1 or v_size>10485760
   or v_mime not in ('image/jpeg','image/png','image/webp','image/heic') then
   raise exception 'Storage file is missing or invalid' using errcode='22023';
 end if;
 insert into public.charger_photos(
   id,organization_id,charger_id,storage_path,source,sha256,size_bytes
 ) values (p_photo,p_org,p_charger,p_path,p_source,p_sha256,v_size)
 on conflict (id) do nothing;
 get diagnostics v_count=row_count;
 if v_count=1 then
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
     values(gen_random_uuid(),p_org,p_charger,'photo_added',p_actor,'Photo uploaded to private cloud storage');
 end if;
 return jsonb_build_object('id',p_photo,'storage_path',p_path);
end;
$function$;

-- public.dcms_import_legacy_snapshot(uuid,uuid,jsonb)
CREATE OR REPLACE FUNCTION public.dcms_import_legacy_snapshot(p_actor uuid, p_org uuid, p_snapshot jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_hash text;
 v_old public.dcms_legacy_migrations%rowtype;
 v_owners integer;
 v_locations integer;
 v_chargers integer;
 v_events integer;
 v_photos integer;
 v_counter bigint;
 v_expected jsonb;
begin
 if p_actor is null or p_org is null or p_snapshot is null
   or jsonb_typeof(p_snapshot)<>'object' or length(p_snapshot::text)>2000000 then
   raise exception 'Invalid or too large migration snapshot' using errcode='22023';
 end if;
 if not exists(select 1 from public.organizations o
   join public.organization_members m on m.organization_id=o.id
   where o.id=p_org and o.name='DCMS Workshop'
     and m.user_id=p_actor and m.role='admin' and m.is_active) then
   raise exception 'Admin membership required' using errcode='42501';
 end if;
 if exists(select 1 from jsonb_object_keys(p_snapshot) as key
   where key not in ('owners','locations','chargers','events','photos','operators','counters')) then
   raise exception 'Unexpected snapshot field' using errcode='22023';
 end if;
 if jsonb_typeof(coalesce(p_snapshot->'owners','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'locations','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'chargers','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'events','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'photos','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'operators','[]'::jsonb))<>'array'
 or jsonb_typeof(coalesce(p_snapshot->'counters','[]'::jsonb))<>'array' then
   raise exception 'Snapshot table must be arrays' using errcode='22023';
 end if;
 v_owners:=jsonb_array_length(coalesce(p_snapshot->'owners','[]'::jsonb));
 v_locations:=jsonb_array_length(coalesce(p_snapshot->'locations','[]'::jsonb));
 v_chargers:=jsonb_array_length(coalesce(p_snapshot->'chargers','[]'::jsonb));
 v_events:=jsonb_array_length(coalesce(p_snapshot->'events','[]'::jsonb));
 v_photos:=jsonb_array_length(coalesce(p_snapshot->'photos','[]'::jsonb));
 if v_owners>5000 or v_locations>5000 or v_chargers>5000 or v_events>100000
   or v_photos>10000 then
   raise exception 'Snapshot contains too many records' using errcode='22023';
 end if;
 v_expected:=jsonb_build_object(
    'owners',v_owners,'locations',v_locations,
    'chargers',v_chargers,'events',v_events,'photos',v_photos
 );
 v_hash:=md5(p_snapshot::text);
 -- Lock this tenant to serialize one-time cutover decisions.
 perform 1 from public.organizations where id=p_org for update;
 select * into v_old from public.dcms_legacy_migrations
  where organization_id=p_org for update;
 if found then
   if v_old.snapshot_fingerprint is distinct from v_hash then
     raise exception 'This workshop already has a different migration snapshot' using errcode='23505';
   end if;
   return jsonb_build_object('status',v_old.status,'counts',v_old.expected_counts,'replayed',true);
 end if;
 if exists(select 1 from public.chargers where organization_id=p_org)
 or exists(select 1 from public.owners where organization_id=p_org)
 or exists(select 1 from public.locations where organization_id=p_org)
 or exists(select 1 from public.charger_events where organization_id=p_org)
 or exists(select 1 from public.charger_photos where organization_id=p_org) then
    raise exception 'Cloud Workshop is not empty. Migration refused to prevent duplicates'
      using errcode='23505';
 end if;

 insert into public.owners(id,organization_id,name,owner_type)
  select x.id,p_org,x.name,x.owner_type
  from jsonb_to_recordset(coalesce(p_snapshot->'owners','[]'::jsonb))
  as x(id uuid,name text,owner_type text);
 insert into public.locations(id,organization_id,name,location_type)
  select x.id,p_org,x.name,x.location_type
  from jsonb_to_recordset(coalesce(p_snapshot->'locations','[]'::jsonb))
  as x(id uuid,name text,location_type text);
 insert into public.chargers(
    id,organization_id,asset_code,owner_id,location_id,brand,model,
    serial_number,charger_type,voltage,current,notes,row_version,created_at,updated_at)
 select x.id,p_org,x.asset_code,x.owner_id,x.location_id,x.brand,x.model,
    x.serial_number,x.charger_type,x.voltage,x.current,x.notes,1,x.created_at,x.updated_at
 from jsonb_to_recordset(coalesce(p_snapshot->'chargers','[]'::jsonb))
 as x(id uuid,asset_code text,owner_id uuid,location_id uuid,brand text,
    model text,serial_number text,charger_type text,voltage numeric,
    current numeric,notes text,created_at timestamptz,updated_at timestamptz);
 insert into public.charger_events(
    id,organization_id,charger_id,event_type,legacy_operator_id,
    legacy_operator_name,occurred_at,details)
 select e.id,p_org,e.charger_id,e.event_type,e.operator_id,
    (select z.display_name from jsonb_to_recordset(coalesce(p_snapshot->'operators','[]'::jsonb))
     as z(id uuid,display_name text) where z.id=e.operator_id limit 1),
    e.occurred_at,e.details
 from jsonb_to_recordset(coalesce(p_snapshot->'events','[]'::jsonb))
 as e(id uuid,charger_id uuid,event_type text,operator_id uuid,
  occurred_at timestamptz,details text);
 insert into public.charger_photos(
    id,organization_id,charger_id,legacy_relative_path,source,created_at)
 select x.id,p_org,x.charger_id,x.relative_path,x.source,x.created_at
 from jsonb_to_recordset(coalesce(p_snapshot->'photos','[]'::jsonb))
 as x(id uuid,charger_id uuid,relative_path text,source text,created_at timestamptz);
 select greatest(
   coalesce((select max(substring(asset_code from 5)::bigint)
      from public.chargers where organization_id=p_org),0),
   coalesce((select max(seq) from jsonb_to_recordset(
      coalesce(p_snapshot->'counters','[]'::jsonb)) as q(seq bigint)),0)
 ) into v_counter;
 insert into public.asset_counters(organization_id,last_seq)
 values(p_org,v_counter)
 on conflict(organization_id) do update
   set last_seq=greatest(public.asset_counters.last_seq,excluded.last_seq);
 insert into public.dcms_legacy_migrations(
   organization_id,actor_user_id,snapshot_fingerprint,
   expected_counts,expected_photos,status,completed_at)
 values(p_org,p_actor,v_hash,v_expected,v_photos,
   case when v_photos=0 then 'complete' else 'pending_photos' end,
   case when v_photos=0 then now() else null end);
 return jsonb_build_object(
    'status',case when v_photos=0 then 'complete' else 'pending_photos' end,
    'counts',v_expected,'replayed',false
 );
end;
$function$;

-- public.dcms_finalize_legacy_photo(uuid,uuid,uuid,text,text)
CREATE OR REPLACE FUNCTION public.dcms_finalize_legacy_photo(p_actor uuid, p_org uuid, p_photo uuid, p_storage_path text, p_sha256 text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
 v_photo public.charger_photos%rowtype;
 v_size bigint;
 v_mime text;
begin
 if p_actor is null or p_org is null or p_photo is null
  or p_storage_path is null or p_sha256 !~ '^[0-9a-f]{64}$' then
    raise exception 'Invalid photo' using errcode='22023';
 end if;
 if not exists(select 1 from public.organization_members m
   where m.user_id=p_actor and m.organization_id=p_org
     and m.role='admin' and m.is_active) then
    raise exception 'Admin required' using errcode='42501';
 end if;
 select * into v_photo from public.charger_photos
  where organization_id=p_org and id=p_photo for update;
 if not found then raise exception 'Photo unknown' using errcode='P0002'; end if;
 if not exists(select 1 from public.dcms_legacy_migrations
   where organization_id=p_org) then
   raise exception 'No migration found' using errcode='23514';
 end if;
 if p_storage_path !~ ('^'||p_org::text||'/'||v_photo.charger_id::text||'/'||
     p_photo::text||'\.(jpg|jpeg|png|webp|heic)$') then
   raise exception 'Invalid private storage path' using errcode='22023'; end if;
 select (metadata->>'size')::bigint,metadata->>'mimetype'
 into v_size,v_mime from storage.objects
 where bucket_id='charger-photos' and name=p_storage_path;
 if v_size is null or v_size<1 or v_size>10485760
  or v_mime not in ('image/jpeg','image/png','image/webp','image/heic') then
   raise exception 'Photo not uploaded or invalid' using errcode='22023'; end if;
 if v_photo.storage_path is not null
  and (v_photo.storage_path<>p_storage_path or v_photo.sha256<>p_sha256) then
   raise exception 'Existing photo hash/path differ' using errcode='23505'; end if;
 update public.charger_photos set
   storage_path=p_storage_path,sha256=p_sha256,size_bytes=v_size
   where organization_id=p_org and id=p_photo;
 return jsonb_build_object('photo_id',p_photo,'ok',true);
end;
$function$;

-- public.dcms_complete_legacy_migration(uuid,uuid)
CREATE OR REPLACE FUNCTION public.dcms_complete_legacy_migration(p_actor uuid, p_org uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_status public.dcms_legacy_migrations%rowtype;v_ready integer;
begin
 if not exists(select 1 from public.organization_members
   where user_id=p_actor and organization_id=p_org
    and role='admin' and is_active) then
   raise exception 'Admin required' using errcode='42501'; end if;
 select * into v_status from public.dcms_legacy_migrations
 where organization_id=p_org for update;
 if not found then raise exception 'Migration not found' using errcode='P0002'; end if;
 select count(*) into v_ready from public.charger_photos
   where organization_id=p_org and storage_path is not null;
 if v_ready<>v_status.expected_photos then
   raise exception 'Migration photos incomplete' using errcode='23514'; end if;
 if (select count(*) from public.owners where organization_id=p_org)
       <> (v_status.expected_counts->>'owners')::integer
   or (select count(*) from public.locations where organization_id=p_org)
       <> (v_status.expected_counts->>'locations')::integer
   or (select count(*) from public.chargers where organization_id=p_org)
       <> (v_status.expected_counts->>'chargers')::integer
   or (select count(*) from public.charger_events where organization_id=p_org)
       <> (v_status.expected_counts->>'events')::integer then
    raise exception 'Migration counts no longer match' using errcode='23514'; end if;
 update public.dcms_legacy_migrations set status='complete',completed_at=now()
 where organization_id=p_org;
 return jsonb_build_object('status','complete','photos',v_ready,'counts',v_status.expected_counts);
end;
$function$;

-- Ensure execution grants remain restricted after restoring on a new DB.
revoke all on function public.dcms_workshop_command(uuid,text,uuid,jsonb,uuid) from public,anon,authenticated;
grant execute on function public.dcms_workshop_command(uuid,text,uuid,jsonb,uuid) to service_role;
revoke all on function public.dcms_workshop_import_xlsx(uuid,uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.dcms_workshop_import_xlsx(uuid,uuid,uuid,jsonb) to service_role;
revoke all on function public.dcms_attach_charger_photo(uuid,uuid,uuid,uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.dcms_attach_charger_photo(uuid,uuid,uuid,uuid,text,text,text) to service_role;
revoke all on function public.dcms_import_legacy_snapshot(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.dcms_import_legacy_snapshot(uuid,uuid,jsonb) to service_role;
revoke all on function public.dcms_finalize_legacy_photo(uuid,uuid,uuid,text,text) from public,anon,authenticated;
grant execute on function public.dcms_finalize_legacy_photo(uuid,uuid,uuid,text,text) to service_role;
revoke all on function public.dcms_complete_legacy_migration(uuid,uuid) from public,anon,authenticated;
grant execute on function public.dcms_complete_legacy_migration(uuid,uuid) to service_role;
