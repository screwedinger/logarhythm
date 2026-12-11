-- LogaRhythm: versioned nutrition ledger, private write surface, tenant-isolated reads.
create schema logarhythm_private;
revoke all on schema logarhythm_private from public, anon, authenticated;
grant usage on schema logarhythm_private to service_role;

create table public.profiles (
 id uuid primary key default gen_random_uuid(),
 auth_user_id uuid unique references auth.users(id) on delete set null,
 timezone text not null default 'Asia/Kolkata',
 locale text not null default 'en-IN',
 created_at timestamptz not null default now()
);
create function logarhythm_private.validate_timezone() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
 if not exists (select 1 from pg_catalog.pg_timezone_names where name=new.timezone) then
  raise exception 'Invalid timezone' using errcode='22023';
 end if;
 return new;
end $$;
create trigger profiles_timezone before insert or update of timezone on public.profiles
for each row execute function logarhythm_private.validate_timezone();

create table public.nutrients (
 code text primary key check(code ~ '^[a-z][a-z0-9_]{0,63}$'),
 name text not null, unit text not null check(unit in ('kcal','g','mg','ug')),
 sort_order smallint not null default 0
);
insert into public.nutrients(code,name,unit,sort_order) values
('energy','Energy','kcal',1),('protein','Protein','g',2),('carbohydrate','Carbohydrate','g',3),
('fat','Total fat','g',4),('fiber','Dietary fiber','g',5),('sugars','Total sugars','g',6),
('saturated_fat','Saturated fat','g',7),('sodium','Sodium','mg',8),('potassium','Potassium','mg',9),
('calcium','Calcium','mg',10),('iron','Iron','mg',11),('magnesium','Magnesium','mg',12),
('zinc','Zinc','mg',13),('vitamin_a','Vitamin A (RAE)','ug',14),('vitamin_c','Vitamin C','mg',15),
('vitamin_d','Vitamin D','ug',16),('vitamin_b12','Vitamin B12','ug',17),('folate','Folate (DFE)','ug',18);

create table public.nutrition_sources (
 id uuid primary key default gen_random_uuid(), code text not null unique,
 name text not null, dataset_release text, reference_url text, license_note text,
 created_at timestamptz not null default now()
);
insert into public.nutrition_sources(code,name) values
('label','Product nutrition label'),('recipe','Calculated recipe'),('manual','User-provided reference'),
('estimate','Unverified estimate');
create table public.foods (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid references public.profiles(id) on delete restrict,
 name text not null check(length(btrim(name)) between 1 and 250),
 brand text, barcode text check(barcode is null or barcode ~ '^[0-9]{8,14}$'),
 kind text not null check(kind in ('ingredient','product','dish','recipe')),
 archived_at timestamptz, created_at timestamptz not null default now()
);
create index foods_owner_idx on public.foods(owner_id);
create index foods_name_idx on public.foods(lower(name));
create index foods_barcode_idx on public.foods(barcode) where barcode is not null;
create table public.food_versions (
 id uuid primary key default gen_random_uuid(),
 food_id uuid not null references public.foods(id) on delete restrict,
 version_no integer not null check(version_no>0),
 source_id uuid not null references public.nutrition_sources(id) on delete restrict,
 source_reference text, preparation text not null check(preparation in ('raw','cooked','as_sold','as_prepared','unknown')),
 quality text not null check(quality in ('reference','label','calculated','estimated')),
 notes text, recipe_yield_g numeric(14,4) check(recipe_yield_g>0 and recipe_yield_g<=10000000),
 published_at timestamptz, created_at timestamptz not null default now(),
 unique(food_id,version_no)
);
create index food_versions_source_idx on public.food_versions(source_id);
create table public.food_nutrients (
 food_version_id uuid not null references public.food_versions(id) on delete cascade,
 nutrient_code text not null references public.nutrients(code),
 amount_per_100g numeric(16,6) not null check(amount_per_100g>=0 and amount_per_100g<=1000000),
 primary key(food_version_id,nutrient_code)
);
create index food_nutrients_code_idx on public.food_nutrients(nutrient_code);
create table public.food_aliases (
 id uuid primary key default gen_random_uuid(),
 food_id uuid not null references public.foods(id) on delete cascade,
 alias text not null check(length(btrim(alias)) between 1 and 250), locale text not null default 'en-IN',
 unique(food_id,alias,locale)
);
create index food_alias_search_idx on public.food_aliases(lower(alias));
create table public.food_portions (
 id uuid primary key default gen_random_uuid(),
 food_version_id uuid not null references public.food_versions(id) on delete cascade,
 label text not null check(length(btrim(label)) between 1 and 100),
 grams numeric(14,4) not null check(grams>0 and grams<=1000000), source_note text,
 unique(food_version_id,label)
);
-- A recipe is a food whose version contains a cooked yield and versioned ingredients.
create table public.recipe_items (
 recipe_version_id uuid not null references public.food_versions(id) on delete cascade,
 position integer not null check(position>0),
 ingredient_version_id uuid not null references public.food_versions(id) on delete restrict,
 grams numeric(14,4) not null check(grams>0 and grams<=1000000),
 primary key(recipe_version_id,position),
 check(recipe_version_id<>ingredient_version_id)
);
create index recipe_ingredient_idx on public.recipe_items(ingredient_version_id);

