-- Run inside an exception subtransaction to roll back all synthetic fixtures.
do $test$
declare u uuid; v uuid; f uuid; fv uuid; f2 uuid; rv uuid; src uuid; rid uuid; rid2 uuid; mid uuid; payload jsonb; x numeric; n bigint; blocked boolean; at_time timestamptz:='2026-12-11 20:00:00+00';
begin
 begin
 insert into public.profiles default values returning id into u;
 insert into public.profiles default values returning id into v;
 select id into strict src from public.nutrition_sources where code='manual';
 insert into public.foods(owner_id,name,kind) values(u,'Synthetic ingredient','ingredient') returning id into f;
 insert into public.food_versions(food_id,version_no,source_id,preparation,quality) values(f,1,src,'raw','reference') returning id into fv;
 insert into public.food_nutrients values(fv,'energy',200),(fv,'protein',10);
 perform logarhythm_private.publish_food_version(fv);
 blocked:=false; begin update public.food_nutrients set amount_per_100g=300 where food_version_id=fv; exception when raise_exception then blocked:=true; end;
 if not blocked then raise exception 'Published nutrient edit allowed'; end if;
 insert into public.foods(owner_id,name,kind) values(u,'Synthetic recipe','recipe') returning id into f2;
 insert into public.food_versions(food_id,version_no,source_id,preparation,quality,recipe_yield_g) values(f2,1,src,'cooked','calculated',80) returning id into rv;
 insert into public.recipe_items values(rv,1,fv,100);
 perform logarhythm_private.publish_food_version(rv);
 select amount_per_100g into x from public.food_nutrients where food_version_id=rv and nutrient_code='energy';
 if x is distinct from 250::numeric then raise exception 'Recipe calculation failed: %',x; end if;
 payload:=jsonb_build_array(jsonb_build_object('food_version_id',rv,'grams',40,'quantity_method','weighed'));
 rid:=logarhythm_private.save_meal(u,'chatgpt','test-a',at_time,'dinner',payload);
 rid2:=logarhythm_private.save_meal(u,'chatgpt','test-a',at_time,'dinner',payload);
 if rid is distinct from rid2 then raise exception 'Idempotency failed'; end if;
 select meal_id into mid from public.meal_revisions where id=rid;
 select complete_amount into x from public.daily_nutrition where owner_id=u and local_date='2026-12-12' and nutrient_code='energy';
 if x is distinct from 100::numeric then raise exception 'Daily amount or IST boundary failed: %',x; end if;
 select known_item_count into n from public.daily_nutrition where owner_id=u and local_date='2026-12-12' and nutrient_code='fiber';
 if n is distinct from 0::bigint then raise exception 'Missing nutrient count failed'; end if;
 if exists(select 1 from public.daily_nutrition where owner_id=u and nutrient_code='fiber' and complete_amount is not null) then raise exception 'Unknown nutrient treated as zero'; end if;
 blocked:=false; begin perform logarhythm_private.save_meal(v,'chatgpt','test-other',at_time,'dinner',payload); exception when no_data_found then blocked:=true; end;
 if not blocked then raise exception 'Cross-tenant food access allowed'; end if;
 blocked:=false; begin perform logarhythm_private.save_meal(u,'chatgpt','test-a',at_time,'lunch',payload); exception when unique_violation then blocked:=true; end;
 if not blocked then raise exception 'Idempotency collision accepted'; end if;
 rid2:=logarhythm_private.save_meal(u,'chatgpt','test-b',at_time,'dinner',jsonb_build_array(jsonb_build_object('food_version_id',rv,'grams',80,'quantity_method','weighed')),mid,1);
 select complete_amount into x from public.daily_nutrition where owner_id=u and nutrient_code='energy';
 if x is distinct from 200::numeric then raise exception 'Revision aggregation failed: %',x; end if;
 blocked:=false; begin perform logarhythm_private.save_meal(u,'chatgpt','test-stale',at_time,'dinner',payload,mid,1); exception when serialization_failure then blocked:=true; end;
 if not blocked then raise exception 'Stale revision accepted'; end if;
 perform logarhythm_private.save_meal(u,'chatgpt','test-void',at_time,'dinner','[]',mid,2,null,true);
 if exists(select 1 from public.daily_nutrition where owner_id=u) then raise exception 'Void still counted'; end if;
 select count(*) into n from public.meal_revisions where meal_id=mid;
 if n<>3 then raise exception 'History missing'; end if;
 if has_table_privilege('anon','public.meals','SELECT') or has_table_privilege('authenticated','public.meals','INSERT') or has_function_privilege('authenticated','logarhythm_private.save_meal(uuid,text,text,timestamptz,text,jsonb,uuid,integer,text,boolean,text)','EXECUTE') then raise exception 'Unexpected client grants'; end if;
 raise exception using errcode='ZX001',message='Rollback successful synthetic test';
 exception when sqlstate 'ZX001' then null;
 end;
end $test$;
select 'PASS: publication, immutability, recipe yield, duplicate retry, IST day, missing nutrients, tenant food isolation, key collision, corrections, stale revisions, void, history, API grants; fixtures rolled back' as result;