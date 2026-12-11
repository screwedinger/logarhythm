"use server";
import {z} from "zod";
import {redirect} from "next/navigation";
import {requireUser} from "@/infrastructure/supabase/server";
const key=z.string().uuid();
const timestamp=z.string().datetime({offset:true});
const item=z.object({food_version_id:z.string().uuid(),grams:z.number().min(.1).max(5000),quantity_method:z.enum(["weighed","estimated","portion","label"])});
function readJson(value:FormDataEntryValue|null):unknown{try{return JSON.parse(String(value));}catch{return null;}}
export async function logMeal(form:FormData){
 const client=await requireUser();
 const parsed=z.object({p_key:key,p_at:timestamp,p_type:z.enum(["breakfast","lunch","dinner","snack","other"]),p_items:z.array(item).min(1).max(40),p_notes:z.string().max(2000)}).safeParse({p_key:form.get("key"),p_at:form.get("at"),p_type:form.get("type"),p_items:readJson(form.get("items")),p_notes:form.get("notes")??""});
 if(!parsed.success)redirect("/workspace?view=log&error=validation");
 const {error}=await client.rpc("lr_log_meal",parsed.data);
 if(error)redirect("/workspace?view=log&error=save");
 redirect("/workspace?view=diary&saved=meal");
}
export async function logWeight(form:FormData){
 const client=await requireUser();
 const parsed=z.object({p_key:key,p_at:timestamp,p_kg:z.number().min(1).max(1000)}).safeParse({p_key:form.get("key"),p_at:form.get("at"),p_kg:Number(form.get("kg"))});
 if(!parsed.success)redirect("/workspace?view=body&error=validation");
 const {error}=await client.rpc("lr_log_weight",parsed.data);
 if(error)redirect("/workspace?view=body&error=save");
 redirect("/workspace?view=body&saved=weight");
}
export async function voidMeal(form:FormData){
 const client=await requireUser();
 const parsed=z.object({p_key:key,p_at:timestamp,p_meal:key,p_expected:z.number().int().positive()}).safeParse({p_key:form.get("key"),p_at:form.get("at"),p_meal:form.get("meal"),p_expected:Number(form.get("revision"))});
 if(!parsed.success)redirect("/workspace?view=diary&error=validation");
 const {error}=await client.rpc("lr_log_meal",{...parsed.data,p_type:"other",p_items:[],p_void:true});
 if(error)redirect("/workspace?view=diary&error=save");
 redirect("/workspace?view=diary&saved=void");
}
