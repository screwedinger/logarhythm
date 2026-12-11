-- Versioned source comparison, range snapshots, and deferred capture infrastructure.
create table public.estimation_policies (
 code text primary key, description text not null, created_at timestamptz not null default now()
);
insert into public.estimation_policies(code,description) values
('weighted_envelope_v1','Comparable references only; weighted central value, observed minimum/maximum, multiplied by portion bounds. Not a statistical confidence interval.');
create table public.food_estimation_runs (
 food_version_id uuid primary key references public.food_versions(id) on delete restrict,
 owner_id uuid not null references public.profiles(id) on delete restrict,
 policy_code text not null references public.estimation_policies(code),
 request_key text not null, assumptions text not null, payload jsonb not null,
 created_at timestamptz not null default now(), unique(owner_id,request_key), unique(food_version_id,owner_id)
);
create index food_estimation_policy_idx on public.food_estimation_runs(policy_code);
create table public.food_reference_matches (
 estimate_version_id uuid not null references public.food_estimation_runs(food_version_id) on delete restrict,
 reference_version_id uuid not null references public.food_versions(id) on delete restrict,
 weight numeric(14,6) not null check(weight>0 and weight<=1000000),
 primary key(estimate_version_id,reference_version_id), check(estimate_version_id<>reference_version_id)
);
create index food_reference_matches_reference_idx on public.food_reference_matches(reference_version_id);
create table public.food_estimation_nutrients (
 estimate_version_id uuid not null references public.food_estimation_runs(food_version_id) on delete restrict,
 nutrient_code text not null references public.nutrients(code),
 lower_per_100g numeric(16,6) not null, central_per_100g numeric(16,6) not null, upper_per_100g numeric(16,6) not null,
 primary key(estimate_version_id,nutrient_code),
 check(lower_per_100g>=0 and lower_per_100g<=central_per_100g and central_per_100g<=upper_per_100g and upper_per_100g<=1000000)
);
create index food_estimation_nutrient_code_idx on public.food_estimation_nutrients(nutrient_code);
alter table public.meal_items add column grams_lower numeric(14,4),add column grams_upper numeric(14,4),
 add constraint meal_portion_bounds check((grams_lower is null and grams_upper is null) or
 (grams_lower is not null and grams_upper is not null and grams_lower>0 and grams_lower<=grams and grams<=grams_upper and grams_upper<=1000000));
alter table public.meal_item_nutrients add column lower_amount numeric(20,6),add column upper_amount numeric(20,6),
 add constraint meal_nutrient_bounds check((lower_amount is null and upper_amount is null) or
 (lower_amount is not null and upper_amount is not null and lower_amount>=0 and lower_amount<=amount and amount<=upper_amount and upper_amount<=10000000000));

