import type { SupabaseClient } from "@supabase/supabase-js";
export type Nutrient={nutrient_code:string;complete_amount:number|null;known_amount:number|null;unit:string;item_count:number;known_item_count:number};
export type Meal={id:string;meal_id:string;revision_no:number;meal_type:string;occurred_at:string;notes:string|null};
export type Item={id:string;revision_id:string;food_name:string;grams:number;quantity_method:string;meal_item_nutrients:{nutrient_code:string;amount:number;lower_amount:number|null;upper_amount:number|null}[]};
export type Weight={id:string;weight_kg:number;measured_at:string};
export type Food={food_version_id:string;name:string;preparation:string;quality:string;source_reference:string|null;per_100g:Record<string,number|string|null>;aliases:string[]};
export type Day={nutrients:Nutrient[];meals:Meal[];items:Item[];status:string|null};
export type Energy={local_date:string;complete_amount:number|null;known_amount:number|null};
export async function getDay(client:SupabaseClient,owner:string,date:string):Promise<Day>{
 const [n,m,s]=await Promise.all([
 client.from("daily_nutrition").select("nutrient_code,complete_amount,known_amount,unit,item_count,known_item_count").eq("owner_id",owner).eq("local_date",date),
 client.from("current_meal_revisions").select("id,meal_id,revision_no,meal_type,occurred_at,notes").eq("owner_id",owner).eq("state","logged").eq("local_date",date).order("occurred_at").limit(100),
 client.from("daily_log_status").select("status").eq("owner_id",owner).eq("local_date",date).maybeSingle()]);
 if(n.error||m.error||s.error)throw new Error("Day unavailable");
 const meals=(m.data??[]) as Meal[];
 const items=meals.length?await client.from("meal_items").select("id,revision_id,food_name,grams,quantity_method,meal_item_nutrients(nutrient_code,amount,lower_amount,upper_amount)").eq("owner_id",owner).in("revision_id",meals.map(m=>m.id)).order("position").limit(1000):{data:[],error:null};
 if(items.error)throw new Error("Meal details unavailable");
 return {nutrients:(n.data??[]) as Nutrient[],meals,items:(items.data??[]) as Item[],status:s.data?.status??null};
}
export async function getWeights(client:SupabaseClient,owner:string):Promise<Weight[]>{
 const {data,error}=await client.from("weight_logs").select("id,weight_kg,measured_at").eq("owner_id",owner).order("measured_at",{ascending:false}).limit(90);
 if(error)throw new Error("Weights unavailable");return (data??[]) as Weight[];
}
export async function getEnergy(client:SupabaseClient,owner:string,end:string):Promise<Energy[]>{
 const start=new Date(end+"T00:00:00Z");start.setUTCDate(start.getUTCDate()-6);
 const {data,error}=await client.from("daily_nutrition").select("local_date,complete_amount,known_amount").eq("owner_id",owner).eq("nutrient_code","energy").gte("local_date",start.toISOString().slice(0,10)).lte("local_date",end).order("local_date").limit(7);
 if(error)throw new Error("Trend unavailable");return (data??[]) as Energy[];
}
export async function searchFoods(client:SupabaseClient,q:string,page:number):Promise<Food[]>{
 const {data,error}=await client.rpc("lr_search_foods",{p_query:q,p_limit:30,p_offset:page*30});
 if(error)throw new Error("Food search unavailable");return (data??[]) as Food[];
}
export function energyFor(items:Item[]):number|null{
 if(!items.length)return null;
 const values=items.map(i=>i.meal_item_nutrients.find(n=>n.nutrient_code==="energy")?.amount);
 return values.every(v=>v!=null)?values.reduce<number>((s,v)=>s+Number(v),0):null;
}
export function energyRange(items:Item[]):[number,number]|null{
 if(!items.length)return null;
 const values=items.map(i=>i.meal_item_nutrients.find(n=>n.nutrient_code==="energy"));
 if(values.some(v=>v?.lower_amount==null||v.upper_amount==null))return null;
 return [values.reduce((s,v)=>s+Number(v?.lower_amount),0),values.reduce((s,v)=>s+Number(v?.upper_amount),0)];
}
