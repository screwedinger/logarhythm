import { createServerClient } from "@supabase/ssr";
import { NextResponse,type NextRequest } from "next/server";
import { supabaseConfig } from "@/infrastructure/supabase/config";
export async function proxy(request:NextRequest){
  const cfg=supabaseConfig();
  let response=NextResponse.next({request});
  if(cfg){
    const client=createServerClient(cfg.url,cfg.key,{cookies:{getAll:()=>request.cookies.getAll(),setAll(values){values.forEach(({name,value})=>request.cookies.set(name,value));response=NextResponse.next({request});values.forEach(({name,value,options})=>response.cookies.set(name,value,options));}}});
    await client.auth.getClaims();
  }
  response.headers.set("Cache-Control","private, no-store");
  return response;
}
export const config={matcher:["/workspace/:path*","/login"]};