create function logarhythm_private.guard_food_version() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if old.published_at is not null then raise exception 'Published food versions are immutable'; end if;
 return new;
end $$;
create trigger food_version_immutable before update on public.food_versions
for each row execute function logarhythm_private.guard_food_version();
create function logarhythm_private.guard_food_children() returns trigger
language plpgsql security invoker set search_path='' as $$
declare v uuid; old_v uuid; published timestamptz;
begin
 if tg_table_name='recipe_items' then
  if tg_op<>'DELETE' then v:=new.recipe_version_id; end if;
  if tg_op<>'INSERT' then old_v:=old.recipe_version_id; end if;
 else
  if tg_op<>'DELETE' then v:=new.food_version_id; end if;
  if tg_op<>'INSERT' then old_v:=old.food_version_id; end if;
 end if;
 for published in select fv.published_at from public.food_versions fv where fv.id in(v,old_v) order by fv.id for update loop
  if published is not null then raise exception 'Published reference data is immutable'; end if;
 end loop;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger food_nutrients_immutable before insert or update or delete on public.food_nutrients for each row execute function logarhythm_private.guard_food_children();
create trigger recipe_items_immutable before insert or update or delete on public.recipe_items for each row execute function logarhythm_private.guard_food_children();
create trigger food_portions_immutable before insert or update or delete on public.food_portions for each row execute function logarhythm_private.guard_food_children();

create function logarhythm_private.publish_food_version(p_version uuid) returns uuid
language plpgsql security invoker set search_path='' as $$
declare v public.food_versions%rowtype; f public.foods%rowtype; n integer;
begin
 select * into strict v from public.food_versions where id=p_version for update;
 if v.published_at is not null then return v.id; end if;
 select * into strict f from public.foods where id=v.food_id;
 if f.kind='recipe' then
  if v.recipe_yield_g is null or v.quality<>'calculated' then raise exception 'Recipe requires yield and calculated quality'; end if;
  select count(*) into n from public.recipe_items where recipe_version_id=v.id;
  if n=0 then raise exception 'Recipe requires ingredients'; end if;
  if exists(select 1 from public.recipe_items i join public.food_versions iv on iv.id=i.ingredient_version_id join public.foods inf on inf.id=iv.food_id
   where i.recipe_version_id=v.id and (iv.published_at is null or (inf.owner_id is not null and inf.owner_id is distinct from f.owner_id))) then
   raise exception 'Recipe ingredients must be published and visible to owner';
  end if;
  delete from public.food_nutrients where food_version_id=v.id;
  insert into public.food_nutrients(food_version_id,nutrient_code,amount_per_100g)
   select v.id,fn.nutrient_code,round(sum(fn.amount_per_100g*i.grams)/v.recipe_yield_g,6)
   from public.recipe_items i join public.food_nutrients fn on fn.food_version_id=i.ingredient_version_id
   where i.recipe_version_id=v.id group by fn.nutrient_code having count(*)=n;
 else
  if v.recipe_yield_g is not null or exists(select 1 from public.recipe_items where recipe_version_id=v.id) then
   raise exception 'Only recipes can have ingredients and yield';
  end if;
 end if;
 if not exists(select 1 from public.food_nutrients where food_version_id=v.id and nutrient_code='energy') then raise exception 'Energy reference required'; end if;
 update public.food_versions set published_at=clock_timestamp() where id=v.id;
 return v.id;
