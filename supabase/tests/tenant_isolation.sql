do $test$
declare u uuid; v uuid; a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); f uuid; g uuid; s uuid; ver uuid; otherver uuid; n bigint;
begin
 begin
 insert into auth.users(id,aud,role) values(a,'authenticated','authenticated'),(b,'authenticated','authenticated');
 insert into public.profiles(auth_user_id) values(a) returning id into u;
 insert into public.profiles(auth_user_id) values(b) returning id into v;
 select id into strict s from public.nutrition_sources where code='manual';
 insert into public.foods(owner_id,name,kind) values(u,'Synthetic A','ingredient') returning id into f;
 insert into public.foods(owner_id,name,kind) values(v,'Synthetic B','ingredient') returning id into g;
 insert into public.food_versions(food_id,version_no,source_id,preparation,quality) values(f,1,s,'raw','reference') returning id into ver;
 insert into public.food_versions(food_id,version_no,source_id,preparation,quality) values(g,1,s,'raw','reference') returning id into otherver;
 insert into public.food_nutrients values(ver,'energy',100),(otherver,'energy',200);
 perform logarhythm_private.publish_food_version(ver);
 perform logarhythm_private.publish_food_version(otherver);
 perform logarhythm_private.save_meal(u,'manual','rls-a',now(),'lunch',jsonb_build_array(jsonb_build_object('food_version_id',ver,'grams',100,'quantity_method','weighed')));
 perform logarhythm_private.save_meal(v,'manual','rls-b',now(),'lunch',jsonb_build_array(jsonb_build_object('food_version_id',otherver,'grams',100,'quantity_method','weighed')));
 perform set_config('request.jwt.claim.sub',a::text,true);
 execute 'set local role authenticated';
 select count(*) into n from public.profiles;
 if n<>1 or not exists(select 1 from public.profiles where id=u) then raise exception 'Profile RLS failure'; end if;
 if exists(select 1 from public.foods where id=g) or exists(select 1 from public.food_versions where id=otherver) then raise exception 'Food RLS failure'; end if;
 if exists(select 1 from public.meals where owner_id=v) or exists(select 1 from public.meal_revisions where owner_id=v) or exists(select 1 from public.meal_items where owner_id=v) or exists(select 1 from public.meal_item_nutrients where owner_id=v) then raise exception 'Ledger RLS failure'; end if;
 if not exists(select 1 from public.daily_nutrition where owner_id=u and nutrient_code='energy' and complete_amount=100) or exists(select 1 from public.daily_nutrition where owner_id=v) or exists(select 1 from public.weekly_nutrition where owner_id=v) then raise exception 'View RLS failure'; end if;
 execute 'reset role';
 raise exception using errcode='ZX001',message='Rollback successful synthetic test';
 exception when sqlstate 'ZX001' then null;
 end;
end $test$;
select 'PASS: authenticated JWT role isolates profiles, private foods, versions, meal ledger, daily and weekly views; fixtures rolled back' as result;