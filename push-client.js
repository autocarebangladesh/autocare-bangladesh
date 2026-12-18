(function(){
  const endpoint="https://onhxgrhehktthnzjorhs.supabase.co/functions/v1/acb-push";
  const phoneDigits=v=>String(v||"").replace(/\D/g,"");
  function decodeKey(value){const pad="=".repeat((4-value.length%4)%4);const base=(value+pad).replace(/-/g,"+").replace(/_/g,"/");const raw=atob(base);return Uint8Array.from(raw,c=>c.charCodeAt(0));}
  function addPanel(){
    if(document.getElementById("acbPushPanel"))return;
    const panel=document.createElement("section");panel.id="acbPushPanel";
    panel.style.cssText="max-width:900px;margin:14px auto;padding:15px 17px;background:#f7f2ff;border:1px solid #dfd1f5;border-radius:14px";
    panel.innerHTML='<strong style="display:block;color:#48218b;font-size:16px">🔔 অর্ডারের আপডেট নোটিফিকেশন</strong><p style="margin:7px 0 10px;color:#4b5563;font-size:13px">অর্ডারের খবর ফোনে পেতে নোটিফিকেশন চালু করুন।</p><label for="acbPushPhone" style="font-size:13px">অর্ডারে ব্যবহৃত মোবাইল নম্বর</label><input id="acbPushPhone" type="tel" inputmode="tel" placeholder="01XXXXXXXXX" style="display:block;width:100%;padding:11px;margin:7px 0;border:1px solid #d5c8e8;border-radius:9px"><button id="acbPushEnable" type="button" style="background:#6d35c8;color:#fff;border:0;border-radius:9px;padding:11px 16px;font-weight:700">নোটিফিকেশন চালু করুন</button><span id="acbPushMessage" role="status" style="display:block;margin-top:8px;font-size:13px"></span>';
    const target=document.getElementById("accountMenu")||document.querySelector("main")||document.body;
    target.insertAdjacentElement("afterend",panel);
    document.getElementById("acbPushEnable").addEventListener("click",enable);
  }
  async function enable(){
    const message=document.getElementById("acbPushMessage"),phone=document.getElementById("acbPushPhone").value.trim(),button=document.getElementById("acbPushEnable");
    const digits=phoneDigits(phone);
    if(digits.length<10){message.textContent="সঠিক মোবাইল নম্বর লিখুন।";return;}
    if(!("serviceWorker" in navigator)||!("PushManager" in window)){message.textContent="এই ব্রাউজারে Push Notification সমর্থিত নয়।";return;}
    if(!window.isSecureContext){message.textContent="নোটিফিকেশন চালু করতে HTTPS প্রয়োজন।";return;}
    button.disabled=true;message.textContent="অনুমতি নেওয়া হচ্ছে…";
    try{
      const permission=await Notification.requestPermission();
      if(permission!=="granted"){message.textContent="নোটিফিকেশনের অনুমতি দেওয়া হয়নি।";return;}
      const registration=await navigator.serviceWorker.ready;
      const keyResponse=await fetch(endpoint+"?action=public-key");
      if(!keyResponse.ok)throw new Error("Push server থেকে Public Key পাওয়া যায়নি।");
      const {publicKey}=await keyResponse.json();
      const subscription=await registration.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:decodeKey(publicKey)});
      const save=await fetch(endpoint,{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({action:"subscribe",phone,subscription:subscription.toJSON()})});
      if(!save.ok)throw new Error("Subscription সংরক্ষণ করা যায়নি।");
      message.textContent="নোটিফিকেশন চালু হয়েছে।";
    }catch(error){console.error("AutoCare push setup:",error);message.textContent=error.message||"নোটিফিকেশন চালু করা যায়নি।";}
    finally{button.disabled=false;}
  }
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",addPanel);else addPanel();
})();