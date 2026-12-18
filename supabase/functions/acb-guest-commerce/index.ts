import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
const cors = {"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS","Content-Type":"application/json"};
const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:cors});
const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
async function fingerprint(value:string){const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value));return Array.from(new Uint8Array(digest)).map(x=>x.toString(16).padStart(2,"0")).join("");}
function cleanPhone(value:unknown){return String(value??"").trim().replace(/[^0-9+]/g,"").slice(0,24);}
async function allowRequest(key:string,action:string,limit:number,seconds:number){const {data,error}=await db.rpc("acb_consume_guest_rate_limit",{p_fingerprint:key,p_action:action,p_limit:limit,p_window_seconds:seconds});if(error)throw new Error("Rate limit service unavailable");return data===true;}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return reply(405,{error:"POST only"});
 const raw=await req.text();if(raw.length>32000)return reply(413,{error:"Request too large"});
 let body:Record<string,unknown>;try{body=JSON.parse(raw);}catch{return reply(400,{error:"Invalid JSON"});}
 const action=String(body.action??"");const supported=["order","booking","track","booking-track","payment"];
 if(!supported.includes(action))return reply(400,{error:"Invalid action"});
 const phone=cleanPhone(body.phone);if(!phone||phone.replace(/\D/g,"").length<10)return reply(400,{error:"সঠিক মোবাইল নম্বর দিন"});
 const ip=req.headers.get("cf-connecting-ip")??req.headers.get("x-forwarded-for")?.split(",")[0]?.trim()??"unknown";
 const rateAction=action==="booking-track"?"track":action;
 const pairKey=await fingerprint("pair|"+ip+"|"+phone),ipKey=await fingerprint("ip|"+ip);
 const pairLimits:Record<string,[number,number]>={order:[5,3600],booking:[5,3600],track:[20,900],payment:[5,3600]};
 const ipLimits:Record<string,[number,number]>={order:[25,3600],booking:[25,3600],track:[60,900],payment:[25,3600]};
 try{const [pl,ps]=pairLimits[rateAction],[il,is]=ipLimits[rateAction];if(!await allowRequest(ipKey,rateAction,il,is)||!await allowRequest(pairKey,rateAction,pl,ps))return reply(429,{error:"অনেকবার চেষ্টা করা হয়েছে। কিছুক্ষণ পর আবার চেষ্টা করুন।"});}
 catch(e){return reply(503,{error:e instanceof Error?e.message:"Rate limit unavailable"});}
 let result:unknown=null;let error:{message:string}|null=null;
 if(action==="order"){
  const deliveryArea=String(body.delivery_area??"");
  if(!["dhaka","outside_dhaka"].includes(deliveryArea))return reply(400,{error:"ঢাকা অথবা ঢাকার বাইরে ডেলিভারি এলাকা নির্বাচন করুন"});
  ({data:result,error}=await db.rpc("acb_guest_submit_order",{p_customer_name:String(body.customer_name??"").trim(),p_phone:phone,p_address:String(body.address??"").trim(),p_note:String(body.note??"").trim(),p_items:Array.isArray(body.items)?body.items:[],p_delivery_area:deliveryArea}));
  if(!error){const {data:order,error:readError}=await db.from("acb_orders").select("total_amount,delivery_fee").eq("id",result).maybeSingle();if(readError||!order)return reply(200,{data:{order_id:result,total_amount:null}});try{await fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/acb-push`,{method:"POST",headers:{apikey:Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,Authorization:`Bearer ${Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")}`,"Content-Type":"application/json"},body:JSON.stringify({action:"order-created",order_id:result,phone})});}catch(pushError){console.warn("Order push notification failed:",pushError);}return reply(200,{data:{order_id:result,total_amount:order.total_amount,delivery_fee:order.delivery_fee}});}
 }else if(action==="booking"){
  ({data:result,error}=await db.rpc("acb_guest_submit_garage_booking",{p_garage_id:body.garage_id,p_service_type:String(body.service_type??""),p_vehicle_info:String(body.vehicle_info??""),p_phone:phone,p_requested_date:body.requested_date||null,p_note:String(body.note??"")}));
 }else if(action==="track"){
  ({data:result,error}=await db.rpc("acb_guest_track_order",{p_order_id:body.order_id,p_phone:phone}));
 }else if(action==="booking-track"){
  ({data:result,error}=await db.rpc("acb_guest_track_booking",{p_booking_id:body.booking_id,p_phone:phone}));
 }else if(action==="payment"){
  ({data:result,error}=await db.rpc("acb_guest_submit_payment",{p_order_id:body.order_id,p_phone:phone,p_amount:Number(body.amount),p_method:String(body.method??""),p_reference:String(body.reference??"")}));
 }
 if(error)return reply(400,{error:error.message});
 return reply(200,{data:result});
});