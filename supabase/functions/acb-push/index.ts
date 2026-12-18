import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Content-Type": "application/json"
};
const reply = (status:number, body:unknown) => new Response(JSON.stringify(body), {status, headers:cors});
const url = Deno.env.get("SUPABASE_URL")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const publicKey = Deno.env.get("VAPID_PUBLIC_KEY")!;
const privateKey = Deno.env.get("VAPID_PRIVATE_KEY")!;
const db = createClient(url, serviceKey, {auth:{persistSession:false,autoRefreshToken:false}});
webpush.setVapidDetails("mailto:sastrading52@gmail.com", publicKey, privateKey);

function cleanPhone(v:unknown) { return String(v??"").trim().replace(/[^0-9+]/g,"").slice(0,24); }
function equalSecret(a:string,b:string) {
  const x=new TextEncoder().encode(a), y=new TextEncoder().encode(b);
  if(x.length!==y.length)return false;
  let diff=0; for(let i=0;i<x.length;i++)diff|=x[i]^y[i]; return diff===0;
}

Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS") return new Response("ok",{headers:cors});
  if(req.method==="GET") {
    if(new URL(req.url).searchParams.get("action")!=="public-key") return reply(400,{error:"Invalid action"});
    return reply(200,{publicKey});
  }
  if(req.method!=="POST") return reply(405,{error:"POST only"});
  const raw=await req.text(); if(raw.length>16000)return reply(413,{error:"Request too large"});
  let body:Record<string,unknown>; try{body=JSON.parse(raw);}catch{return reply(400,{error:"Invalid JSON"});}
  const action=String(body.action??"");
  if(action==="subscribe") {
    const phone=cleanPhone(body.phone), subscription=body.subscription as Record<string,unknown>|undefined;
    if(phone.replace(/\D/g,"").length<10||!subscription||typeof subscription.endpoint!=="string"||!subscription.endpoint.startsWith("https://")||!subscription.keys) return reply(400,{error:"সঠিক মোবাইল নম্বর ও Push Subscription প্রয়োজন"});
    try {
      const {error}=await db.from("acb_push_subscriptions").upsert({phone,endpoint:subscription.endpoint,subscription,updated_at:new Date().toISOString(),failure_count:0},{onConflict:"endpoint"});
      if(error)throw error;
      return reply(200,{ok:true});
    } catch(e) { console.error("Subscription save failed",e); return reply(500,{error:"Subscription সংরক্ষণ করা যায়নি"}); }
  }
  if(action==="order-created") {
    const auth=(req.headers.get("authorization")??"").replace(/^Bearer\s+/i,"");
    if(!equalSecret(auth,serviceKey))return reply(401,{error:"Unauthorized"});
    const orderId=String(body.order_id??""), phone=cleanPhone(body.phone);
    if(!orderId||!phone)return reply(400,{error:"Order reference missing"});
    const {data:order,error:orderError}=await db.from("acb_orders").select("id,customer_name,customer_phone").eq("id",orderId).eq("customer_phone",phone).maybeSingle();
    if(orderError||!order)return reply(404,{error:"Order not found"});
    const {data:subs,error:subError}=await db.from("acb_push_subscriptions").select("id,endpoint,subscription").eq("phone",phone);
    if(subError)return reply(500,{error:"Subscriptions unavailable"});
    let sent=0,failed=0;
    for(const sub of subs??[]) {
      try {
        await webpush.sendNotification(sub.subscription,JSON.stringify({title:"AutoCare Bangladesh",body:"আপনার অর্ডার গ্রহণ করা হয়েছে। অর্ডার ট্র্যাক করতে ওয়েবসাইটে যান।",url:"/"}));
        sent++;
        await db.from("acb_push_subscriptions").update({last_success_at:new Date().toISOString(),failure_count:0}).eq("id",sub.id);
      } catch(e) {
        failed++;
        const status=Number((e as {statusCode?:number})?.statusCode??0);
        if(status===404||status===410) await db.from("acb_push_subscriptions").delete().eq("id",sub.id);
        else await db.from("acb_push_subscriptions").update({failure_count:1}).eq("id",sub.id);
      }
    }
    return reply(200,{ok:true,sent,failed});
  }
  return reply(400,{error:"Invalid action"});
});