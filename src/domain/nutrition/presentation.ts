export function localDate(zone:string, date=new Date()){
 const p=new Intl.DateTimeFormat("en-CA",{timeZone:zone,year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(date);
 return ["year","month","day"].map(t=>p.find(x=>x.type===t)?.value).join("-");
}
export function amount(value:unknown){
 if(value===null||value===undefined||value===""||(typeof value!=="number"&&typeof value!=="string"))return "—";
 const n=Number(value);return Number.isFinite(n)?n.toLocaleString("en-IN",{maximumFractionDigits:1}):"—";
}