end $$;
-- Enforce publication through validation even for admin SQL; direct publication forbidden.
-- Publication is performed by the controlled function above, not by an API role.

create table public.nutrition_goals (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references public.profiles(id) on delete cascade,
 effective_from date not null, created_at timestamptz not null default now(),
 unique(owner_id,effective_from), unique(id,owner_id)
);
create table public.nutrition_goal_items (
 goal_id uuid not null references public.nutrition_goals(id) on delete cascade,
 nutrient_code text not null references public.nutrients(code),
 target_min numeric(16,6), target_max numeric(16,6),
 primary key(goal_id,nutrient_code),
 check(target_min is not null or target_max is not null),
 check(target_min is null or (target_min>=0 and target_min<=100000000)),
 check(target_max is null or (target_max>=0 and target_max<=100000000)),
 check(target_min is null or target_max is null or target_min<=target_max)
);
create index nutrition_goal_nutrient_idx on public.nutrition_goal_items(nutrient_code);
create table public.meals (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references public.profiles(id) on delete cascade,
 created_at timestamptz not null default now(), unique(id,owner_id)
);
create index meals_owner_idx on public.meals(owner_id);
-- Each revision is a complete replacement; old revisions remain available and are never counted twice.
create table public.meal_revisions (
 id uuid primary key default gen_random_uuid(),
 meal_id uuid not null, owner_id uuid not null, revision_no integer not null check(revision_no>0),
 occurred_at timestamptz not null, timezone text not null, local_date date not null,
 meal_type text not null check(meal_type in ('breakfast','lunch','dinner','snack','other')),
 state text not null check(state in ('logged','void')),
 source text not null check(source in ('chatgpt','web','telegram','import','manual','api')),
 notes text, created_at timestamptz not null default now(),
 foreign key(meal_id,owner_id) references public.meals(id,owner_id) on delete cascade,
 unique(meal_id,revision_no), unique(id,owner_id),
 check(local_date=(occurred_at at time zone timezone)::date)
);
create index revisions_owner_date_idx on public.meal_revisions(owner_id,local_date,meal_id);
create index revisions_owner_meal_idx on public.meal_revisions(owner_id,meal_id);
create table public.meal_items (
 id uuid primary key default gen_random_uuid(),
 revision_id uuid not null, owner_id uuid not null, position integer not null check(position>0),
 food_version_id uuid not null references public.food_versions(id) on delete restrict,
 food_name text not null, grams numeric(14,4) not null check(grams>0 and grams<=1000000),
 reported_quantity numeric(14,4) check(reported_quantity>0 and reported_quantity<=1000000),
 reported_unit text, quantity_method text not null check(quantity_method in ('weighed','label','portion','estimated')),
 notes text, foreign key(revision_id,owner_id) references public.meal_revisions(id,owner_id) on delete cascade,
 unique(revision_id,position), unique(id,owner_id),
 check((reported_quantity is null)=(reported_unit is null))
);
create index meal_items_version_idx on public.meal_items(food_version_id);
create index meal_items_owner_idx on public.meal_items(owner_id,revision_id);
create table public.meal_item_nutrients (
 meal_item_id uuid not null, owner_id uuid not null,
 nutrient_code text not null references public.nutrients(code),
 amount numeric(20,6) not null check(amount>=0 and amount<=10000000000),
 primary key(meal_item_id,nutrient_code),
 foreign key(meal_item_id,owner_id) references public.meal_items(id,owner_id) on delete cascade
);
create index meal_item_nutrients_owner_idx on public.meal_item_nutrients(owner_id,meal_item_id);
create index meal_item_nutrients_code_idx on public.meal_item_nutrients(nutrient_code);
create table public.ingest_requests (
 owner_id uuid not null references public.profiles(id) on delete cascade,
 source text not null check(source in ('chatgpt','web','telegram','import','manual','api')),
 request_key text not null check(length(btrim(request_key)) between 1 and 200),
 payload jsonb not null, revision_id uuid not null,
 created_at timestamptz not null default now(),
 primary key(owner_id,source,request_key),
 foreign key(revision_id,owner_id) references public.meal_revisions(id,owner_id) on delete cascade
);
create index ingest_revision_idx on public.ingest_requests(revision_id,owner_id);
create table public.weight_logs (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references public.profiles(id) on delete cascade,
 measured_at timestamptz not null, weight_kg numeric(8,3) not null check(weight_kg>0 and weight_kg<=1000),
 source text not null default 'manual' check(source in ('chatgpt','web','telegram','import','manual','api')),
 external_key text, notes text, created_at timestamptz not null default now(),
 unique(owner_id,source,external_key)
);
create index weight_owner_time_idx on public.weight_logs(owner_id,measured_at desc);
create table public.daily_log_status (
 owner_id uuid not null references public.profiles(id) on delete cascade, local_date date not null,
 status text not null check(status in ('partial','complete','skipped')),
 updated_at timestamptz not null default now(), primary key(owner_id,local_date)
);
create table public.meal_images (
 id uuid primary key default gen_random_uuid(), revision_id uuid not null, owner_id uuid not null,
 object_key text not null unique, content_type text not null check(content_type in ('image/jpeg','image/png','image/webp','image/heic')),
 byte_size bigint not null check(byte_size>0), sha256 text check(sha256 is null or sha256 ~ '^[a-f0-9]{64}$'),
 created_at timestamptz not null default now(),
 foreign key(revision_id,owner_id) references public.meal_revisions(id,owner_id) on delete cascade
);
create index meal_images_owner_rev_idx on public.meal_images(owner_id,revision_id);

