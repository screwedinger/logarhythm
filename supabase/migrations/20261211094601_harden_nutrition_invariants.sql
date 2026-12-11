-- Security and integrity hardening following initial catalog/advisor inspection.
create index meal_revisions_meal_owner_fk_idx on public.meal_revisions(meal_id,owner_id);
create index meal_items_revision_owner_fk_idx on public.meal_items(revision_id,owner_id);
create index meal_item_nutrients_item_owner_fk_idx on public.meal_item_nutrients(meal_item_id,owner_id);
create index meal_images_revision_owner_fk_idx on public.meal_images(revision_id,owner_id);
create policy ingest_deny_clients on public.ingest_requests for all to authenticated using(false) with check(false);
-- Existing Supabase event-trigger helper is not an application RPC.
do $$ begin
 if to_regprocedure('public.rls_auto_enable()') is not null then
  execute 'revoke execute on function public.rls_auto_enable() from public, anon, authenticated';
 end if;
end $$;

-- Default-deny future API privileges, while migrations explicitly grant intended access.
alter default privileges for role postgres in schema public revoke all on tables from anon,authenticated,service_role;
alter default privileges for role postgres in schema public revoke all on sequences from anon,authenticated,service_role;
alter default privileges for role postgres in schema public revoke execute on functions from anon,authenticated,service_role;
alter default privileges for role postgres revoke execute on functions from public;

create function logarhythm_private.guard_food_identity() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 if old.owner_id is distinct from new.owner_id or old.kind is distinct from new.kind then
  raise exception 'Food ownership and kind cannot be changed';
 end if;
 return new;
end $$;
create trigger food_identity_immutable before update on public.foods
for each row execute function logarhythm_private.guard_food_identity();

-- Block deletion and modification of published reference versions.
create or replace function logarhythm_private.guard_food_version() returns trigger
language plpgsql security invoker set search_path='' as $$
declare k text; o uuid;
begin
 if tg_op <> 'INSERT' and old.published_at is not null then
  raise exception 'Published food versions are immutable';
 end if;
 if tg_op='DELETE' then return old; end if;
 if tg_op='INSERT' and new.published_at is not null then raise exception 'Insert a draft before publishing'; end if;
 if tg_op='UPDATE' then
  if old.food_id is distinct from new.food_id or old.version_no is distinct from new.version_no then
   raise exception 'Food version identity cannot change';
  end if;
  if new.published_at is not null then
   select kind,owner_id into strict k,o from public.foods where id=new.food_id;
   if not exists(select 1 from public.food_nutrients where food_version_id=new.id and nutrient_code='energy') then
    raise exception 'Energy reference required';
   end if;
   if k='recipe' then
    if new.recipe_yield_g is null or new.quality<>'calculated' or not exists(select 1 from public.recipe_items where recipe_version_id=new.id) then
     raise exception 'Recipe requires ingredients, yield and calculated quality';
    end if;
    if exists(select 1 from public.recipe_items i join public.food_versions v on v.id=i.ingredient_version_id join public.foods f on f.id=v.food_id
      where i.recipe_version_id=new.id and (v.published_at is null or (f.owner_id is not null and f.owner_id is distinct from o))) then
     raise exception 'Recipe requires published, visible ingredients';
    end if;
    if exists(
      with expected as (
       select fn.nutrient_code,round(sum(fn.amount_per_100g*i.grams)/new.recipe_yield_g,6) as amount
       from public.recipe_items i join public.food_nutrients fn on fn.food_version_id=i.ingredient_version_id
       where i.recipe_version_id=new.id group by fn.nutrient_code
       having count(*)=(select count(*) from public.recipe_items where recipe_version_id=new.id)
      ), actual as (select nutrient_code,amount_per_100g as amount from public.food_nutrients where food_version_id=new.id)
      select 1 from expected e full join actual a using(nutrient_code) where e.amount is distinct from a.amount
    ) then raise exception 'Recipe nutrient values do not match ingredients and yield'; end if;
   elsif new.recipe_yield_g is not null or exists(select 1 from public.recipe_items where recipe_version_id=new.id) then
    raise exception 'Only recipe foods may contain recipe ingredients';
   end if;
  end if;
 end if;
 return new;
end $$;
create trigger food_version_insert_guard before insert on public.food_versions
for each row execute function logarhythm_private.guard_food_version();
create trigger food_version_delete_guard before delete on public.food_versions
for each row execute function logarhythm_private.guard_food_version();

-- Append-only meal history (whole-account deletion remains an explicit privileged workflow).
create function logarhythm_private.reject_ledger_update() returns trigger
language plpgsql security invoker set search_path='' as $$
begin raise exception 'Meal history is append-only; create a new revision'; end $$;
create trigger meal_revision_no_update before update on public.meal_revisions for each row execute function logarhythm_private.reject_ledger_update();
create trigger meal_item_no_update before update on public.meal_items for each row execute function logarhythm_private.reject_ledger_update();
create trigger meal_snapshot_no_update before update on public.meal_item_nutrients for each row execute function logarhythm_private.reject_ledger_update();
create trigger ingest_no_update before update on public.ingest_requests for each row execute function logarhythm_private.reject_ledger_update();
-- Service role is a trusted server role, but must not edit/delete historical records via direct DML.
revoke update,delete on public.meal_revisions,public.meal_items,public.meal_item_nutrients,public.ingest_requests from service_role;
revoke delete on public.meals,public.profiles from service_role;

-- Pin timezone on meal RPC for stable serialization of retries across sessions.
alter function logarhythm_private.save_meal(uuid,text,text,timestamptz,text,jsonb,uuid,integer,text,boolean,text) set timezone='UTC';

create or replace view public.current_meal_revisions with (security_invoker=true) as
select r.* from public.meals m cross join lateral
 (select x.* from public.meal_revisions x where x.meal_id=m.id and x.owner_id=m.owner_id order by x.revision_no desc limit 1) r;
create view public.effective_nutrition_goals with (security_invoker=true) as
select g.id,g.owner_id,g.effective_from,
 lead(g.effective_from) over(partition by g.owner_id order by g.effective_from) as effective_until_exclusive
from public.nutrition_goals g;
create view public.latest_weight with (security_invoker=true) as
select distinct on(owner_id) * from public.weight_logs order by owner_id,measured_at desc,created_at desc,id desc;
revoke all on public.effective_nutrition_goals,public.latest_weight from public,anon,authenticated,service_role;
grant select on public.effective_nutrition_goals,public.latest_weight to authenticated,service_role;
revoke all on all functions in schema logarhythm_private from public,anon,authenticated;
-- Metadata for user-facing export and external sync; provider secrets stay outside the DB.
create table public.integration_accounts (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references public.profiles(id) on delete cascade,
 provider text not null check(provider in ('telegram','apple_health','fitbit','other')),
 external_subject text not null check(length(btrim(external_subject)) between 1 and 250),
 connected_at timestamptz not null default now(), revoked_at timestamptz,
 unique(provider,external_subject), unique(id,owner_id)
);
create index integration_accounts_owner_idx on public.integration_accounts(owner_id);
alter table public.integration_accounts enable row level security;
revoke all on public.integration_accounts from public,anon,authenticated,service_role;
grant select,insert,update,delete on public.integration_accounts to service_role;
create policy integration_deny_clients on public.integration_accounts for all to authenticated using(false) with check(false);
