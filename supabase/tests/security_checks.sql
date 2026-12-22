-- Run after migration in SQL Editor / psql as owner. Structural checks only.
do $$
begin
 if not exists (select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname='production_plans' and c.relrowsecurity) then raise exception 'RLS missing'; end if;
 if has_table_privilege('authenticated','public.production_plans','INSERT') then raise exception 'Direct write granted'; end if;
 if has_table_privilege('authenticated','public.profiles','UPDATE') then raise exception 'Profile escalation risk'; end if;
 if has_function_privilege('anon','public.apply_production_command(uuid,uuid,integer,text,jsonb)','EXECUTE') then raise exception 'Anonymous RPC access'; end if;
 if not has_function_privilege('authenticated','public.apply_production_command(uuid,uuid,integer,text,jsonb)','EXECUTE') then raise exception 'Authenticated RPC inaccessible'; end if;
 if not exists (select 1 from pg_constraint where conrelid='public.batches'::regclass and contype='u') then raise exception 'Batch uniqueness constraint missing'; end if;
end $$;