create function logarhythm_private.create_food_estimate(p_owner uuid,p_request_key text,p_name text,p_candidates jsonb,p_assumptions text)
returns uuid language plpgsql security invoker set search_path='' as $$
declare v_id uuid; f_id uuid; src uuid; prep text; n int; req jsonb; prev public.food_estimation_runs%rowtype;
begin
 perform 1 from public.profiles where id=p_owner for update;
 if not found then raise exception 'Unknown owner'; end if;
 if p_request_key is null or length(btrim(p_request_key)) not between 1 and 200 or
 p_assumptions is null or length(btrim(p_assumptions)) not between 1 and 4000 or
 p_name is null or length(btrim(p_name)) not between 1 and 250 then raise exception 'Name, key and explicit assumptions required'; end if;
 if jsonb_typeof(p_candidates) is distinct from 'array' then raise exception 'Candidate array required'; end if;
 n:=jsonb_array_length(p_candidates);
 if n not between 2 and 20 then raise exception 'Use 2–20 comparable references'; end if;
 if exists(select 1 from jsonb_array_elements(p_candidates) c where jsonb_typeof(c.value->'weight') is distinct from 'number' or (c.value->>'weight')::numeric<=0 or (c.value->>'weight')::numeric>1000000 or round((c.value->>'weight')::numeric,6)<> (c.value->>'weight')::numeric) then raise exception 'Invalid candidate weight'; end if;
 if (select count(distinct (c.value->>'food_version_id')::uuid) from jsonb_array_elements(p_candidates) c)<>n then raise exception 'Duplicate or missing reference'; end if;
 req:=jsonb_build_object('name',p_name,'candidates',p_candidates,'assumptions',p_assumptions);
 select * into prev from public.food_estimation_runs where owner_id=p_owner and request_key=p_request_key;
 if found then
  if prev.payload<>req then raise exception 'Estimate key reused with different payload' using errcode='23505'; end if;
  return prev.food_version_id;
 end if;
 if (select count(*) from jsonb_array_elements(p_candidates) c join public.food_versions v on v.id=(c.value->>'food_version_id')::uuid join public.foods f on f.id=v.food_id
 where v.published_at is not null and v.quality in ('reference','label','calculated') and f.archived_at is null and (f.owner_id is null or f.owner_id=p_owner))<>n then raise exception 'References must be published, non-estimated and visible'; end if;
 select min(v.preparation) into prep from jsonb_array_elements(p_candidates) c join public.food_versions v on v.id=(c.value->>'food_version_id')::uuid
 having count(distinct v.preparation)=1;
 if prep is null or prep='unknown' then raise exception 'References must have the same explicit preparation state'; end if;
 select id into strict src from public.nutrition_sources where code='estimate';
 insert into public.foods(owner_id,name,kind) values(p_owner,p_name,'dish') returning id into f_id;
 insert into public.food_versions(food_id,version_no,source_id,preparation,quality,notes)
 values(f_id,1,src,prep,'estimated',p_assumptions) returning id into v_id;
 insert into public.food_estimation_runs(food_version_id,owner_id,policy_code,request_key,assumptions,payload)
 values(v_id,p_owner,'weighted_envelope_v1',p_request_key,p_assumptions,req);
 insert into public.food_reference_matches select v_id,(c.value->>'food_version_id')::uuid,(c.value->>'weight')::numeric from jsonb_array_elements(p_candidates) c;
 insert into public.food_estimation_nutrients
 select v_id,fn.nutrient_code,min(fn.amount_per_100g),round(sum(fn.amount_per_100g*m.weight)/sum(m.weight),6),max(fn.amount_per_100g)
 from public.food_reference_matches m join public.food_nutrients fn on fn.food_version_id=m.reference_version_id
 where m.estimate_version_id=v_id group by fn.nutrient_code having count(*)=n;
 insert into public.food_nutrients(food_version_id,nutrient_code,amount_per_100g)
 select v_id,nutrient_code,central_per_100g from public.food_estimation_nutrients where estimate_version_id=v_id;
 perform logarhythm_private.publish_food_version(v_id);
 return v_id;
end $$;

-- Store uncertainty at meal ingestion; existing point-valued records remain compatible.
create function logarhythm_private.snapshot_meal_range() returns trigger
language plpgsql security invoker set search_path='' as $$
declare i public.meal_items%rowtype; lo numeric; hi numeric; ref numeric;
begin
 select * into strict i from public.meal_items where id=new.meal_item_id and owner_id=new.owner_id;
 select lower_per_100g,upper_per_100g into lo,hi from public.food_estimation_nutrients
 where estimate_version_id=i.food_version_id and nutrient_code=new.nutrient_code;
 if not found and i.grams_lower is null then return new; end if;
 if lo is null then
  select amount_per_100g into strict ref from public.food_nutrients where food_version_id=i.food_version_id and nutrient_code=new.nutrient_code;
  lo:=ref;hi:=ref;
 end if;
 new.lower_amount:=round(lo*coalesce(i.grams_lower,i.grams)/100,6);
 new.upper_amount:=round(hi*coalesce(i.grams_upper,i.grams)/100,6);
 return new;
end $$;
create trigger meal_nutrient_range before insert on public.meal_item_nutrients for each row execute function logarhythm_private.snapshot_meal_range();