-- Deterministic atomic write entry point. No client role may invoke it.
create function logarhythm_private.save_meal(
 p_owner uuid, p_source text, p_request_key text, p_occurred_at timestamptz,
 p_meal_type text, p_items jsonb, p_meal uuid default null, p_expected_revision integer default null,
 p_notes text default null, p_void boolean default false, p_timezone text default null
) returns uuid language plpgsql security invoker set search_path='' as $$
declare z text; tz text; prior public.ingest_requests%rowtype; payload jsonb; mid uuid; rid uuid; rev integer;
 item jsonb; pos integer:=0; vid uuid; iid uuid; grams numeric(14,4); label text; quantity numeric(14,4);
begin
 -- Serializes duplicate requests and concurrent edits for a single owner, without global locks.
 select timezone into strict z from public.profiles where id=p_owner for update;
 tz:=coalesce(p_timezone,z);
 if not exists(select 1 from pg_catalog.pg_timezone_names where name=tz) then raise exception 'Invalid timezone'; end if;
 if p_request_key is null or length(btrim(p_request_key)) not between 1 and 200 then raise exception 'Request key required'; end if;
 if p_occurred_at is null or not isfinite(p_occurred_at) or p_void is null then raise exception 'Valid timestamp/state required'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)>200 then raise exception 'Invalid meal items'; end if;
 if (p_void and jsonb_array_length(p_items)<>0) or (not p_void and jsonb_array_length(p_items)=0) then raise exception 'Invalid item count for state'; end if;
 payload:=jsonb_build_object('at',p_occurred_at,'type',p_meal_type,'items',p_items,'meal',p_meal,'expected',p_expected_revision,'notes',p_notes,'void',p_void,'timezone',p_timezone);
 select * into prior from public.ingest_requests where owner_id=p_owner and source=p_source and request_key=p_request_key;
 if found then
  if prior.payload<>payload then raise exception 'Idempotency key reused with different payload' using errcode='23505'; end if;
  return prior.revision_id;
 end if;
 if p_meal is null then
  if p_void or p_expected_revision is not null then raise exception 'Invalid new meal'; end if;
  insert into public.meals(owner_id) values(p_owner) returning id into mid;
  rev:=1;
 else
  select id into strict mid from public.meals where id=p_meal and owner_id=p_owner for update;
  select max(revision_no) into rev from public.meal_revisions where meal_id=mid;
  if p_expected_revision is distinct from rev then raise exception 'Stale revision' using errcode='40001'; end if;
  rev:=rev+1;
 end if;
 insert into public.meal_revisions(meal_id,owner_id,revision_no,occurred_at,timezone,local_date,meal_type,state,source,notes)
 values(mid,p_owner,rev,p_occurred_at,tz,(p_occurred_at at time zone tz)::date,p_meal_type,case when p_void then 'void' else 'logged' end,p_source,p_notes)
 returning id into rid;
 for item in select value from jsonb_array_elements(p_items) loop
  if jsonb_typeof(item)<>'object' then raise exception 'Item must be object'; end if;
  pos:=pos+1; vid:=(item->>'food_version_id')::uuid; grams:=(item->>'grams')::numeric; quantity:=(item->>'reported_quantity')::numeric;
  select f.name into strict label from public.food_versions v join public.foods f on f.id=v.food_id
   where v.id=vid and v.published_at is not null and f.archived_at is null and (f.owner_id is null or f.owner_id=p_owner);
  insert into public.meal_items(revision_id,owner_id,position,food_version_id,food_name,grams,reported_quantity,reported_unit,quantity_method,notes)
   values(rid,p_owner,pos,vid,label,grams,quantity,item->>'reported_unit',item->>'quantity_method',item->>'notes') returning id into iid;
  insert into public.meal_item_nutrients(meal_item_id,owner_id,nutrient_code,amount)
   select iid,p_owner,nutrient_code,round(amount_per_100g*grams/100,6) from public.food_nutrients where food_version_id=vid;
 end loop;
 insert into public.ingest_requests(owner_id,source,request_key,payload,revision_id) values(p_owner,p_source,p_request_key,payload,rid);
 -- Explicit completion is invalidated when a day's intake changes.
 insert into public.daily_log_status(owner_id,local_date,status) values(p_owner,(p_occurred_at at time zone tz)::date,'partial')
 on conflict(owner_id,local_date) do update set status='partial',updated_at=now();
 if rev>1 then
  insert into public.daily_log_status(owner_id,local_date,status)
   select p_owner,local_date,'partial' from public.meal_revisions where meal_id=mid and revision_no=rev-1
   on conflict(owner_id,local_date) do update set status='partial',updated_at=now();
 end if;
 return rid;
