import Link from "next/link";
import {supabaseConfig} from "@/infrastructure/supabase/config";
import {signIn,signUp} from "./actions";
export const dynamic="force-dynamic";
export default async function Login({searchParams}:{searchParams:Promise<{mode?:string;error?:string;notice?:string}>}){
  const p=await searchParams;
  const signup=p.mode==="signup";
  const configured=Boolean(supabaseConfig());
  const message=p.error==="validation"?"Use at least 8 characters and enter matching passwords.":p.error==="signup"?"Could not create the account. Try again or sign in if you already have an account.":p.error==="confirmation"?"Confirmation failed or expired. Try signing in or signing up again.":"Sign-in failed. Check your credentials.";
  return <div className="lr-public"><main className="lr-auth-light"><Link href="/" className="lr-auth-brand">LogaRhythm.</Link><section className="lr-auth-content"><nav className="lr-auth-tabs" aria-label="Authentication"><Link href="/login" aria-current={!signup?"page":undefined}>Sign in</Link><Link href="/login?mode=signup" aria-current={signup?"page":undefined}>Sign up</Link></nav><h1>{signup?"Create account":"Welcome back."}</h1>
  {!configured?<p role="alert" className="lr-auth-message">Sign-in is unavailable. The database connection needs configuration.</p>:<form action={signup?signUp:signIn} className="lr-form" key={signup?"signup":"signin"}>
  {p.notice==="confirm"&&<p role="status" className="lr-auth-message">Check your email to confirm your account, then sign in.</p>}
  {p.error&&<p role="alert" className="lr-auth-message">{message}</p>}
  <label>Email<input name="email" type="email" autoComplete="email" required maxLength={254}/></label>
  <label>Password<input name="password" type="password" autoComplete={signup?"new-password":"current-password"} required minLength={signup?8:1} maxLength={signup?128:1024}/></label>
  {signup&&<label>Confirm password<input name="confirm" type="password" autoComplete="new-password" required minLength={8} maxLength={128}/></label>}
  <button className="lr-public-button" type="submit">{signup?"Create account":"Sign in"}</button>
  </form>}</section></main></div>;
}
