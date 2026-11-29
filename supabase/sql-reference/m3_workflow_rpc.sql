
-- M3 operational commands, service_role-only. All actions are idempotent.
create or replace function public.dcms_workflow_command(
 p_actor uuid,p_org uuid,p_action text,p_payload jsonb,p_operation uuid
) returns jsonb
language plpgsql volatile security invoker
set search_path=''
as $$
declare
 v_role text;
 v_inserted integer;
 v_prev public.dcms_workflow_operations%rowtype;
 v_id uuid;
 v_charger uuid;
 v_component uuid;
 v_source uuid;
 v_dest uuid;
 v_shortage uuid;
 v_owner uuid;
 v_actorname text;
 v_result jsonb;
 v_quantity integer;
 v_status text;
 v_prior text;
 v_priority text;
 v_title text;
 v_notes text;
 v_name text;
 v_part text;
 v_latest public.charger_inspections%rowtype;
 v_repair public.charger_repairs%rowtype;
 v_purchase public.purchase_requests%rowtype;
 v_componentrow public.components%rowtype;
 v_charger_owner uuid;
begin
 if p_actor is null or p_org is null or p_operation is null
   or p_payload is null or jsonb_typeof(p_payload)<>'object'
   or length(p_payload::text)>8192 then
   raise exception 'Invalid operation request' using errcode='22023';
 end if;
 if not exists(select 1 from public.organizations
      where id=p_org and name='DCMS Workshop') then
   raise exception 'Unsupported organization' using errcode='42501';
 end if;
 select role into v_role from public.organization_members
   where organization_id=p_org and user_id=p_actor and is_active;
 if v_role is null or v_role not in ('technician','supervisor','admin') then
   raise exception 'Active membership required' using errcode='42501';
 end if;
 if exists(select 1 from public.dcms_legacy_migrations
   where organization_id=p_org and status='pending_photos') then
   raise exception 'Complete migration before workflow changes' using errcode='42501';
 end if;

 insert into public.dcms_workflow_operations(
   organization_id,operation_id,actor_user_id,action,request_payload
 ) values(p_org,p_operation,p_actor,p_action,p_payload)
 on conflict(organization_id,operation_id) do nothing;
 get diagnostics v_inserted=row_count;
 if v_inserted=0 then
   select * into v_prev from public.dcms_workflow_operations
    where organization_id=p_org and operation_id=p_operation for update;
   if not found or v_prev.actor_user_id is distinct from p_actor
     or v_prev.action is distinct from p_action
     or v_prev.request_payload is distinct from p_payload then
     raise exception 'Operation ID reused with different request' using errcode='23505';
   end if;
   if v_prev.result is null then raise exception 'Incomplete operation';end if;
   return v_prev.result || jsonb_build_object('replayed',true);
 end if;

 v_notes:=nullif(btrim(coalesce(p_payload->>'notes','')),'');
 if length(coalesce(v_notes,''))>2000 then
   raise exception 'Notes too long' using errcode='22023';
 end if;
 if p_action in ('inspect','set_readiness','repair_open','shortage_report') then
   v_charger:=(p_payload->>'charger_id')::uuid;
   if v_charger is null or not exists(select 1 from public.chargers
       where organization_id=p_org and id=v_charger) then
     raise exception 'Charger not in this organization' using errcode='23503';
   end if;
 end if;


 -- Serialize readiness-sensitive workflows through the charger row lock.
 -- Without this, a concurrent repair could race a Ready-for-Use decision.
 if p_action='repair_status' then
   select r.charger_id into v_charger from public.charger_repairs r
     where r.organization_id=p_org and r.id=(p_payload->>'repair_id')::uuid;
 elsif p_action='shortage_resolve' then
   select s.charger_id into v_charger from public.component_shortages s
     where s.organization_id=p_org and s.id=(p_payload->>'shortage_id')::uuid;
 end if;
 if v_charger is not null then
   perform 1 from public.chargers c
      where c.organization_id=p_org and c.id=v_charger for update;
   if not found then raise exception 'Charger not found' using errcode='P0002';end if;
 end if;

 if p_action='inspect' then
   v_status:=p_payload->>'result';
   v_name:=nullif(btrim(coalesce(p_payload->>'battery_type','')),'');
   v_title:=nullif(btrim(coalesce(p_payload->>'procedure_reference','')),'');
   v_quantity:=nullif(p_payload->>'duration_minutes','')::integer;
   if v_status not in ('pass','fail','incomplete') or v_status is null
    or length(coalesce(v_name,''))>160 or length(coalesce(v_title,''))>160
    or (v_status='pass' and (
      p_payload->>'compatibility_confirmed' is distinct from 'true'
      or v_quantity is null or v_quantity<1
      or length(coalesce(v_title,''))<3)) then
      raise exception 'PASS requires verified compatibility, procedure and duration'
        using errcode='22023';
   end if;
   v_id:=gen_random_uuid();
   insert into public.charger_inspections(
     id,organization_id,charger_id,result,battery_type,compatibility_confirmed,
     procedure_reference,duration_minutes,measured_voltage,measured_current,
     notes,inspected_by
   ) values (
     v_id,p_org,v_charger,v_status,v_name,
     coalesce((p_payload->>'compatibility_confirmed')::boolean,false),
     v_title,v_quantity,
     nullif(p_payload->>'measured_voltage','')::numeric,
     nullif(p_payload->>'measured_current','')::numeric,
     v_notes,p_actor
   );
   -- A new FAIL / incomplete test revokes an earlier Ready status.
   if v_status<>'pass' then
     update public.charger_readiness
       set status='not_ready',
       review_notes='Status otomatis ditahan karena hasil inspeksi terbaru',
       reviewed_by=p_actor,reviewed_at=now()
       where organization_id=p_org and charger_id=v_charger
         and status='ready_for_use';
   end if;
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_charger,'inspection_recorded',p_actor,
        'Inspection result: '||v_status);
   v_result:=jsonb_build_object('id',v_id,'result',v_status);
 elsif p_action='set_readiness' then
   if v_role not in ('supervisor','admin') then
     raise exception 'Supervisor/Admin review required' using errcode='42501';
   end if;
   v_status:=p_payload->>'status';
   if v_status is null or v_status not in ('not_ready','hold','ready_for_use') then
     raise exception 'Readiness state is invalid' using errcode='22023';
   end if;
   if v_status='ready_for_use' then
     select * into v_latest from public.charger_inspections
       where organization_id=p_org and charger_id=v_charger
       order by inspected_at desc,id desc limit 1;
     if not found or v_latest.result<>'pass' or not v_latest.compatibility_confirmed then
       raise exception 'Latest inspection must be PASS before release' using errcode='23514';
     end if;
     if exists(select 1 from public.charger_repairs
          where organization_id=p_org and charger_id=v_charger
          and status not in ('completed','cancelled')) then
       raise exception 'Unfinished repairs block readiness' using errcode='23514';
     end if;
     if exists(select 1 from public.component_shortages
          where organization_id=p_org and charger_id=v_charger
          and status not in ('resolved','cancelled')) then
       raise exception 'Open component shortage blocks readiness' using errcode='23514';
     end if;
     if exists(select 1 from public.charger_repairs
          where organization_id=p_org and charger_id=v_charger
          and status='completed' and updated_at>v_latest.inspected_at) then
       raise exception 'Retest charger after the latest completed repair' using errcode='23514';
     end if;
     if length(coalesce(v_notes,''))<3 then
       raise exception 'Release justification is required' using errcode='22023';
     end if;
   end if;
   insert into public.charger_readiness(
     organization_id,charger_id,status,review_notes,reviewed_by
   ) values(p_org,v_charger,v_status,v_notes,p_actor)
   on conflict(organization_id,charger_id) do update
    set status=excluded.status,review_notes=excluded.review_notes,
        reviewed_by=excluded.reviewed_by,reviewed_at=now();
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_charger,'readiness_reviewed',p_actor,
        'Readiness: '||v_status);
   v_result:=jsonb_build_object('charger_id',v_charger,'status',v_status);
 elsif p_action='repair_open' then
   v_title:=btrim(coalesce(p_payload->>'title',''));
   v_priority:=coalesce(p_payload->>'priority','normal');
   if length(v_title) not between 3 and 160
      or v_priority not in ('low','normal','high','critical') then
     raise exception 'Invalid repair title or priority' using errcode='22023';
   end if;
   v_id:=gen_random_uuid();
   insert into public.charger_repairs(
     id,organization_id,charger_id,title,description,priority,opened_by,updated_by
   ) values(v_id,p_org,v_charger,v_title,v_notes,v_priority,p_actor,p_actor);
   update public.charger_readiness set status='not_ready',
       review_notes='Perbaikan baru telah dibuka',reviewed_by=p_actor,reviewed_at=now()
      where organization_id=p_org and charger_id=v_charger and status='ready_for_use';
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_charger,'repair_opened',p_actor,'Repair: '||v_title);
   v_result:=jsonb_build_object('id',v_id,'status','open');
 elsif p_action='repair_status' then
   v_id:=(p_payload->>'repair_id')::uuid;
   v_status:=p_payload->>'status';
   if v_role not in ('supervisor','admin') or
       v_status not in ('diagnosing','in_progress','waiting_parts','completed','cancelled') then
     raise exception 'Supervisor/Admin and valid repair status required' using errcode='42501';
   end if;
   select * into v_repair from public.charger_repairs
     where organization_id=p_org and id=v_id for update;
   if not found then raise exception 'Repair not found' using errcode='P0002'; end if;
   if v_repair.status in ('completed','cancelled') then
     raise exception 'Closed repair cannot be reopened' using errcode='23514';
   end if;
   if v_status='completed' and exists(select 1 from public.component_shortages
       where organization_id=p_org and charger_id=v_repair.charger_id
         and status not in ('resolved','cancelled')) then
     raise exception 'Resolve component shortages before closing repair' using errcode='23514';
   end if;
   update public.charger_repairs set status=v_status,updated_by=p_actor,
     updated_at=now(),closed_at=case when v_status in ('completed','cancelled')
       then now() else null end
     where organization_id=p_org and id=v_id;
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_repair.charger_id,'repair_status',p_actor,
        'Repair changed to: '||v_status);
   v_result:=jsonb_build_object('id',v_id,'status',v_status);
 elsif p_action='component_add' then
   if v_role not in ('supervisor','admin') then
     raise exception 'Supervisor/Admin required for parts catalog' using errcode='42501'; end if;
   v_part:=btrim(coalesce(p_payload->>'part_number',''));
   v_name:=btrim(coalesce(p_payload->>'name',''));
   v_title:=btrim(coalesce(p_payload->>'category','other'));
   v_owner:=nullif(p_payload->>'owner_id','')::uuid;
   if length(v_part) not between 1 and 100 or length(v_name) not between 2 and 160
      or length(v_title) not between 1 and 80 then
     raise exception 'Invalid part catalog fields' using errcode='22023';end if;
   if v_owner is not null and not exists(select 1 from public.owners
       where id=v_owner and organization_id=p_org) then
     raise exception 'Component owner not found' using errcode='23503';end if;
   v_id:=gen_random_uuid();
   insert into public.components(
     id,organization_id,owner_id,part_number,name,category,specifications,created_by
   ) values(v_id,p_org,v_owner,v_part,v_name,v_title,v_notes,p_actor);
   v_result:=jsonb_build_object('id',v_id,'part_number',v_part);
 elsif p_action='stock_receive' then
   if v_role not in ('supervisor','admin') then
     raise exception 'Supervisor/Admin required for stock changes' using errcode='42501';end if;
   v_component:=(p_payload->>'component_id')::uuid;
   v_dest:=(p_payload->>'location_id')::uuid;
   v_quantity:=(p_payload->>'quantity')::integer;
   if v_quantity is null or v_quantity not between 1 and 1000000 then
      raise exception 'Invalid stock quantity' using errcode='22023';end if;
   if not exists(select 1 from public.components where id=v_component and organization_id=p_org)
     or not exists(select 1 from public.locations where id=v_dest and organization_id=p_org) then
     raise exception 'Component/location not in organization' using errcode='23503';end if;
   if length(coalesce(v_notes,''))<3 then
     raise exception 'Stock receipt must have a source/reason note' using errcode='22023';end if;
   insert into public.component_stock(organization_id,component_id,location_id,quantity)
    values(p_org,v_component,v_dest,v_quantity)
    on conflict(organization_id,component_id,location_id) do update
      set quantity=public.component_stock.quantity+excluded.quantity,updated_at=now();
   v_result:=jsonb_build_object('component_id',v_component,'received',v_quantity);
 elsif p_action='shortage_report' then
   v_component:=nullif(p_payload->>'component_id','')::uuid;
   v_quantity:=(p_payload->>'required_quantity')::integer;
   v_name:=btrim(coalesce(p_payload->>'requested_name',''));
   if v_quantity is null or v_quantity not between 1 and 1000000 or
     length(v_name) not between 2 and 160 then
     raise exception 'Invalid shortage details' using errcode='22023';end if;
   if v_component is not null and not exists(select 1 from public.components
       where id=v_component and organization_id=p_org) then
      raise exception 'Component not in organization' using errcode='23503';end if;
   v_id:=gen_random_uuid();
   insert into public.component_shortages(
     id,organization_id,charger_id,component_id,requested_name,
     required_quantity,notes,reported_by
   ) values(v_id,p_org,v_charger,v_component,v_name,v_quantity,v_notes,p_actor);
   update public.charger_readiness set status='not_ready',
       review_notes='Komponen charger masih kurang',reviewed_by=p_actor,reviewed_at=now()
     where organization_id=p_org and charger_id=v_charger and status='ready_for_use';
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
     values(gen_random_uuid(),p_org,v_charger,'component_shortage',p_actor,v_name);
   v_result:=jsonb_build_object('id',v_id,'status','open');
 elsif p_action='shortage_resolve' then
   if v_role not in ('supervisor','admin') then
      raise exception 'Supervisor/Admin required to resolve shortages' using errcode='42501';end if;
   v_id:=(p_payload->>'shortage_id')::uuid;
   v_status:=p_payload->>'status';
   if v_status not in ('ordered','resolved','cancelled') then
      raise exception 'Invalid shortage status' using errcode='22023';end if;
   select charger_id,status into v_charger,v_prior
      from public.component_shortages where organization_id=p_org and id=v_id for update;
   if v_charger is null then raise exception 'Shortage not found' using errcode='P0002';end if;
   if v_prior in ('resolved','cancelled') then
     raise exception 'Shortage already closed' using errcode='23514';end if;
   update public.component_shortages
    set status=v_status,resolved_by=case when v_status in ('resolved','cancelled') then p_actor else null end,
      resolved_at=case when v_status in ('resolved','cancelled') then now() else null end
    where id=v_id and organization_id=p_org;
   insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
     values(gen_random_uuid(),p_org,v_charger,'shortage_status',p_actor,v_status);
   v_result:=jsonb_build_object('id',v_id,'status',v_status);
 elsif p_action='transfer' then
   if v_role not in ('supervisor','admin') then
      raise exception 'Supervisor/Admin must approve transfer' using errcode='42501';end if;
   if p_payload->>'compatibility_verified' is distinct from 'true' then
      raise exception 'Documented compatibility confirmation required' using errcode='23514';end if;
   v_component:=(p_payload->>'component_id')::uuid;
   v_source:=(p_payload->>'from_location_id')::uuid;
   v_dest:=(p_payload->>'to_location_id')::uuid;
   v_charger:=nullif(p_payload->>'charger_id','')::uuid;
   v_quantity:=(p_payload->>'quantity')::integer;
   v_notes:=btrim(coalesce(p_payload->>'reason',''));
   if v_quantity is null or v_quantity not between 1 and 1000000
      or v_source is null or v_dest is null or v_source=v_dest
      or length(v_notes) not between 3 and 2000 then
      raise exception 'Invalid transfer quantity, location or reason' using errcode='22023';end if;
   select * into v_componentrow from public.components
      where id=v_component and organization_id=p_org;
   if not found then raise exception 'Component not in organization' using errcode='23503';end if;
   if not exists(select 1 from public.locations where id=v_dest and organization_id=p_org) then
      raise exception 'Destination is invalid' using errcode='23503';end if;
   if v_charger is not null then
     select owner_id into v_charger_owner from public.chargers
       where id=v_charger and organization_id=p_org;
     if not found or (v_componentrow.owner_id is not null and
       v_componentrow.owner_id is distinct from v_charger_owner) then
       raise exception 'Component ownership incompatible with target charger'
         using errcode='42501';
     end if;
   end if;
   update public.component_stock
      set quantity=quantity-v_quantity,updated_at=now()
      where organization_id=p_org and component_id=v_component
        and location_id=v_source and quantity>=v_quantity;
   get diagnostics v_inserted=row_count;
   if v_inserted=0 then
      raise exception 'Insufficient source stock' using errcode='23514';end if;
   insert into public.component_stock(organization_id,component_id,location_id,quantity)
      values(p_org,v_component,v_dest,v_quantity)
     on conflict(organization_id,component_id,location_id) do update
       set quantity=public.component_stock.quantity+excluded.quantity,updated_at=now();
   v_id:=gen_random_uuid();
   insert into public.component_transfers(
     id,organization_id,component_id,from_location_id,to_location_id,charger_id,
     quantity,compatibility_verified,reason,approved_by
   ) values(v_id,p_org,v_component,v_source,v_dest,v_charger,v_quantity,true,v_notes,p_actor);
   if v_charger is not null then
     insert into public.charger_events(id,organization_id,charger_id,event_type,actor_user_id,details)
      values(gen_random_uuid(),p_org,v_charger,'component_transfer',p_actor,
      'Approved transfer of '||v_quantity||' unit(s) of '||v_componentrow.part_number);
   end if;
   v_result:=jsonb_build_object('id',v_id,'quantity',v_quantity);
 elsif p_action='purchase_request' then
   v_component:=(p_payload->>'component_id')::uuid;
   v_dest:=(p_payload->>'target_location_id')::uuid;
   v_shortage:=nullif(p_payload->>'shortage_id','')::uuid;
   v_quantity:=(p_payload->>'quantity')::integer;
   if v_quantity is null or v_quantity not between 1 and 1000000
    or not exists(select 1 from public.components where id=v_component and organization_id=p_org)
    or not exists(select 1 from public.locations where id=v_dest and organization_id=p_org)
    or (v_shortage is not null and not exists(select 1 from public.component_shortages
      where id=v_shortage and organization_id=p_org and component_id=v_component)) then
     raise exception 'Invalid purchase request component/location/shortage/quantity'
       using errcode='22023';end if;
   v_id:=gen_random_uuid();
   insert into public.purchase_requests(
     id,organization_id,component_id,shortage_id,target_location_id,
     quantity,note,requested_by
   ) values(v_id,p_org,v_component,v_shortage,v_dest,v_quantity,v_notes,p_actor);
   v_result:=jsonb_build_object('id',v_id,'status','requested');
 elsif p_action='purchase_status' then
   if v_role not in ('supervisor','admin') then
     raise exception 'Supervisor/Admin approval required' using errcode='42501';end if;
   v_id:=(p_payload->>'purchase_id')::uuid;
   v_status:=p_payload->>'status';
   select * into v_purchase from public.purchase_requests
      where id=v_id and organization_id=p_org for update;
   if not found then raise exception 'Purchase request not found' using errcode='P0002';end if;
   if (v_purchase.status='requested' and v_status not in ('approved','cancelled'))
    or (v_purchase.status='approved' and v_status not in ('ordered','cancelled'))
    or (v_purchase.status='ordered' and v_status not in ('received','cancelled'))
    or v_purchase.status in ('received','cancelled')
    or v_status is null then
      raise exception 'Invalid procurement state transition' using errcode='23514';end if;
   update public.purchase_requests set
     status=v_status,
     approved_by=case when v_status='approved' then p_actor else approved_by end,
     received_by=case when v_status='received' then p_actor else received_by end,
     updated_at=now()
    where id=v_id and organization_id=p_org;
   if v_status='received' then
     insert into public.component_stock(organization_id,component_id,location_id,quantity)
     values(p_org,v_purchase.component_id,v_purchase.target_location_id,v_purchase.quantity)
     on conflict(organization_id,component_id,location_id) do update
      set quantity=public.component_stock.quantity+excluded.quantity,updated_at=now();
     if v_purchase.shortage_id is not null then
       update public.component_shortages set status='ordered'
        where id=v_purchase.shortage_id and organization_id=p_org and status='open';
     end if;
   end if;
   v_result:=jsonb_build_object('id',v_id,'status',v_status);
 else
   raise exception 'Unsupported workflow action' using errcode='22023';
 end if;

 update public.dcms_workflow_operations set result=v_result
  where organization_id=p_org and operation_id=p_operation;
 return v_result;
end;
$$;

revoke all on function public.dcms_workflow_command(uuid,uuid,text,jsonb,uuid)
 from public,anon,authenticated;
grant execute on function public.dcms_workflow_command(uuid,uuid,text,jsonb,uuid)
 to service_role;