create table public.capture_events (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references public.profiles(id) on delete cascade,
 source text not null check(source in ('chatgpt','web','telegram','import','manual','api')),
 request_key text not null check(length(btrim(request_key)) between 1 and 200),
 raw_text text check(length(raw_text)<=20000), object_key text check(length(object_key)<=1000),
 occurred_at timestamptz not null check(isfinite(occurred_at)), created_at timestamptz not null default now(),
 unique(owner_id,source,request_key),unique(id,owner_id),check(raw_text is not null or object_key is not null)
);
create table public.processing_jobs (
 id uuid primary key default gen_random_uuid(),owner_id uuid not null,capture_id uuid not null,
 status text not null default 'queued' check(status in ('queued','running','needs_clarification','ready','completed','failed','cancelled')),
 attempts integer not null default 0 check(attempts>=0),available_at timestamptz not null default now(),
 lease_token uuid,lease_until timestamptz,error_code text, result_revision_id uuid,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 foreign key(capture_id,owner_id) references public.capture_events(id,owner_id) on delete cascade,
 foreign key(result_revision_id,owner_id) references public.meal_revisions(id,owner_id) on delete restrict,
 unique(capture_id),unique(id,owner_id),
 check((status='running' and lease_token is not null and lease_until is not null) or (status<>'running' and lease_token is null and lease_until is null)),
 check((status='completed')=(result_revision_id is not null))
);
create index processing_jobs_queue_idx on public.processing_jobs(available_at,id) where status='queued';
create index processing_jobs_lease_idx on public.processing_jobs(lease_until,id) where status='running';
create index processing_jobs_owner_idx on public.processing_jobs(owner_id,created_at desc);
create index processing_jobs_capture_owner_idx on public.processing_jobs(capture_id,owner_id);
create index processing_jobs_result_idx on public.processing_jobs(result_revision_id,owner_id);
create table public.clarification_requests (
 id uuid primary key default gen_random_uuid(),owner_id uuid not null,job_id uuid not null,
 question_key text not null,question text not null check(length(btrim(question)) between 1 and 2000),
 options jsonb,answer jsonb, status text not null default 'pending' check(status in ('pending','answered','skipped')),
 estimated_impact_kcal numeric(14,4) check(estimated_impact_kcal>=0 and estimated_impact_kcal<=100000000),
 created_at timestamptz not null default now(),resolved_at timestamptz,
 foreign key(job_id,owner_id) references public.processing_jobs(id,owner_id) on delete cascade,
 unique(job_id,question_key),
 check((status='pending' and answer is null and resolved_at is null) or (status='answered' and answer is not null and resolved_at is not null) or (status='skipped' and answer is null and resolved_at is not null))
);
create index clarification_job_owner_idx on public.clarification_requests(job_id,owner_id);
create index clarification_owner_pending_idx on public.clarification_requests(owner_id,created_at) where status='pending';
create table public.portion_observations (
 id uuid primary key default gen_random_uuid(),owner_id uuid not null references public.profiles(id) on delete cascade,
 food_id uuid not null references public.foods(id) on delete restrict,portion_label text not null check(length(btrim(portion_label)) between 1 and 100),
 grams numeric(14,4) not null check(grams>0 and grams<=1000000), observed_at timestamptz not null check(isfinite(observed_at)),
 request_key text not null check(length(btrim(request_key)) between 1 and 200),created_at timestamptz not null default now(),
 unique(owner_id,request_key)
);
create index portion_observation_food_idx on public.portion_observations(food_id);
create index portion_observation_lookup_idx on public.portion_observations(owner_id,food_id,portion_label,observed_at desc);
create function logarhythm_private.check_observed_food() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if not exists(select 1 from public.foods f where f.id=new.food_id and (f.owner_id is null or f.owner_id=new.owner_id)) then raise exception 'Food not visible to owner'; end if;
 return new;
end $$;
create trigger portion_observation_visible before insert or update on public.portion_observations for each row execute function logarhythm_private.check_observed_food();
create view public.personal_portion_stats with(security_invoker=true) as
select owner_id,food_id,portion_label,count(*) as sample_count,avg(grams) as mean_grams,
 min(grams) as min_grams,max(grams) as max_grams,stddev_samp(grams) as sample_stddev_grams
from public.portion_observations group by owner_id,food_id,portion_label;
create view public.daily_nutrition_ranges with(security_invoker=true) as
select r.owner_id,r.local_date,n.nutrient_code,count(*) as known_item_count,
 sum(n.amount) as central_known_amount,
 count(n.lower_amount) as ranged_item_count,
 case when count(n.lower_amount)=count(*) then sum(n.lower_amount) end as lower_known_amount,
 case when count(n.upper_amount)=count(*) then sum(n.upper_amount) end as upper_known_amount
