/* AutoCare Bangladesh - Seller business tools (Preview only) */
(function(){
 function el(tag,text){const n=document.createElement(tag);if(text!==undefined)n.textContent=text;return n;}
 async function render(){
  if(typeof db==="undefined"||!db)return;
  const {data:{user}}=await db.auth.getUser();if(!user)return;
  const {data:profile}=await db.from("profiles").select("role,archived_at").eq("id",user.id).maybeSingle();
  if(profile?.role!=="seller"||profile.archived_at)return;
  const host=document.getElementById("sellerWorkspace");if(!host)return;
  const old=document.getElementById("acbSellerExtraTools");if(old)old.remove();
  const [products,orders]=await Promise.all([db.rpc("seller_list_my_products"),db.rpc("seller_list_my_order_items_v2")]);
  if(products.error||orders.error)return;
  const ps=products.data||[],os=orders.data||[];
  const wrap=el("section");wrap.id="acbSellerExtraTools";wrap.style.cssText="background:#fff;border:1px solid #e5def1;border-radius:14px;padding:14px;margin:16px 0";
  const h=el("h3","📊 Seller Business Tools");h.style.margin="0 0 12px";wrap.append(h);
  const low=ps.filter(p=>Number(p.stock||0)<=5);
  const alert=el("div",low.length?"⚠️ কম Stock সতর্কতা: "+low.map(p=>(p.product_name||"পণ্য")+" ("+Number(p.stock||0)+")").join(" • "):"✓ কম Stock পণ্য নেই (৫ বা কম হলে সতর্কতা দেখাবে)");
  alert.style.cssText="background:#fff8e8;border:1px solid #f0dfb7;border-radius:10px;padding:11px;margin:8px 0";wrap.append(alert);
  const report=el("div");report.style.cssText="border:1px solid #e8e1f2;border-radius:10px;padding:11px;margin:8px 0";
  report.append(el("b","বিক্রির রিপোর্ট"));
  const period=el("select");period.style.cssText="width:100%;padding:10px;margin:8px 0";
  [["all","সব সময়"],["month","এই মাস"],["week","শেষ ৭ দিন"],["today","আজ"]].forEach(([v,l])=>period.add(new Option(l,v)));
  const sum=el("p");sum.style.margin="5px 0";
  const draw=()=>{const now=new Date(),rows=os.filter(o=>{const d=new Date(o.order_created_at);if(!Number.isFinite(d.getTime()))return false;if(period.value==="today")return d.toDateString()===now.toDateString();if(period.value==="week")return now-d<=7*86400000;if(period.value==="month")return d.getMonth()===now.getMonth()&&d.getFullYear()===now.getFullYear();return true;});const delivered=rows.filter(o=>o.order_status==="delivered").reduce((n,o)=>n+Number(o.line_total||0),0);sum.textContent="অর্ডার: "+rows.length.toLocaleString("bn-BD")+"টি | Delivered বিক্রি: ৳"+delivered.toLocaleString("en-BD")+" | মোট লাইন বিক্রি: ৳"+rows.reduce((n,o)=>n+Number(o.line_total||0),0).toLocaleString("en-BD");};
  period.addEventListener("change",draw);draw();report.append(period,sum);wrap.append(report);
  wrap.append(el("b","অর্ডার ইনভয়েস"));
  wrap.append(el("p","প্রতিটি অর্ডারের ইনভয়েস প্রিন্ট বা PDF হিসেবে সংরক্ষণ করতে পারবেন।"));
  os.slice(0,20).forEach(o=>{const row=el("div");row.style.cssText="display:flex;justify-content:space-between;align-items:center;gap:8px;border-top:1px solid #eee;padding:8px 0";const label=el("span",(o.product_name||"পণ্য")+" × "+o.quantity+" — ৳"+Number(o.line_total||0).toLocaleString("en-BD"));const btn=el("button","ইনভয়েস");btn.type="button";btn.style.cssText="padding:7px 10px;white-space:nowrap";btn.onclick=()=>{const w=window.open("","_blank","width=720,height=800");if(!w){alert("Invoice খুলতে Pop-up অনুমতি দিন।");return;}const safe=x=>String(x??"").replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));w.document.write("<!doctype html><html lang='bn'><meta charset='utf-8'><title>AutoCare Invoice</title><body style='font-family:Arial;padding:28px'><h2>AutoCare Bangladesh</h2><h3>Seller Order Invoice</h3><p>Order Item: "+safe(o.order_item_id)+"</p><p>Product: "+safe(o.product_name)+"</p><p>Quantity: "+safe(o.quantity)+"</p><p>Unit price: ৳"+safe(o.unit_price)+"</p><p>Total: ৳"+safe(o.line_total)+"</p><p>Customer: "+safe(o.customer_name)+"</p><p>Phone: "+safe(o.customer_phone)+"</p><p>Address: "+safe(o.delivery_address)+"</p><p>Date: "+safe(new Date(o.order_created_at).toLocaleString("bn-BD"))+"</p><hr><small>AutoCare Bangladesh</small><script>window.onload=()=>window.print()<\\/script></body></html>");w.document.close();};row.append(label,btn);wrap.append(row);});
  const commission=el("div");commission.style.cssText="border-top:1px solid #e8e1f2;margin-top:12px;padding-top:12px";commission.append(el("b","কমিশন ও পেমেন্ট লেজার"));const ctext=el("p","কমিশন লেজার দেখতে বাটনে চাপ দিন।");const cbtn=el("button","কমিশন লেজার দেখুন");cbtn.type="button";cbtn.style.width="100%";cbtn.onclick=async()=>{ctext.textContent="লোড হচ্ছে...";const r=await db.rpc("seller_list_my_commissions");if(r.error){ctext.textContent="লোড হয়নি: "+r.error.message;return;}const rows=r.data||[];ctext.textContent=rows.length?rows.map(x=>"৳"+Number(x.commission_amount||0).toLocaleString("en-BD")+" • "+(x.status||"")+(x.created_at?" • "+new Date(x.created_at).toLocaleDateString("bn-BD"):"")).join("\\n"):"এখনো কমিশন এন্ট্রি নেই।";ctext.style.whiteSpace="pre-line";};commission.append(ctext,cbtn);wrap.append(commission);
  const inbox=el("div");inbox.style.cssText="border-top:1px solid #e8e1f2;margin-top:12px;padding-top:12px";inbox.append(el("b","Customer Message Inbox"));const mtext=el("p","মেসেজ দেখতে বাটনে চাপ দিন।");const mbtn=el("button","মেসেজ দেখুন");mbtn.type="button";mbtn.style.width="100%";mbtn.onclick=async()=>{mtext.textContent="লোড হচ্ছে...";const r=await db.rpc("acb_list_my_message_threads");if(r.error){mtext.textContent="মেসেজ লোড হয়নি: "+r.error.message;return;}const rows=r.data||[];mtext.textContent=rows.length?rows.map(x=>(x.product_name||"পণ্য")+" • "+(x.peer_name||"Customer")+" • "+(x.last_message||"নতুন মেসেজ")).join("\\n"):"এখনো কোনো Customer message নেই।";mtext.style.whiteSpace="pre-line";};inbox.append(mtext,mbtn);wrap.append(inbox);
  const reviews=el("div");reviews.style.cssText="border-top:1px solid #e8e1f2;margin-top:12px;padding-top:12px";reviews.append(el("b","পণ্যের রিভিউ"));const ids=ps.map(p=>p.product_id).filter(Boolean);const rtext=el("p","রিভিউ সারাংশ লোড হচ্ছে...");reviews.append(rtext);if(ids.length){const r=await db.from("acb_reviews").select("rating").eq("status","approved").in("target_id",ids);if(r.error)rtext.textContent="রিভিউ সারাংশ পাওয়া যায়নি।";else{const a=r.data||[],avg=a.length?a.reduce((n,x)=>n+Number(x.rating||0),0)/a.length:0;rtext.textContent="অনুমোদিত রিভিউ: "+a.length.toLocaleString("bn-BD")+"টি | গড় রেটিং: "+(a.length?avg.toFixed(1)+"/5":"এখনো রিভিউ নেই");}}else rtext.textContent="এখনো কোনো পণ্য নেই।";wrap.append(reviews);
  const note=el("p","Storefront URL, Coupon Management এবং Product View Analytics চালু করতে নতুন নিরাপদ database/API সুবিধা প্রয়োজন। এগুলো এই Preview-তে এখনো সক্রিয় নয়।");note.style.cssText="font-size:12px;color:#756d86;border-top:1px solid #eee;padding-top:10px";wrap.append(note);host.append(wrap);
 }
 let running=false;
 async function run(){if(running)return;running=true;try{await render();}catch(e){console.warn("Seller tools unavailable:",e);}finally{running=false;}}
 document.addEventListener("click",e=>{if(e.target.closest("#sellerDashboardSection button")||e.target.closest("#sellerThreeDotMenu"))setTimeout(run,900);});
 document.addEventListener("DOMContentLoaded",()=>setTimeout(run,1200));
 const original=window.loadSellerWorkspace;
 if(typeof original==="function"){window.loadSellerWorkspace=async function(){await original();await run();};}
})();
