-- SnackFlow: normalized master and child records + versioned aggregate snapshot.
-- Apply to a new Supabase project; no service role keys in the mobile app.
begin;
create table public.roles (
  id text primary key,
  label text not null
);
insert into public.roles values
 ('superAdmin','Super Admin'),('planner','Production Planner'),('supervisor','Supervisor Produksi'),
 ('warehouse','Warehouse / Material'),('qc','QC'),('viewer','Viewer / Management');
create table public.role_permissions (
 role_id text references public.roles(id) on delete cascade,
 permission text not null,
 primary key(role_id,permission)
);
insert into public.role_permissions
 select id,'view' from public.roles;
insert into public.role_permissions values
 ('superAdmin','plan'),('superAdmin','assignMaterials'),('superAdmin','materials'),('superAdmin','manpower'),('superAdmin','production'),('superAdmin','sample'),('superAdmin','approve'),('superAdmin','export'),('superAdmin','manageUsers'),
 ('planner','plan'),('planner','assignMaterials'),('planner','manpower'),
 ('supervisor','production'),('supervisor','sample'),('supervisor','approve'),('supervisor','export'),
 ('warehouse','materials'),('qc','sample'),('qc','approve');

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 name text not null check(length(trim(name))>0),
 email text not null unique,
 role text not null references public.roles(id) default 'viewer',
 active boolean not null default true,
 created_at timestamptz not null default now()
);
create or replace function public.has_permission(p_permission text) returns boolean
language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.profiles u join public.role_permissions rp on rp.role_id=u.role
 where u.id=auth.uid() and u.active and rp.permission=p_permission);
