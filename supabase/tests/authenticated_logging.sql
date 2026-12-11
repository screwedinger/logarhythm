do $test$
declare a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); o uuid; other_o uuid; f uuid; r uuid; m uuid; w uuid; t timestamptz:=now(); x numeric; denied boolean;
begin
begin
insert into auth.users(id,aud,role) values(a,'authenticated','authenticated'),(b,'authenticated','authenticated');
select id into strict f from public.food_versions where source_reference='fdc:168878';
perform set_config('request.jwt.claim.sub',a::text,true);
execute 'set local role authenticated';
o:=public.lr_profile();
r:=public.lr_log_meal('api-test-meal',t,'lunch',jsonb_build_array(jsonb_build_object('food_version_id',f,'grams',200,'quantity_method','weighed')));
if public.lr_log_meal('api-test-meal',t,'lunch',jsonb_build_array(jsonb_build_object('food_version_id',f,'grams',200,'quantity_method','weighed')))<>r then raise exception 'Meal retry failed';end if;
select meal_id into strict m from public.meal_revisions where id=r;
select complete_amount into x from public.daily_nutrition where owner_id=o and nutrient_code='energy';
if x is distinct from 260::numeric then raise exception 'Wrong energy';end if;
w:=public.lr_log_weight('api-test-weight',t,75.25);
if public.lr_log_weight('api-test-weight',t,75.25)<>w then raise exception 'Weight retry failed';end if;
if not exists(select 1 from public.lr_search_foods('atta',30,0) where source_reference='fdc:168893') then raise exception 'Search alias failed';end if;
execute 'reset role';
perform set_config('request.jwt.claim.sub',b::text,true);
execute 'set local role authenticated';
other_o:=public.lr_profile();
if other_o=o or exists(select 1 from public.meals where id=m) then raise exception 'Tenant visibility failed';end if;
denied:=false;
begin perform public.lr_log_meal('api-attack',t,'lunch',jsonb_build_array(jsonb_build_object('food_version_id',f,'grams',100,'quantity_method','weighed')),null,m,1,false);exception when no_data_found then denied:=true;end;
if not denied then raise exception 'Cross-tenant correction permitted';end if;
execute 'reset role';
perform set_config('request.jwt.claim.sub',a::text,true);
execute 'set local role authenticated';
perform public.lr_log_meal('api-void',t,'lunch','[]',null,m,1,true);
if exists(select 1 from public.daily_nutrition where owner_id=o) then raise exception 'Void not excluded';end if;
execute 'reset role';
if has_function_privilege('anon','public.lr_profile()','EXECUTE') or has_table_privilege('authenticated','public.meals','INSERT') then raise exception 'Excess grant';end if;
raise exception using errcode='ZX001',message='rollback synthetic fixtures';
exception when sqlstate 'ZX001' then null;
end;
end $test$;
select 'PASS profile, authenticated meal/weight logging, retries, search, tenant isolation, cross-tenant edit rejection, void, grants' as result;