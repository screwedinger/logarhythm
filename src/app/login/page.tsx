import Link from "next/link";
import {supabaseConfig} from "@/infrastructure/supabase/config";
import {signIn,signUp,signInWithGoogle} from "./actions";
export const dynamic="force-dynamic";
export default async function Login({searchParams}:{searchParams:Promise<{mode?:string;error?:string;notice?:string}>}){
  const p=await searchParams;
  const signup=p.mode==="signup";
  const configured=Boolean(supabaseConfig());
  const message=p.error==="oauth"?"Google sign-in could not complete. Please try again.":p.error==="validation"?"Use at least 8 characters and enter matching passwords.":p.error==="signup"?"Could not create the account. Try again or sign in if you already have an account.":p.error==="confirmation"?"Confirmation failed or expired. Try signing in or signing up again.":"Sign-in failed. Check your credentials.";
  return <div className="lr-public"><main className="lr-auth-light"><Link href="/" className="lr-auth-brand">LogaRhythm.</Link><section className="lr-auth-content"><nav className="lr-auth-tabs" aria-label="Authentication"><Link href="/login" aria-current={!signup?"page":undefined}>Sign in</Link><Link href="/login?mode=signup" aria-current={signup?"page":undefined}>Sign up</Link></nav><h1>{signup?"Create account":"Welcome back."}</h1>
  {!configured?<p role="alert" className="lr-auth-message">Sign-in is unavailable. The database connection needs configuration.</p>:<><form action={signup?signUp:signIn} className="lr-form" key={signup?"signup":"signin"}>
  {p.notice==="confirm"&&<p role="status" className="lr-auth-message">Check your email to confirm your account, then sign in.</p>}
  {p.error&&<p role="alert" className="lr-auth-message">{message}</p>}
  <label>Email<input name="email" type="email" autoComplete="email" required maxLength={254}/></label>
  <label>Password<input name="password" type="password" autoComplete={signup?"new-password":"current-password"} required minLength={signup?8:1} maxLength={signup?128:1024}/></label>
  {signup&&<label>Confirm password<input name="confirm" type="password" autoComplete="new-password" required minLength={8} maxLength={128}/></label>}
  <button className="lr-public-button" type="submit">{signup?"Create account":"Sign in"}</button>
  </form><div className="lr-auth-separator"><span>or</span></div><form action={signInWithGoogle}><button type="submit" className="lr-google-button"><svg aria-hidden="true" width="18" height="18" viewBox="0 0 48 48"><path fill="#4285F4" d="M43.6 24.5c0-1.4-.1-2.8-.4-4.1H24v7.8h11a9.4 9.4 0 0 1-4.1 6.2v5.1h6.6c3.9-3.6 6.1-8.8 6.1-15z"/><path fill="#34A853" d="M24 44c5.5 0 10.2-1.8 13.5-4.9l-6.6-5.1c-1.8 1.2-4.2 1.9-6.9 1.9-5.3 0-9.8-3.6-11.4-8.4H5.8v5.2A20 20 0 0 0 24 44z"/><path fill="#FBBC05" d="M12.6 27.5a12 12 0 0 1 0-7V15.3H5.8a20 20 0 0 0 0 17.4z"/><path fill="#EA4335" d="M24 12.1c3 0 5.7 1 7.8 3.1l5.9-5.9A19 19 0 0 0 24 4 20 20 0 0 0 5.8 15.3l6.8 5.2A12 12 0 0 1 24 12.1z"/></svg>Continue with Google</button></form></>}</section></main></div>;
}
