"use client";
import {createBrowserClient} from "@supabase/ssr";
import {useCallback,useEffect,useState} from "react";
import {z} from "zod";
import {amount,localDate} from "@/domain/nutrition/presentation";
import {getDay,getEnergy,getWeights,searchFoods,energyFor,type Meal} from "./data";
import {Observatory,mealTime} from "./observatory";
import {MealEditor,freshDraft,mealInput,type Draft} from "./meal-editor";
import {useResource} from "./cache";
const views=[["overview","Today","◉"],["diary","Journal","≡"],["log","Log meal","+"],["foods","Food library","⌕"],["body","Body metrics","↗"]] as const;
type View=typeof views[number][0];
export function normalizeView(v:unknown):View{return views.find(x=>x[0]===v)?.[0]??"overview";}
function dateTime(zone:string,date:Date){const p=new Intl.DateTimeFormat("en-CA",{timeZone:zone,hourCycle:"h23",year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit"}).formatToParts(date);const get=(t:string)=>p.find(x=>x.type===t)?.value;return get("year")+"-"+get("month")+"-"+get("day")+"T"+get("hour")+":"+get("minute");}
function utcFromLocal(value:string,zone:string):string{
 if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value))throw Error("Invalid date");
 const target=Date.parse(value+":00Z");let n=target;
 for(let i=0;i<3;i++)n+=target-Date.parse(dateTime(zone,new Date(n))+":00Z");
 if(dateTime(zone,new Date(n))!==value)throw Error("Invalid local time");
 return new Date(n).toISOString();
}
export function WorkspaceShell({owner,userId,zone,url,publicKey,initialView,initialDate,initialAt}:{owner:string;userId:string;zone:string;url:string;publicKey:string;initialView:View;initialDate:string;initialAt:string}){
 const [client]=useState(()=>createBrowserClient(url,publicKey));
 const [view,setView]=useState<View>(initialView);
 const [date,setDate]=useState(initialDate);
 const [theme,setTheme]=useState<"light"|"dark">("light");
 const [generation,setGeneration]=useState(0);
 const [search,setSearch]=useState("");
 const [query,setQuery]=useState("");
 const [page,setPage]=useState(0);
 const [draft,setDraft]=useState<Draft>(()=>freshDraft(initialAt));
 const [weight,setWeight]=useState("");
 const [weightAt,setWeightAt]=useState(initialAt);
 const [weightAttempt,setWeightAttempt]=useState<{key:string;payload:string}|null>(null);
 const [busy,setBusy]=useState(false);
 const [message,setMessage]=useState<{text:string;error?:boolean}|null>(null);
 const [active,setActive]=useState(true);
 useEffect(()=>{const {data:{subscription}}=client.auth.onAuthStateChange((event,session)=>{if(event==="SIGNED_OUT"||(session&&session.user.id!==userId)){setActive(false);window.location.replace("/login");}});return()=>subscription.unsubscribe();},[client,userId]);
 useEffect(()=>{const t=window.setTimeout(()=>setQuery(search.trim().slice(0,80)),250);return()=>window.clearTimeout(t);},[search]);
 useEffect(()=>{function pop(){const p=new URLSearchParams(window.location.search);setView(normalizeView(p.get("view")));const d=p.get("date");if(d&&/^\d{4}-\d{2}-\d{2}$/.test(d)&&!Number.isNaN(Date.parse(d)))setDate(d);else setDate(localDate(zone));}window.addEventListener("popstate",pop);return()=>window.removeEventListener("popstate",pop);},[zone]);
 useEffect(()=>{const refresh=()=>{if(document.visibilityState==="visible")setGeneration(g=>g+1);};window.addEventListener("focus",refresh);return()=>window.removeEventListener("focus",refresh);},[]);
 const loadDay=useCallback((d:string)=>getDay(client,owner,d),[client,owner]);
 const loadTrend=useCallback((d:string)=>getEnergy(client,owner,d),[client,owner]);
 const loadWeights=useCallback(()=>getWeights(client,owner),[client,owner]);
 const loadFoods=useCallback((k:string)=>{const [q,p]=JSON.parse(k) as [string,number];return searchFoods(client,q,p);},[client]);
 const day=useResource(active?date:null,generation,loadDay);
 const trend=useResource(active?date:null,generation,loadTrend);
 const weights=useResource(active?"weights":null,generation,loadWeights);
 const foods=useResource(active?JSON.stringify([query,page]):null,0,loadFoods,300_000);
 const searching=search.trim()!==query||foods.loading;
 const refresh=()=>setGeneration(g=>g+1);
 function navigate(next:View,d=date){setView(next);setDate(d);setMessage(null);window.history.pushState(null,"","/workspace?"+new URLSearchParams({view:next,date:d}));}
 function chooseDate(d:string){if(/^\d{4}-\d{2}-\d{2}$/.test(d)&&!Number.isNaN(Date.parse(d)))navigate(view,d);}
 function searchChange(s:string){setSearch(s);setPage(0);}
 async function saveMeal(){
  if(busy)return;
  const requestKey=draft.requestKey??crypto.randomUUID();
  let at:string;try{at=utcFromLocal(draft.at,zone);}catch{setMessage({text:"Choose a valid meal date and time.",error:true});return;}
  const parsed=mealInput.safeParse({p_key:requestKey,p_at:at,p_type:draft.meal,p_items:draft.lines.map(l=>({food_version_id:l.food.food_version_id,grams:l.grams,quantity_method:l.quantity_method})),p_notes:draft.notes});
  if(!parsed.success){setMessage({text:"Check the quantities and meal details.",error:true});return;}
  setDraft(d=>({...d,requestKey}));setBusy(true);setMessage(null);
  try{const {error}=await client.rpc("lr_log_meal",parsed.data);if(error)throw error;
  setDraft(freshDraft(dateTime(zone,new Date())));navigate("diary",localDate(zone,new Date(at)));refresh();setMessage({text:"Meal saved."});}
  catch{setMessage({text:"Meal could not be saved. Your draft is retained; retry.",error:true});}finally{setBusy(false);}
 }
 async function saveWeight(){
  if(busy)return;
  let at:string;try{at=utcFromLocal(weightAt,zone);}catch{setMessage({text:"Choose a valid measurement time.",error:true});return;}
  const parsed=z.number().min(1).max(1000).safeParse(Number(weight));if(!parsed.success){setMessage({text:"Enter a valid weight.",error:true});return;}
  const payload=JSON.stringify([at,parsed.data]);const key=weightAttempt?.payload===payload?weightAttempt.key:crypto.randomUUID();setWeightAttempt({key,payload});setBusy(true);
  try{const {error}=await client.rpc("lr_log_weight",{p_key:key,p_at:at,p_kg:parsed.data});if(error)throw error;setWeight("");setWeightAttempt(null);refresh();setMessage({text:"Weight saved."});}
  catch{setMessage({text:"Weight could not be saved. Retry.",error:true});}finally{setBusy(false);}
 }
 async function removeMeal(m:Meal){
  if(busy||!window.confirm("Remove this meal from the diary? Its revision history will be retained."))return;
  setBusy(true);try{const {error}=await client.rpc("lr_log_meal",{p_key:crypto.randomUUID(),p_at:m.occurred_at,p_type:m.meal_type,p_items:[],p_meal:m.meal_id,p_expected:m.revision_no,p_void:true});if(error)throw error;refresh();setMessage({text:"Meal removed."});}catch{setMessage({text:"Could not remove meal. Refresh and retry.",error:true});}finally{setBusy(false);}
 }
 async function signOut(){setBusy(true);const {error}=await client.auth.signOut({scope:"local"});if(error){setBusy(false);setMessage({text:"Sign-out failed. Retry.",error:true});return;}setActive(false);window.location.replace("/login");}
 const dayLabel=new Intl.DateTimeFormat("en-IN",{weekday:"long",month:"long",day:"numeric",year:"numeric",timeZone:"UTC"}).format(new Date(date+"T00:00:00Z"));
 if(!active)return <main className="lr-public lr-auth-light">Signing out…</main>;
 return <div className="lr-workspace" data-theme={theme}><aside className="lr-nav"><button className="lr-wordmark" onClick={()=>navigate("overview")}>LogaRhythm<span>.</span></button><nav aria-label="Workspace">{views.map(([id,label,icon])=><button key={id} aria-current={view===id?"page":undefined} onClick={()=>navigate(id)}><span aria-hidden="true">{icon}</span>{label}{id==="log"&&draft.lines.length>0&&<small>{draft.lines.length}</small>}</button>)}</nav><div className="lr-nav-bottom"><button onClick={()=>setTheme(t=>t==="light"?"dark":"light")}>{theme==="light"?"◐ Dark mode":"◑ Light mode"}</button><button disabled={busy} onClick={signOut}>Sign out</button></div></aside><main className="lr-workspace-main"><header className="lr-workspace-head"><div><p className="lr-kicker">{dayLabel}</p><h1>{view==="overview"?"Your rhythm.":views.find(v=>v[0]===view)?.[1]}</h1></div><div className="lr-head-actions"><button className="lr-text-action" onClick={refresh}>↻ Refresh</button><button className="lr-primary" onClick={()=>navigate("log")}>+ Log meal</button></div></header>
 {(view==="overview"||view==="diary")&&<div className="lr-date-line"><button aria-label="Previous day" onClick={()=>{const d=new Date(date+"T00:00:00Z");d.setUTCDate(d.getUTCDate()-1);chooseDate(d.toISOString().slice(0,10));}}>‹</button><input aria-label="Diary date" type="date" value={date} onChange={e=>chooseDate(e.target.value)}/><button aria-label="Next day" onClick={()=>{const d=new Date(date+"T00:00:00Z");d.setUTCDate(d.getUTCDate()+1);chooseDate(d.toISOString().slice(0,10));}}>›</button><button className="lr-text-action" onClick={()=>chooseDate(localDate(zone))}>Today</button>{day.loading&&<span className="lr-caption" role="status">Updating…</span>}</div>}
 {message&&<p role={message.error?"alert":"status"} className="lr-feedback">{message.text}</p>}
 {(view==="overview"||view==="diary")&&day.error&&<p role="alert" className="lr-feedback">{day.error}</p>}
 {(view==="overview"||view==="diary")&&!day.data&&!day.error&&<div className="lr-loading" role="status">Loading your journal…</div>}
 {view==="overview"&&day.data&&<Observatory day={day.data} date={date} zone={zone} weights={weights.data} trend={trend.data} onLog={()=>navigate("log")} onDiary={()=>navigate("diary")} onBody={()=>navigate("body")}/>}
 {view==="overview"&&(weights.error||trend.error)&&<p role="alert" className="lr-feedback">Some trend data could not load. Refresh to retry.</p>}
 {view==="diary"&&day.data&&<section className="lr-journal">{day.data.meals.map(m=>{const items=day.data!.items.filter(i=>i.revision_id===m.id);return <article key={m.id}><div className="lr-journal-time">{mealTime(m.occurred_at,zone)}</div><div className="lr-journal-entry"><div className="lr-section-heading"><h2 className="lr-capitalize">{m.meal_type}</h2><strong>{amount(energyFor(items))} kcal</strong></div>{items.map(i=><div className="lr-journal-food" key={i.id}><span>{i.food_name}</span><span>{amount(i.grams)} g <small>· {i.quantity_method}</small></span><strong>{amount(energyFor([i]))} kcal</strong></div>)}{m.notes&&<p>{m.notes}</p>}<div className="lr-section-heading"><small>Revision {m.revision_no}</small><button disabled={busy} className="lr-text-action" onClick={()=>removeMeal(m)}>Remove</button></div></div></article>;})}{!day.data.meals.length&&<p className="lr-caption">No meals recorded. <button className="lr-text-action" onClick={()=>navigate("log")}>Log one now</button></p>}</section>}
 {view==="log"&&<MealEditor draft={draft} onChange={setDraft} foods={searching?undefined:foods.data} search={search} onSearch={searchChange} page={page} onPage={setPage} loading={searching} error={foods.error} onSave={saveMeal} busy={busy} zone={zone}/>}
 {view==="foods"&&<section className="lr-flat-section"><input aria-label="Search food library" placeholder="Search foods or aliases…" value={search} maxLength={80} onChange={e=>searchChange(e.target.value)}/>{searching&&<p role="status" className="lr-caption">Searching…</p>}{foods.error&&<p role="alert">{foods.error}</p>}<div className="lr-table-wrap"><table><thead><tr><th>Food</th><th>Preparation</th><th>kcal / 100 g</th><th>Protein / 100 g</th><th>Source</th><th/></tr></thead><tbody>{!searching&&foods.data?.map(f=><tr key={f.food_version_id}><td>{f.name}</td><td>{f.preparation.replaceAll("_"," ")}</td><td>{amount(f.per_100g.energy)}</td><td>{amount(f.per_100g.protein)} g</td><td>{f.source_reference?.startsWith("fdc:")?<a href={"https://fdc.nal.usda.gov/food-details/"+encodeURIComponent(f.source_reference.slice(4))+"/nutrients"} target="_blank" rel="noreferrer">{f.source_reference}</a>:f.source_reference??"—"}</td><td><button disabled={draft.lines.length>=40||draft.lines.some(l=>l.food.food_version_id===f.food_version_id)} onClick={()=>{setDraft(d=>({...d,requestKey:null,lines:[...d.lines,{food:f,grams:100,quantity_method:"estimated"}]}));navigate("log");}}>+ Add</button></td></tr>)}</tbody></table></div>{!searching&&!foods.error&&!foods.data?.length&&<p>No results.</p>}<div className="lr-pagination"><button disabled={page===0||searching} onClick={()=>setPage(p=>p-1)}>Previous</button><span>{page+1}</span><button disabled={searching||(foods.data?.length??0)<30} onClick={()=>setPage(p=>p+1)}>Next</button></div></section>}
 {view==="body"&&<div className="lr-editor-grid"><section className="lr-flat-section"><h2>Record weight</h2><form className="lr-form" onSubmit={e=>{e.preventDefault();void saveWeight();}}><label>Weight (kg)<input type="number" required min="1" max="1000" step=".01" value={weight} onChange={e=>setWeight(e.target.value)}/></label><label>Measured at ({zone})<input type="datetime-local" required value={weightAt} onChange={e=>setWeightAt(e.target.value)}/></label><button className="lr-primary" disabled={busy}>Save weight</button></form></section><section className="lr-flat-section"><h2>Measurements</h2>{weights.error&&<p role="alert">{weights.error}</p>}{weights.loading&&!weights.data&&<p role="status">Loading…</p>}{weights.data?.map(w=><div className="lr-section-heading lr-item" key={w.id}><strong>{amount(w.weight_kg)} kg</strong><span className="lr-caption">{new Intl.DateTimeFormat("en-IN",{timeZone:zone,dateStyle:"medium",timeStyle:"short"}).format(new Date(w.measured_at))}</span></div>)}{weights.data?.length===0&&<p className="lr-caption">No measurements yet.</p>}</section></div>}
 </main></div>;
}