from public.current_meal_revisions r join public.meal_items i on i.revision_id=r.id and i.owner_id=r.owner_id
join public.meal_item_nutrients n on n.meal_item_id=i.id and n.owner_id=i.owner_id
where r.state='logged' group by r.owner_id,r.local_date,n.nutrient_code;

create function logarhythm_private.capture_meal(p_owner uuid,p_source text,p_key text,p_at timestamptz,p_text text default null,p_object_key text default null)
returns uuid language plpgsql security invoker set search_path='' as $$
declare c public.capture_events%rowtype; j uuid;
begin
 perform 1 from public.profiles where id=p_owner for update;
 if not found then raise exception 'Unknown owner'; end if;
 select * into c from public.capture_events where owner_id=p_owner and source=p_source and request_key=p_key;
 if found then
  if c.raw_text is distinct from p_text or c.object_key is distinct from p_object_key or c.occurred_at is distinct from p_at then raise exception 'Capture key collision' using errcode='23505'; end if;
 else
  insert into public.capture_events(owner_id,source,request_key,occurred_at,raw_text,object_key) values(p_owner,p_source,p_key,p_at,p_text,p_object_key) returning * into c;
 end if;
 insert into public.processing_jobs(owner_id,capture_id) values(p_owner,c.id) on conflict(capture_id) do nothing;
 select id into strict j from public.processing_jobs where capture_id=c.id;
 return j;
end $$;

do $$ declare t text; begin
 foreach t in array array['estimation_policies','food_estimation_runs','food_reference_matches','food_estimation_nutrients','capture_events','processing_jobs','clarification_requests','portion_observations'] loop
 execute format('alter table public.%I enable row level security',t);
 execute format('revoke all on public.%I from public,anon,authenticated,service_role',t);
 execute format('grant select on public.%I to authenticated,service_role',t);
 end loop;
 foreach t in array array['food_estimation_runs','capture_events','processing_jobs','clarification_requests','portion_observations'] loop
 execute format('create policy owner_read on public.%I for select to authenticated using (owner_id in (select id from public.profiles where auth_user_id=(select auth.uid())))',t);
 end loop;
end $$;
create policy estimation_policy_read on public.estimation_policies for select to authenticated using(true);
create policy match_read on public.food_reference_matches for select to authenticated using(exists(select 1 from public.food_estimation_runs e where e.food_version_id=estimate_version_id));
create policy range_read on public.food_estimation_nutrients for select to authenticated using(exists(select 1 from public.food_estimation_runs e where e.food_version_id=estimate_version_id));
grant insert on public.food_estimation_runs,public.food_reference_matches,public.food_estimation_nutrients,public.capture_events,public.processing_jobs,public.clarification_requests,public.portion_observations to service_role;
grant update on public.processing_jobs,public.clarification_requests to service_role;
revoke all on public.personal_portion_stats,public.daily_nutrition_ranges from public,anon,authenticated,service_role;
grant select on public.personal_portion_stats,public.daily_nutrition_ranges to authenticated,service_role;
revoke all on function logarhythm_private.create_food_estimate(uuid,text,text,jsonb,text),logarhythm_private.capture_meal(uuid,text,text,timestamptz,text,text),logarhythm_private.snapshot_meal_range(),logarhythm_private.check_observed_food() from public,anon,authenticated,service_role;
grant execute on function logarhythm_private.create_food_estimate(uuid,text,text,jsonb,text),logarhythm_private.capture_meal(uuid,text,text,timestamptz,text,text) to service_role;

CREATE OR REPLACE FUNCTION logarhythm_private.save_meal(p_owner uuid, p_source text, p_request_key text, p_occurred_at timestamp with time zone, p_meal_type text, p_items jsonb, p_meal uuid DEFAULT NULL::uuid, p_expected_revision integer DEFAULT NULL::integer, p_notes text DEFAULT NULL::text, p_void boolean DEFAULT false, p_timezone text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SET search_path TO ''
 SET "TimeZone" TO 'UTC'
AS $function$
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
  insert into public.meal_items(revision_id,owner_id,position,food_version_id,food_name,grams,reported_quantity,reported_unit,quantity_method,notes,grams_lower,grams_upper)
   values(rid,p_owner,pos,vid,label,grams,quantity,item->>'reported_unit',item->>'quantity_method',item->>'notes',(item->>'grams_lower')::numeric,(item->>'grams_upper')::numeric) returning id into iid;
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
end $function$
;
