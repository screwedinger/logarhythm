"use server";
import {redirect} from "next/navigation";
import {headers} from "next/headers";
import {z} from "zod";
import {serverClient} from "@/infrastructure/supabase/server";
import {supabaseConfig} from "@/infrastructure/supabase/config";

const credentials=z.object({email:z.string().trim().email().max(254),password:z.string().min(1).max(1024)});
export async function signIn(form:FormData){
  if(!supabaseConfig()) redirect("/login?error=config");
  const parsed=credentials.safeParse({email:form.get("email"),password:form.get("password")});
  if(!parsed.success) redirect("/login?error=invalid");
  const client=await serverClient();
  const {error}=await client.auth.signInWithPassword(parsed.data);
  if(error) redirect("/login?error=invalid");
  redirect("/workspace");
}
export async function signUp(form:FormData){
  if(!supabaseConfig()) redirect("/login?mode=signup&error=config");
  const parsed=credentials.extend({password:z.string().min(8).max(128)}).safeParse({email:form.get("email"),password:form.get("password")});
  if(!parsed.success||parsed.data.password!==form.get("confirm")) redirect("/login?mode=signup&error=validation");
  const client=await serverClient();
  const {data,error}=await client.auth.signUp(parsed.data);
  if(error) redirect("/login?mode=signup&error=signup");
  if(data.session) redirect("/workspace");
  redirect("/login?notice=confirm");
}
export async function signOut(){
  const client=await serverClient();
  const {error}=await client.auth.signOut({scope:"local"});
  if(error) redirect("/workspace?error=signout");
  redirect("/login");
}

export async function signInWithGoogle(){
  if(!supabaseConfig()) redirect("/login?error=config");
  const h=await headers();
  // Server Actions validate the browser Origin against the request host.
  // Supabase additionally enforces its exact callback allowlist.
  const rawOrigin=h.get("origin");
  let origin:URL;
  try { origin=new URL(rawOrigin??""); }
  catch { redirect("/login?error=oauth"); }
  const host=h.get("x-forwarded-host")??h.get("host");
  if(origin.host!==host || (origin.protocol!=="https:" && !(origin.protocol==="http:" && ["localhost","127.0.0.1"].includes(origin.hostname)))) redirect("/login?error=oauth");
  const client=await serverClient();
  const {data,error}=await client.auth.signInWithOAuth({
    provider:"google",
    options:{redirectTo:new URL("/auth/callback",origin).href,skipBrowserRedirect:true},
  });
  if(error||!data.url) redirect("/login?error=oauth");
  redirect(data.url);
}