$$;
revoke all on function public.has_permission(text) from public;
grant execute on function public.has_permission(text) to authenticated;
create table public.products (
 id uuid primary key default gen_random_uuid(),
 brand text not null, variant text not null, code text not null check(code ~ '^[A-Z0-9]+$'),
 shelf_life_days integer not null check(shelf_life_days>0), active boolean not null default true,
 unique(brand,variant)
);
create table public.materials (
 id uuid primary key default gen_random_uuid(),
 sku text unique not null, name text not null unique,
 unit text not null, category text not null check(category in ('base','cream','packaging')),
 current_stock numeric check(current_stock>=0), -- optional placeholder; Inventory owns future stock ledger
 created_at timestamptz not null default now()
);
create table public.batch_sequences (
 product_code text not null, production_date date not null, last_number integer not null,
 primary key(product_code,production_date)
);
create table public.production_plans (
 id uuid primary key,
 product_id uuid not null references public.products(id),
 pic text not null, quantity numeric not null check(quantity>0),
 unit text not null check(unit in ('kg','pcs')),
 target_date date not null, note text not null default '',
 status text not null check(status in ('draft','materialChecking','materialReady','manpowerAssigned','inProduction','sampleOutput','qcApproved','readyToExport','exported')),
 version integer not null check(version>=1),
 snapshot jsonb not null,
 created_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index production_plans_status_due_idx on public.production_plans(status,target_date);
create index production_plans_product_idx on public.production_plans(product_id);
create table public.batches (
 id uuid primary key,
 plan_id uuid not null unique references public.production_plans(id) on delete cascade,
 batch_code text not null unique, production_date date not null, expiry_date date not null check(expiry_date>=production_date)
);
create table public.production_materials (
 id uuid primary key,
 plan_id uuid not null references public.production_plans(id) on delete cascade,
 material_id uuid not null references public.materials(id),
 quantity numeric not null check(quantity>0), unit text not null,
 status text not null check(status in ('notReady','partial','ready')),
 note text not null default '',
 unique(plan_id,material_id)
);
create index production_materials_material_idx on public.production_materials(material_id);
create table public.manpower_assignments (
 id uuid primary key, plan_id uuid not null references public.production_plans(id) on delete cascade,
 name text not null check(length(trim(name))>0), job text not null, shift text not null, present boolean not null
);
create table public.sample_outputs (
 id uuid primary key, plan_id uuid not null references public.production_plans(id) on delete cascade,
 quantity numeric not null check(quantity>0), sampled_at timestamptz not null,
 result text not null check(result in ('pending','pass','fail','conditional')),
 note text not null, inspector text not null
);
create table public.export_details (
 plan_id uuid primary key references public.production_plans(id) on delete cascade,
 ready_date date not null, quantity numeric not null check(quantity>0),
 cartons int not null check(cartons>=0), inner_boxes int not null check(inner_boxes>=0), note text not null
);
create table public.activity_logs (
 id uuid primary key, plan_id uuid not null references public.production_plans(id) on delete cascade,
 actor_id uuid not null references public.profiles(id), action text not null, note text not null,
 old_status text, new_status text, created_at timestamptz not null default now()
);
create index activity_logs_plan_idx on public.activity_logs(plan_id,created_at);
create table public.processed_commands (
 op_id uuid primary key, actor_id uuid not null references public.profiles(id),
 plan_id uuid not null, request jsonb not null, response jsonb not null, created_at timestamptz default now()
);

-- All domain mutations go through the validated RPC. No direct client table writes.
do $$ declare t text; begin
 foreach t in array array['roles','role_permissions','profiles','products','materials','batch_sequences','production_plans','batches','production_materials','manpower_assignments','sample_outputs','export_details','activity_logs','processed_commands']
 loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on table public.%I from anon, authenticated',t);
 end loop;
 foreach t in array array['roles','role_permissions','products','materials','production_plans','batches','production_materials','manpower_assignments','sample_outputs','export_details','activity_logs']
 loop
  execute format('grant select on table public.%I to authenticated',t);
  execute format('create policy read_active on public.%I for select to authenticated using (public.has_permission(''view''))',t);
 end loop;
end $$;
grant select on public.profiles to authenticated;
create policy profile_read on public.profiles for select to authenticated using (id=auth.uid() or public.has_permission('manageUsers'));

-- This RPC is the authoritative business workflow, transaction and idempotency boundary.
create or replace function public.apply_production_command(p_op_id uuid,p_plan_id uuid,p_expected integer,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 actor public.profiles%rowtype;
 prod public.products%rowtype;
 previous jsonb;
 state jsonb;
 old_status text;
 next_status text;
 needed text;
 n integer;
 prod_date date;
 due date;
 b jsonb;
 m jsonb;
 catalog public.materials%rowtype;
 item jsonb;
 old_material jsonb;
 sample jsonb;
 info jsonb;
 normalized jsonb;
 request jsonb:=jsonb_build_object('plan_id',p_plan_id,'expected',p_expected,'action',p_action,'data',p_data);
 prior public.processed_commands%rowtype;
 log_id uuid:=gen_random_uuid();
 log_note text:='';
 statuses text[]:=array['draft','materialChecking','materialReady','manpowerAssigned','inProduction','sampleOutput','qcApproved','readyToExport','exported'];
 perms text[]:=array['plan','plan','materials','manpower','production','sample','approve','export','export'];
begin
 select * into actor from public.profiles where id=auth.uid() and active;
 if not found then raise exception 'ACCESS_DENIED'; end if;
 -- Serializes retries of the same command and writes to the same plan.
 perform pg_advisory_xact_lock(hashtextextended(p_op_id::text,0));
 select * into prior from public.processed_commands where op_id=p_op_id;
 if found then
   if prior.actor_id<>actor.id or prior.request<>request then raise exception 'COMMAND_ID_REUSED'; end if;
   return prior.response;
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_plan_id::text,1));
 select snapshot into previous from public.production_plans where id=p_plan_id for update;
 if p_expected<>coalesce((previous->>'version')::int,0) then raise exception 'VERSION_CONFLICT: reload server version'; end if;
 if p_action='create' then
   if previous is not null or not public.has_permission('plan') then raise exception 'ACCESS_DENIED'; end if;
   select * into prod from public.products where id=(p_data->>'product_id')::uuid and active;
   if not found then raise exception 'INVALID_PRODUCT'; end if;
   prod_date:=(p_data#>>'{batch,production_date}')::date;
   due:=(p_data->>'target_date')::date;
   if prod_date is null or due<prod_date then raise exception 'INVALID_DATES'; end if;
   insert into public.batch_sequences(product_code,production_date,last_number) values(prod.code,prod_date,1)
   on conflict(product_code,production_date) do update set last_number=public.batch_sequences.last_number+1 returning last_number into n;
   b:=jsonb_build_object('id',(p_data#>>'{batch,id}')::uuid,'code',prod.code||'-'||to_char(prod_date,'YYMMDD')||'-'||lpad(n::text,greatest(3,length(n::text)),'0'),'production_date',prod_date,'expiry_date',prod_date+prod.shelf_life_days);
   state:=jsonb_build_object('id',p_plan_id,'product_id',prod.id,'product_name',prod.brand||' · '||prod.variant,'pic',p_data->>'pic','quantity',(p_data->>'quantity')::numeric,'unit',p_data->>'unit','note',coalesce(p_data->>'note',''),'batch',b,'target_date',due,'status','draft','materials','[]'::jsonb,'manpower','[]'::jsonb,'samples','[]'::jsonb,'export_info',null,'history','[]'::jsonb);
 else
   if previous is null then raise exception 'PLAN_NOT_FOUND'; end if;
   state:=previous; old_status:=state->>'status'; 
   if old_status='exported' then raise exception 'PLAN_LOCKED'; end if;
   case p_action
   when 'edit' then
     if not public.has_permission('plan') or old_status<>'draft' then raise exception 'ACCESS_DENIED'; end if;
     state:=state||jsonb_build_object('quantity',(p_data->>'quantity')::numeric,'target_date',(p_data->>'target_date')::date,'pic',p_data->>'pic','note',coalesce(p_data->>'note',''));
   when 'materials' then
     if not (public.has_permission('materials') or public.has_permission('assignMaterials')) or old_status not in ('draft','materialChecking') then raise exception 'ACCESS_DENIED'; end if;
     if jsonb_typeof(p_data->'items')<>'array' then raise exception 'INVALID_MATERIALS'; end if;
     normalized:='[]'::jsonb;
     if not public.has_permission('assignMaterials') and jsonb_array_length(p_data->'items')<>jsonb_array_length(state->'materials') then raise exception 'WAREHOUSE_CANNOT_ASSIGN'; end if;
     for m in select value from jsonb_array_elements(p_data->'items') loop
       select * into catalog from public.materials where id=(m->>'material_id')::uuid;
       if not found then raise exception 'UNKNOWN_MATERIAL'; end if;
       if not public.has_permission('assignMaterials') then
         select value into old_material from jsonb_array_elements(state->'materials') where value->>'id'=m->>'id';
         if old_material is null or old_material->>'material_id'<>m->>'material_id' or (old_material->>'quantity')::numeric<>(m->>'quantity')::numeric then raise exception 'WAREHOUSE_CANNOT_ASSIGN'; end if;
       end if;
       if not public.has_permission('materials') then
         select value into old_material from jsonb_array_elements(state->'materials') where value->>'id'=m->>'id';
         if m->>'status'<>coalesce(old_material->>'status','notReady') then raise exception 'PLANNER_CANNOT_MARK_READY'; end if;
       end if;
       if (m->>'quantity')::numeric<=0 or m->>'status' not in ('notReady','partial','ready') then raise exception 'INVALID_MATERIAL'; end if;
       normalized:=normalized||jsonb_build_array(jsonb_build_object('id',(m->>'id')::uuid,'material_id',catalog.id,'name',catalog.name,'unit',catalog.unit,'category',catalog.category,'quantity',(m->>'quantity')::numeric,'status',m->>'status','note',coalesce(m->>'note','')));
     end loop;
     state:=jsonb_set(state,'{materials}',normalized);
     log_note:=coalesce(p_data->>'audit_note','Material checklist updated');
   when 'manpower' then
     if not public.has_permission('manpower') or array_position(statuses,old_status)>3 then raise exception 'ACCESS_DENIED'; end if;
     if jsonb_typeof(p_data->'items')<>'array' then raise exception 'INVALID_MANPOWER'; end if;
     normalized:='[]'::jsonb;
     for item in select value from jsonb_array_elements(p_data->'items') loop
       if coalesce(trim(item->>'name'),'')='' or item->>'shift' not in ('Shift A','Shift B','Shift C') then raise exception 'INVALID_WORKER'; end if;
       normalized:=normalized||jsonb_build_array(jsonb_build_object('id',(item->>'id')::uuid,'name',item->>'name','job',item->>'job','shift',item->>'shift','present',coalesce((item->>'present')::boolean,true)));
     end loop;
     state:=jsonb_set(state,'{manpower}',normalized);
     log_note:=coalesce(p_data->>'audit_note','Manpower updated');
   when 'sample' then
     if not public.has_permission('sample') or old_status not in ('inProduction','sampleOutput') then raise exception 'ACCESS_DENIED'; end if;
     if (p_data->>'quantity')::numeric<=0 or p_data->>'result' not in ('pending','pass','fail','conditional') then raise exception 'INVALID_SAMPLE'; end if;
     if p_data->>'result'<>'pending' and not public.has_permission('approve') then raise exception 'ACCESS_DENIED'; end if;
     sample:=jsonb_build_object('id',(p_data->>'id')::uuid,'quantity',(p_data->>'quantity')::numeric,'at',(p_data->>'at')::timestamptz,'result',p_data->>'result','note',coalesce(p_data->>'note',''),'inspector',actor.name);
     state:=jsonb_set(state,'{samples}',(state->'samples')||jsonb_build_array(sample));
     log_note:='QC: '||(sample->>'result');
   when 'review_sample' then
     if not public.has_permission('approve') or old_status not in ('inProduction','sampleOutput') then raise exception 'ACCESS_DENIED'; end if;
     if p_data->>'result' not in ('pass','fail','conditional') then raise exception 'INVALID_RESULT'; end if;
     select value into sample from jsonb_array_elements(state->'samples') where value->>'id'=p_data->>'sample_id';
     if sample is null or sample->>'result' not in ('pending','conditional') then raise exception 'SAMPLE_ALREADY_DECIDED'; end if;
     sample:=sample||jsonb_build_object('result',p_data->>'result','note',coalesce(p_data->>'note',''),'inspector',actor.name);
     select jsonb_agg(case when x.value->>'id'=p_data->>'sample_id' then sample else x.value end order by x.ordinality) into normalized from jsonb_array_elements(state->'samples') with ordinality x(value,ordinality);
     state:=jsonb_set(state,'{samples}',normalized);
     log_note:='QC review: '||(sample->>'result');
   when 'export_info' then
     if not public.has_permission('export') or old_status<>'qcApproved' or coalesce(state#>>'{samples,-1,result}','')<>'pass' then raise exception 'QC_REQUIRED'; end if;
     info:=jsonb_build_object('date',(p_data->>'date')::date,'quantity',(p_data->>'quantity')::numeric,'cartons',(p_data->>'cartons')::int,'inner_boxes',(p_data->>'inner_boxes')::int,'note',coalesce(p_data->>'note',''));
     if (info->>'quantity')::numeric<=0 or (info->>'cartons')::int<0 or (info->>'inner_boxes')::int<0 or (info->>'date')::date<(state#>>'{batch,production_date}')::date then raise exception 'INVALID_EXPORT'; end if;
     state:=jsonb_set(state,'{export_info}',info);
   when 'transition' then
     next_status:=p_data->>'status';
     n:=array_position(statuses,next_status);
     if n is null or n<>array_position(statuses,old_status)+1 then raise exception 'INVALID_TRANSITION'; end if;
     needed:=perms[n];
     if not public.has_permission(needed) then raise exception 'ACCESS_DENIED'; end if;
     if next_status='materialReady' and (jsonb_array_length(state->'materials')=0 or exists(select 1 from jsonb_array_elements(state->'materials') x where x->>'status'<>'ready')) then raise exception 'MATERIAL_NOT_READY'; end if;
     if next_status='manpowerAssigned' and jsonb_array_length(state->'manpower')=0 then raise exception 'MANPOWER_REQUIRED'; end if;
     if next_status='sampleOutput' and jsonb_array_length(state->'samples')=0 then raise exception 'SAMPLE_REQUIRED'; end if;
     if next_status in ('qcApproved','readyToExport') and coalesce(state#>>'{samples,-1,result}','')<>'pass' then raise exception 'QC_PASS_REQUIRED'; end if;
     if next_status='readyToExport' and (state->'export_info' is null or state->'export_info'='null'::jsonb) then raise exception 'EXPORT_INFO_REQUIRED'; end if;
     state:=jsonb_set(state,'{status}',to_jsonb(next_status));
     log_note:=old_status||' → '||next_status;
   else raise exception 'UNKNOWN_ACTION';
   end case;
 end if;
 if coalesce((state->>'quantity')::numeric,0)<=0 or coalesce(trim(state->>'pic'),'')='' or (state->>'target_date')::date<(state#>>'{batch,production_date}')::date then raise exception 'INVALID_PLAN'; end if;
 state:=state||jsonb_build_object('version',p_expected+1,'history',(state->'history')||jsonb_build_array(jsonb_build_object('id',log_id,'actor',actor.name,'action',p_action,'note',log_note,'at',now())));

 insert into public.production_plans(id,product_id,pic,quantity,unit,target_date,note,status,version,snapshot,created_by)
 values(p_plan_id,(state->>'product_id')::uuid,state->>'pic',(state->>'quantity')::numeric,state->>'unit',(state->>'target_date')::date,state->>'note',state->>'status',p_expected+1,state,actor.id)
 on conflict(id) do update set pic=excluded.pic,quantity=excluded.quantity,target_date=excluded.target_date,note=excluded.note,status=excluded.status,version=excluded.version,snapshot=excluded.snapshot,updated_at=now();
 if p_action='create' then
   b:=state->'batch';
   insert into public.batches values((b->>'id')::uuid,p_plan_id,b->>'code',(b->>'production_date')::date,(b->>'expiry_date')::date);
 elsif p_action='materials' then
   delete from public.production_materials where plan_id=p_plan_id;
   insert into public.production_materials(id,plan_id,material_id,quantity,unit,status,note)
   select (x->>'id')::uuid,p_plan_id,(x->>'material_id')::uuid,(x->>'quantity')::numeric,x->>'unit',x->>'status',x->>'note' from jsonb_array_elements(state->'materials') x;
 elsif p_action='manpower' then
   delete from public.manpower_assignments where plan_id=p_plan_id;
   insert into public.manpower_assignments select (x->>'id')::uuid,p_plan_id,x->>'name',x->>'job',x->>'shift',(x->>'present')::boolean from jsonb_array_elements(state->'manpower') x;
 elsif p_action='sample' then
   insert into public.sample_outputs values((sample->>'id')::uuid,p_plan_id,(sample->>'quantity')::numeric,(sample->>'at')::timestamptz,sample->>'result',sample->>'note',sample->>'inspector');
 elsif p_action='review_sample' then
   update public.sample_outputs set result=sample->>'result',note=sample->>'note',inspector=actor.name where plan_id=p_plan_id and id=(sample->>'id')::uuid;
 elsif p_action='export_info' then
   insert into public.export_details values(p_plan_id,(info->>'date')::date,(info->>'quantity')::numeric,(info->>'cartons')::int,(info->>'inner_boxes')::int,info->>'note')
   on conflict(plan_id) do update set ready_date=excluded.ready_date,quantity=excluded.quantity,cartons=excluded.cartons,inner_boxes=excluded.inner_boxes,note=excluded.note;
 end if;
 insert into public.activity_logs values(log_id,p_plan_id,actor.id,p_action,log_note,old_status,state->>'status',now());
 insert into public.processed_commands(op_id,actor_id,plan_id,request,response) values(p_op_id,actor.id,p_plan_id,request,state);
 return state;
end $$;
revoke all on function public.apply_production_command(uuid,uuid,integer,text,jsonb) from public;
grant execute on function public.apply_production_command(uuid,uuid,integer,text,jsonb) to authenticated;

-- Illustrative catalog; replace with actual approved product specifications.
insert into public.products(id,brand,variant,code,shelf_life_days) values
 ('10000000-0000-4000-8000-000000000001','Siip','Jagung Bakar','SIP',270),
 ('10000000-0000-4000-8000-000000000002','Siip','Keju','SIP',270),
 ('10000000-0000-4000-8000-000000000003','Ah','Cokelat','AH',365),
 ('10000000-0000-4000-8000-000000000004','Ah','Vanila','AH',365);
insert into public.materials(id,sku,name,unit,category) values
 ('20000000-0000-4000-8000-000000000001','BM-CORN','Tepung jagung','kg','base'),
 ('20000000-0000-4000-8000-000000000002','BM-SUGAR','Gula','kg','base'),
 ('20000000-0000-4000-8000-000000000003','CR-COAT','Cream / coating','kg','cream'),
 ('20000000-0000-4000-8000-000000000004','PK-ROLL','Roll Packaging','roll','packaging'),
 ('20000000-0000-4000-8000-000000000005','PK-INNER','Inner Box','pcs','packaging'),
 ('20000000-0000-4000-8000-000000000006','PK-CARTON','Karton','pcs','packaging');
commit;
