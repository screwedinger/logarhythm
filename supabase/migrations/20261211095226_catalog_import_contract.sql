-- Extend catalog to preserve all 31 nutrient fields from the selected FDC mirror.
insert into public.nutrients(code,name,unit,sort_order) values
('monounsaturated_fat','Monounsaturated fat','g',19),
('polyunsaturated_fat','Polyunsaturated fat','g',20),
('cholesterol','Cholesterol','mg',21),
('phosphorus','Phosphorus','mg',22),
('vitamin_e','Vitamin E','mg',23),
('vitamin_k','Vitamin K','ug',24),
('vitamin_b6','Vitamin B6','mg',25),
('thiamin','Thiamin','mg',26),
('riboflavin','Riboflavin','mg',27),
('niacin','Niacin','mg',28),
('caffeine','Caffeine','mg',29),
('alcohol','Alcohol','g',30),
('water','Water','g',31);
-- Stable source identity, not fuzzy name matching.
create unique index food_versions_fdc_source_ref_unique on public.food_versions(source_id,source_reference)
where source_reference like 'fdc:%';
create function logarhythm_private.import_fdc_food(p_source uuid,p_record jsonb) returns uuid
language plpgsql security invoker set search_path='' as $$
declare ref text; fid uuid; vid uuid; existing public.food_versions%rowtype; source_code text; n record; pr record; alias text;
begin
 select code into strict source_code from public.nutrition_sources where id=p_source;
 if source_code not like 'usda_fdc_%' then raise exception 'Not an FDC catalog source'; end if;
 if jsonb_typeof(p_record) is distinct from 'object' or coalesce(p_record->>'fdc_id','') !~ '^[0-9]+$' or
 jsonb_typeof(p_record->'nutrients') is distinct from 'object' or
 jsonb_typeof(p_record->'portions') is distinct from 'array' or
 jsonb_typeof(p_record->'aliases') is distinct from 'array' or
 not ((p_record->'nutrients') ? 'energy') or
 (p_record->'nutrients'->>'energy') is null or
 coalesce(p_record->>'name','')='' or coalesce(p_record->>'description','')='' then
  raise exception 'Invalid catalog input';
 end if;
 ref:='fdc:'||(p_record->>'fdc_id');
 -- Source row lock keeps retries and duplicate imports safe.
 perform 1 from public.nutrition_sources where id=p_source for update;
 select * into existing from public.food_versions where source_id=p_source and source_reference=ref;
 if found then
  if existing.published_at is null or existing.preparation is distinct from p_record->>'preparation'
     or existing.quality is distinct from p_record->>'quality'
     or existing.notes is distinct from p_record->>'description'
     or exists(select 1 from public.foods where id=existing.food_id and (owner_id is not null or name is distinct from p_record->>'name' or kind is distinct from p_record->>'kind'))
     or (select jsonb_object_agg(nutrient_code,amount_per_100g) from public.food_nutrients where food_version_id=existing.id) is distinct from p_record->'nutrients'
     or coalesce((select jsonb_object_agg(label,grams) from public.food_portions where food_version_id=existing.id),'{}'::jsonb) is distinct from coalesce((select jsonb_object_agg(value->>'label',(value->>'grams')::numeric) from jsonb_array_elements(p_record->'portions')),'{}'::jsonb)
    then raise exception 'Existing FDC record differs; review as a new version/release'; end if;
  vid:=existing.id; fid:=existing.food_id;
 else
  insert into public.foods(name,kind) values(p_record->>'name',p_record->>'kind') returning id into fid;
  insert into public.food_versions(food_id,version_no,source_id,source_reference,preparation,quality,notes)
   values(fid,1,p_source,ref,p_record->>'preparation',p_record->>'quality',p_record->>'description') returning id into vid;
  for n in select key,value from jsonb_each(p_record->'nutrients') loop
   if jsonb_typeof(n.value)<>'number' then raise exception 'Nutrient value must be numeric'; end if;
   insert into public.food_nutrients values(vid,n.key,(n.value::text)::numeric);
  end loop;
  for pr in select value from jsonb_array_elements(p_record->'portions') loop
   insert into public.food_portions(food_version_id,label,grams,source_note)
   values(vid,pr.value->>'label',(pr.value->>'grams')::numeric,'USDA household portion; imported via CalorTracker mirror');
  end loop;
  perform logarhythm_private.publish_food_version(vid);
 end if;
 for alias in select value from jsonb_array_elements_text(p_record->'aliases') loop
  insert into public.food_aliases(food_id,alias,locale) values(fid,alias,'en-IN') on conflict(food_id,alias,locale) do nothing;
 end loop;
 return vid;
end $$;
revoke all on function logarhythm_private.import_fdc_food(uuid,jsonb) from public,anon,authenticated,service_role;
-- Catalog search is intentionally read-only and respects the underlying RLS policies.
create view public.food_catalog_search with (security_invoker=true) as
select f.id as food_id,f.name,f.owner_id,f.kind,v.id as food_version_id,v.version_no,
 v.preparation,v.quality,v.source_reference,v.notes as source_description,s.code as source_code,
 s.dataset_release,case when v.source_reference like 'fdc:%' then 'https://fdc.nal.usda.gov/food-details/'||substring(v.source_reference from 5)||'/nutrients' end as source_food_url,
 coalesce((select jsonb_object_agg(n.nutrient_code,n.amount_per_100g) from public.food_nutrients n where n.food_version_id=v.id),'{}'::jsonb) as per_100g,
 coalesce((select array_agg(a.alias order by a.alias) from public.food_aliases a where a.food_id=f.id),array[]::text[]) as aliases
from public.foods f cross join lateral
 (select * from public.food_versions x where x.food_id=f.id and x.published_at is not null order by x.version_no desc limit 1) v
join public.nutrition_sources s on s.id=v.source_id where f.archived_at is null;
revoke all on public.food_catalog_search from public,anon,authenticated,service_role;
grant select on public.food_catalog_search to authenticated,service_role;
