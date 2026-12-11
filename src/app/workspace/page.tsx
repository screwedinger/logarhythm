import Link from "next/link";
import {redirect} from "next/navigation";
import {serverClient} from "@/infrastructure/supabase/server";
import {supabaseConfig} from "@/infrastructure/supabase/config";
import {localDate} from "@/domain/nutrition/presentation";
import {WorkspaceShell} from "./shell";
export const dynamic="force-dynamic";
export default async function Workspace({searchParams}:{searchParams:Promise<{view?:string;date?:string}>}){
 const config=supabaseConfig();if(!config)redirect("/login");
 const client=await serverClient();
 const {data,error}=await client.auth.getClaims();
 const userId=data?.claims.sub;if(error||!userId)redirect("/login");
 let profile=await client.from("profiles").select("id,timezone").eq("auth_user_id",userId).maybeSingle();
 if(!profile.error&&!profile.data){const r=await client.rpc("lr_profile");if(!r.error)profile=await client.from("profiles").select("id,timezone").eq("auth_user_id",userId).maybeSingle();}
 if(profile.error||!profile.data)return <main className="lr-public lr-auth-light"><h1>Workspace unavailable</h1><Link href="/workspace">Retry</Link></main>;
 const p=await searchParams;const now=new Date();const zone=profile.data.timezone;
 const date=typeof p.date==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(p.date)&&!Number.isNaN(Date.parse(p.date))?p.date:localDate(zone,now);
 const view=p.view==="diary"||p.view==="log"||p.view==="foods"||p.view==="body"?p.view:"overview";
 const parts=new Intl.DateTimeFormat("en-CA",{timeZone:zone,hourCycle:"h23",year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit"}).formatToParts(now);
 const get=(t:string)=>parts.find(x=>x.type===t)?.value;
 return <WorkspaceShell owner={profile.data.id} userId={userId} zone={zone} url={config.url} publicKey={config.key} initialView={view} initialDate={date} initialAt={get("year")+"-"+get("month")+"-"+get("day")+"T"+get("hour")+":"+get("minute")}/>;
}
