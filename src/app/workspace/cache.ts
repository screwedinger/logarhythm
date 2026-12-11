"use client";
import {useEffect,useState} from "react";
type Entry<T>={data?:T;error?:string;at:number;generation:number};
export function useResource<T>(key:string|null, generation:number, load:(key:string)=>Promise<T>, ttl=60_000){
 const [entries,setEntries]=useState<Record<string,Entry<T>>>({});
 const entry=key===null?undefined:entries[key];
 const fresh=entry?.generation===generation&&Date.now()-entry.at<ttl;
 const at=entry?.at;
 const lastGeneration=entry?.generation;
 useEffect(()=>{
  if(key===null||(lastGeneration===generation&&at!==undefined&&Date.now()-at<ttl))return;
  let active=true;
  load(key).then(data=>{if(active)setEntries(old=>({...Object.fromEntries(Object.entries(old).slice(-19)),[key]:{data,at:Date.now(),generation}}));},()=>{if(active)setEntries(old=>({...Object.fromEntries(Object.entries(old).slice(-19)),[key]:{data:old[key]?.data,error:"Could not load. Refresh to retry.",at:Date.now(),generation}}));});
  return()=>{active=false;};
 },[key,generation,load,ttl,at,lastGeneration]);
 return {data:entry?.data,error:entry?.error,loading:key!==null&&!fresh};
}
