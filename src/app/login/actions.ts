"use server";
import {redirect} from "next/navigation";
import {z} from "zod";
import {serverClient} from "@/infrastructure/supabase/server";
import {supabaseConfig} from "@/infrastructure/supabase/config";
export async function signIn(form:FormData){
  if(!supabaseConfig()) redirect("/login");
  const parsed=z.object({email:z.string().trim().email().max(254),password:z.string().min(1).max(1024)}).safeParse({email:form.get("email"),password:form.get("password")});
  if(!parsed.success) redirect("/login?error=invalid");
  const client=await serverClient();
  const {error}=await client.auth.signInWithPassword(parsed.data);
  if(error) redirect("/login?error=invalid");
  redirect("/workspace");
}
export async function signOut(){
  const client=await serverClient();
  const {error}=await client.auth.signOut({scope:"local"});
  if(error) redirect("/workspace?error=signout");
  redirect("/login");
}