end $$;

-- Analytics use the latest revision only. Missing nutrients are unknown, never silently zero.
create view public.current_meal_revisions with (security_invoker=true) as
select distinct on (meal_id) r.* from public.meal_revisions r order by meal_id,revision_no desc;
create view public.daily_nutrition with (security_invoker=true) as
select r.owner_id,r.local_date,n.code as nutrient_code,n.unit,
 sum(mn.amount) as known_amount,
 count(mi.id) as item_count,count(mn.amount) as known_item_count,
 case when count(mi.id)=count(mn.amount) then sum(mn.amount) end as complete_amount
from public.current_meal_revisions r join public.meal_items mi on mi.revision_id=r.id and mi.owner_id=r.owner_id
cross join public.nutrients n
left join public.meal_item_nutrients mn on mn.meal_item_id=mi.id and mn.owner_id=mi.owner_id and mn.nutrient_code=n.code
where r.state='logged' group by r.owner_id,r.local_date,n.code,n.unit;
create view public.weekly_nutrition with (security_invoker=true) as
select owner_id,(local_date-extract(isodow from local_date)::integer+1) as week_start,nutrient_code,unit,
 sum(known_amount) as known_amount,sum(item_count) as item_count,sum(known_item_count) as known_item_count,
 count(*) as logged_days,case when sum(item_count)=sum(known_item_count) then sum(known_amount) end as complete_amount
