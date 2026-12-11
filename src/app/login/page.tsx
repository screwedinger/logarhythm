import Link from "next/link";
import {supabaseConfig} from "@/infrastructure/supabase/config";
import {signIn} from "./actions";
export const dynamic="force-dynamic";
export default async function Login({searchParams}:{searchParams:Promise<{error?:string}>}){
 const p=await searchParams;
 return <main className="lr-login"><Link href="/" className="lr-brand">LogaRhythm.</Link><section className="lr-panel"><p className="lr-muted">PRIVATE NUTRITION JOURNAL</p><h1>Welcome back.</h1>{!supabaseConfig()?<p role="status">Set the Supabase URL and publishable key to enable sign-in.</p>:<form action={signIn} className="lr-form"><label>Email<input name="email" type="email" autoComplete="email" required/></label><label>Password<input name="password" type="password" autoComplete="current-password" required/></label>{p.error&&<p role="alert">Sign-in failed. Check your credentials.</p>}<button className="lr-primary">Sign in</button></form>}<p className="lr-muted">Private preview. Accounts are administrator-managed.</p></section></main>;
}
