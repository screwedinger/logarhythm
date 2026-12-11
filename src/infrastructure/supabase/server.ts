import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { supabaseConfig } from "./config";
export async function serverClient() {
  const cfg = supabaseConfig();
  if (!cfg) throw new Error("Database not configured");
  const store = await cookies();
  return createServerClient(cfg.url,cfg.key,{cookies:{getAll:()=>store.getAll(),setAll(values){try{values.forEach(({name,value,options})=>store.set(name,value,options));}catch{/* refreshed by proxy */}}}});
}
export async function requireUser() {
  if (!supabaseConfig()) redirect("/login");
  const client=await serverClient();
  const {data,error}=await client.auth.getUser();
  if(error||!data.user) redirect("/login");
  return client;
}
