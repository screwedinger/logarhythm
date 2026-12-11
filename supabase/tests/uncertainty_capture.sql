do $test$
declare u uuid; a uuid; b uuid; e uuid; rid uuid; j uuid; q uuid; x numeric; l numeric; h numeric; t timestamptz:='2026-12-11 08:00+00'; candidates jsonb;
begin
begin
insert into public.profiles default values returning id into u;
select id into strict a from public.food_versions where source_reference='fdc:168878';
select id into strict b from public.food_versions where source_reference='fdc:168875';
candidates:=jsonb_build_array(jsonb_build_object('food_version_id',a,'weight',1),jsonb_build_object('food_version_id',b,'weight',1));
e:=logarhythm_private.create_food_estimate(u,'synthetic-range','Synthetic cooked rice comparison',candidates,'Synthetic test of weighted envelope; not a recommended substitution.');
if logarhythm_private.create_food_estimate(u,'synthetic-range','Synthetic cooked rice comparison',candidates,'Synthetic test of weighted envelope; not a recommended substitution.')<>e then raise exception 'estimate retry failed';end if;
select lower_per_100g,central_per_100g,upper_per_100g into l,x,h from public.food_estimation_nutrients where estimate_version_id=e and nutrient_code='energy';
if (l,x,h) is distinct from (112::numeric,121::numeric,130::numeric) then raise exception 'reference envelope failed %,%,%',l,x,h;end if;
rid:=logarhythm_private.save_meal(u,'chatgpt','synthetic-range-meal',t,'lunch',jsonb_build_array(jsonb_build_object('food_version_id',e,'grams',200,'grams_lower',150,'grams_upper',250,'quantity_method','estimated')));
select lower_known_amount,central_known_amount,upper_known_amount into l,x,h from public.daily_nutrition_ranges where owner_id=u and nutrient_code='energy';
if (l,x,h) is distinct from (168::numeric,242::numeric,325::numeric) then raise exception 'meal envelope failed %,%,%',l,x,h;end if;
j:=logarhythm_private.capture_meal(u,'chatgpt','synthetic-capture',t,'Synthetic meal');
if logarhythm_private.capture_meal(u,'chatgpt','synthetic-capture',t,'Synthetic meal')<>j then raise exception 'capture retry failed';end if;
if not exists(select 1 from public.processing_jobs where id=j and status='queued') then raise exception 'queue missing';end if;
insert into public.clarification_requests(owner_id,job_id,question_key,question,estimated_impact_kcal) values(u,j,'oil','How much oil?',80) returning id into q;
if not exists(select 1 from public.clarification_requests where id=q and status='pending') then raise exception 'question missing';end if;
insert into public.portion_observations(owner_id,food_id,portion_label,grams,observed_at,request_key) select u,food_id,'test bowl',100,t,'portion1' from public.food_versions where id=a;
insert into public.portion_observations(owner_id,food_id,portion_label,grams,observed_at,request_key) select u,food_id,'test bowl',200,t,'portion2' from public.food_versions where id=a;
select mean_grams into x from public.personal_portion_stats where owner_id=u and portion_label='test bowl';
if x<>150 then raise exception 'portion stats failed';end if;
raise exception using errcode='ZX001',message='rollback test fixtures';
exception when sqlstate 'ZX001' then null;
end;
end $test$;
select 'PASS weighted envelope, portion bounds, estimate retry, capture retry, queue, question, personal portions' as result;