from public.daily_nutrition group by owner_id,(local_date-extract(isodow from local_date)::integer+1),nutrient_code,unit;
create view public.food_frequency with (security_invoker=true) as
select r.owner_id,v.food_id,count(*) as item_count,sum(i.grams) as total_grams
from public.current_meal_revisions r join public.meal_items i on i.revision_id=r.id join public.food_versions v on v.id=i.food_version_id
where r.state='logged' group by r.owner_id,v.food_id;

-- Explicit read-only user grants; all mutations currently go through trusted server/admin.
do $$
declare t text;
begin
 foreach t in array array['profiles','nutrients','nutrition_sources','foods','food_versions','food_nutrients','food_aliases','food_portions','recipe_items','nutrition_goals','nutrition_goal_items','meals','meal_revisions','meal_items','meal_item_nutrients','ingest_requests','weight_logs','daily_log_status','meal_images'] loop
  execute format('alter table public.%I enable row level security',t);
  execute format('revoke all on table public.%I from public, anon, authenticated, service_role',t);
  execute format('grant select on table public.%I to authenticated',t);
  execute format('grant select,insert,update,delete on table public.%I to service_role',t);
 end loop;
 foreach t in array array['nutrition_goals','meals','meal_revisions','meal_items','meal_item_nutrients','weight_logs','daily_log_status','meal_images'] loop
  execute format('create policy tenant_read on public.%I for select to authenticated using (owner_id in (select id from public.profiles where auth_user_id=(select auth.uid())))',t);
 end loop;
end $$;
create policy own_profile on public.profiles for select to authenticated using(auth_user_id=(select auth.uid()));
create policy nutrient_read on public.nutrients for select to authenticated using(true);
create policy source_read on public.nutrition_sources for select to authenticated using(true);
create policy food_read on public.foods for select to authenticated using(owner_id is null or owner_id in(select id from public.profiles where auth_user_id=(select auth.uid())));
create policy version_read on public.food_versions for select to authenticated using(published_at is not null and exists(select 1 from public.foods f where f.id=food_id));
create policy food_nutrient_read on public.food_nutrients for select to authenticated using(exists(select 1 from public.food_versions v where v.id=food_version_id));
create policy alias_read on public.food_aliases for select to authenticated using(exists(select 1 from public.foods f where f.id=food_id));
create policy portion_read on public.food_portions for select to authenticated using(exists(select 1 from public.food_versions v where v.id=food_version_id));
create policy recipe_read on public.recipe_items for select to authenticated using(exists(select 1 from public.food_versions v where v.id=recipe_version_id));
create policy goal_item_read on public.nutrition_goal_items for select to authenticated using(exists(select 1 from public.nutrition_goals g where g.id=goal_id));
-- Ingestion payload is private even to ordinary authenticated clients.
revoke all on public.ingest_requests from authenticated;
revoke all on public.current_meal_revisions,public.daily_nutrition,public.weekly_nutrition,public.food_frequency from public,anon,authenticated,service_role;
grant select on public.current_meal_revisions,public.daily_nutrition,public.weekly_nutrition,public.food_frequency to authenticated,service_role;
revoke all on all functions in schema logarhythm_private from public,anon,authenticated,service_role;
grant execute on function logarhythm_private.publish_food_version(uuid) to service_role;
grant execute on function logarhythm_private.save_meal(uuid,text,text,timestamptz,text,jsonb,uuid,integer,text,boolean,text) to service_role;
