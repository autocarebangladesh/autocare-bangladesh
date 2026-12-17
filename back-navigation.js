/* AutoCare shared in-page back navigation */
(function(){
  if(window.__acbBackNavigationReady) return;
  window.__acbBackNavigationReady=true;
  const style=document.createElement('style');
  style.textContent='#acbGlobalBack{position:fixed;left:12px;top:calc(env(safe-area-inset-top,0px) + 76px);z-index:12000;display:none;align-items:center;gap:7px;padding:10px 15px;border:1px solid #d9c8ef;border-radius:999px;background:#fff;color:#4b2184;font:700 14px Arial,sans-serif;box-shadow:0 5px 18px #24113b25;cursor:pointer}#acbGlobalBack:focus-visible{outline:3px solid #a77be0;outline-offset:2px}@media(max-width:600px){#acbGlobalBack{top:calc(env(safe-area-inset-top,0px) + 68px);left:9px;padding:9px 12px;font-size:13px}}';
  document.head.appendChild(style);
  const btn=document.createElement('button');
  btn.id='acbGlobalBack';btn.type='button';btn.setAttribute('aria-label','আগের পেজে ফিরে যান');btn.innerHTML='<span aria-hidden="true">←</span> ফিরে যান';
  document.body.appendChild(btn);
  function visible(el){if(!el||el.hidden)return false;const s=getComputedStyle(el);return s.display!=='none'&&s.visibility!=='hidden'&&el.getClientRects().length>0;}
  function activeLayer(){
    const account=document.getElementById('acbUnifiedAccountPanel');
    if(visible(account))return account;
    const layers=[...document.querySelectorAll('.modal,[role="dialog"],[aria-modal="true"],.panel')].filter(visible);
    return layers[layers.length-1]||null;
  }
  function sync(){const layer=activeLayer();btn.style.display=layer||location.pathname!=='/'&&location.pathname!=='/index.html'?'inline-flex':'none';}
  function closeLayer(layer){
    if(layer.id==='acbUnifiedAccountPanel'&&typeof window.closeUnifiedAccountPanel==='function'){window.closeUnifiedAccountPanel();return;}
    const close=layer.querySelector('[data-bs-dismiss="modal"],.close,[aria-label*="বন্ধ"],[aria-label*="Close"],button[onclick*="close"]');
    if(close){close.click();return;}
    if(layer.classList.contains('modal')){layer.style.display='none';layer.setAttribute('aria-hidden','true');return;}
    if(layer.classList.contains('panel')){layer.style.display='none';return;}
    layer.hidden=true;
  }
  btn.addEventListener('click',function(){
    const layer=activeLayer();
    if(layer){closeLayer(layer);setTimeout(sync,40);return;}
    if(document.referrer){try{if(new URL(document.referrer).origin===location.origin){history.back();return;}}catch(e){}}
    location.href='/';
  });
  document.addEventListener('click',e=>{
    const target=e.target.closest('button,a,[role="button"]');
    if(!target||target===btn)return;
    if(target.matches('[onclick*="openPanel"],[onclick*="acbOpenPanel"],[onclick*="openUnifiedAccountPanel"],[onclick*="sellerMenuGo"],[onclick*="garageMenuGo"]'))setTimeout(sync,80);
  },true);
  new MutationObserver(sync).observe(document.body,{subtree:true,childList:true,attributes:true,attributeFilter:['style','class','hidden','aria-hidden']});
  window.addEventListener('popstate',()=>{const layer=activeLayer();if(layer)closeLayer(layer);setTimeout(sync,40);});
  window.addEventListener('pageshow',sync);
  sync();
})();