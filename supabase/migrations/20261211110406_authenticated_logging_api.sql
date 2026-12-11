-- Narrow authenticated write API. No service-role key in the web application.
-- Privileged helpers are private, derive ownership from the verified JWT and never accept an owner ID.
grant usage on schema logarhythm_private to authenticated;

create function logarhythm_private.workspace_owner() returns uuid
language plpgsql security definer set search_path='' as $$
declare uid uuid; owner uuid;
begin
 uid:=auth.uid();
 if uid is null or coalesce(auth.jwt()->>'is_anonymous','false')='true' then raise exception 'Authentication required' using errcode='42501'; end if;
 select id into owner from public.profiles where auth_user_id=uid;
 if owner is null then
  insert into public.profiles(auth_user_id) values(uid) on conflict(auth_user_id) do nothing;
  select id into strict owner from public.profiles where auth_user_id=uid;
 end if;
 return owner;
end $$;

create function logarhythm_private.workspace_log_meal(p_key text,p_at timestamptz,p_type text,p_items jsonb,p_notes text default null,p_meal uuid default null,p_expected integer default null,p_void boolean default false)
returns uuid language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare o uuid; item jsonb; prior public.meal_revisions%rowtype;
begin
 o:=logarhythm_private.workspace_owner();
 if p_key is null or length(btrim(p_key)) not between 1 and 200 or p_at is null or not isfinite(p_at) or p_at>now()+interval '1 day' or p_at<now()-interval '20 years' or length(coalesce(p_notes,''))>2000 then raise exception 'Invalid meal metadata' using errcode='22023'; end if;
 if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items)>40 then raise exception 'Invalid items' using errcode='22023'; end if;
 for item in select value from jsonb_array_elements(p_items) loop
  if jsonb_typeof(item) is distinct from 'object' or jsonb_typeof(item->'grams') is distinct from 'number' or (item->>'grams')::numeric not between 0.1 and 5000 or item->>'quantity_method' is null or item->>'quantity_method' not in ('weighed','label','portion','estimated') or length(coalesce(item->>'notes',''))>500 then raise exception 'Invalid portion' using errcode='22023'; end if;
 end loop;
 if p_void then
  select * into strict prior from public.meal_revisions where meal_id=p_meal and owner_id=o and revision_no=p_expected;
  return logarhythm_private.save_meal(o,'web',p_key,prior.occurred_at,prior.meal_type,'[]'::jsonb,p_meal,p_expected,p_notes,true,prior.timezone);
 end if;
 return logarhythm_private.save_meal(o,'web',p_key,p_at,p_type,p_items,p_meal,p_expected,p_notes,false,null);
end $$;

create function logarhythm_private.workspace_log_weight(p_key text,p_at timestamptz,p_kg numeric,p_notes text default null)
returns uuid language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare o uuid; row public.weight_logs%rowtype;
begin
 o:=logarhythm_private.workspace_owner();
 if p_key is null or length(btrim(p_key)) not between 1 and 200 or p_at is null or not isfinite(p_at) or p_at>now()+interval '1 day' or p_at<now()-interval '20 years' or p_kg is null or p_kg not between 1 and 1000 or round(p_kg,3)<>p_kg or length(coalesce(p_notes,''))>1000 then raise exception 'Invalid weight entry' using errcode='22023'; end if;
 insert into public.weight_logs(owner_id,measured_at,weight_kg,source,external_key,notes)
 values(o,p_at,p_kg,'web',p_key,p_notes) on conflict(owner_id,source,external_key) do nothing;
 select * into strict row from public.weight_logs where owner_id=o and source='web' and external_key=p_key;
 if row.measured_at<>p_at or row.weight_kg<>p_kg or row.notes is distinct from p_notes then raise exception 'Weight key collision' using errcode='23505'; end if;
 return row.id;
end $$;

create function public.lr_profile() returns uuid language sql security invoker set search_path='' as $$ select logarhythm_private.workspace_owner() $$;
create function public.lr_log_meal(p_key text,p_at timestamptz,p_type text,p_items jsonb,p_notes text default null,p_meal uuid default null,p_expected integer default null,p_void boolean default false)
returns uuid language sql security invoker set search_path='' as $$ select logarhythm_private.workspace_log_meal(p_key,p_at,p_type,p_items,p_notes,p_meal,p_expected,p_void) $$;
create function public.lr_log_weight(p_key text,p_at timestamptz,p_kg numeric,p_notes text default null)
returns uuid language sql security invoker set search_path='' as $$ select logarhythm_private.workspace_log_weight(p_key,p_at,p_kg,p_notes) $$;
create function public.lr_search_foods(p_query text default '',p_limit integer default 30,p_offset integer default 0)
returns setof public.food_catalog_search language sql stable security invoker set search_path='' as $$
 select c.* from public.food_catalog_search c
 where length(coalesce(p_query,''))<=80 and (coalesce(p_query,'')='' or
 strpos(lower(c.name),lower(p_query))>0 or exists(select 1 from unnest(c.aliases) a where strpos(lower(a),lower(p_query))>0))
 order by case when lower(c.name)=lower(p_query) then 0 when lower(p_query)=any(select lower(a) from unnest(c.aliases) a) then 1 else 2 end,c.name,c.food_id
 limit least(greatest(coalesce(p_limit,30),1),50) offset least(greatest(coalesce(p_offset,0),0),100000)
$$;
revoke all on function logarhythm_private.workspace_owner(),logarhythm_private.workspace_log_meal(text,timestamptz,text,jsonb,text,uuid,integer,boolean),logarhythm_private.workspace_log_weight(text,timestamptz,numeric,text),public.lr_profile(),public.lr_log_meal(text,timestamptz,text,jsonb,text,uuid,integer,boolean),public.lr_log_weight(text,timestamptz,numeric,text),public.lr_search_foods(text,integer,integer) from public,anon,authenticated,service_role;
grant execute on function logarhythm_private.workspace_owner(),logarhythm_private.workspace_log_meal(text,timestamptz,text,jsonb,text,uuid,integer,boolean),logarhythm_private.workspace_log_weight(text,timestamptz,numeric,text),public.lr_profile(),public.lr_log_meal(text,timestamptz,text,jsonb,text,uuid,integer,boolean),public.lr_log_weight(text,timestamptz,numeric,text),public.lr_search_foods(text,integer,integer) to authenticated;
