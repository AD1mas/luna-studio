// Commit only if the tab is still editing the version it originally read.
(() => {
  let database;
  function open() {
    return database ??= new Promise((resolve,reject)=>{
      const req=indexedDB.open('luna-studio',1);
      req.onupgradeneeded=()=>req.result.createObjectStore('library');
      req.onsuccess=()=>resolve(req.result);
      req.onerror=()=>reject(req.error);
    });
  }
  async function access(write, before, after) {
    const db=await open();
    return new Promise((resolve,reject)=>{
      const tx=db.transaction('library',write?'readwrite':'readonly');
      const store=tx.objectStore('library');
      const req=store.get('v3');
      let result;
      req.onsuccess=()=>{
        const current=req.result??'';
        result=write?current===before:current;
        if(write && result)store.put(after,'v3');
      };
      tx.oncomplete=()=>resolve(result);
      tx.onabort=()=>reject(tx.error);
    });
  }
  window.lunaRead=()=>access(false);
  window.lunaWrite=(before,after)=>access(true,before,after);
  if(typeof BroadcastChannel!=='undefined'){
    const channel=new BroadcastChannel('luna-session');
    channel.onmessage=()=>location.reload();
    window.lunaSessionChanged=()=>channel.postMessage('changed');
  }
})();

// Only offer a reload after a replacement worker takes control.
if ('serviceWorker' in navigator) {
  const version = () => {
    const url = navigator.serviceWorker.controller?.scriptURL;
    return url && new URL(url).searchParams.get('v');
  };
  const seen = new Set([version()]);
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    const next = version();
    if (!next || seen.has(next)) return;
    seen.add(next);
    if (next === window.lunaWorkerVersion) return;
    try {
      if (sessionStorage.getItem('luna.applied') === next) return;
    } catch (_) {}
    if (document.querySelector('#upgrade')) return;
    const notice = document.createElement('aside');
    notice.id = 'upgrade';
    notice.setAttribute('role','status');
    notice.style.cssText='position:fixed;bottom:16px;left:12px;right:12px;max-width:460px;margin:auto;z-index:9999;background:#302347;color:#fff;border-radius:18px;padding:16px;font:15px system-ui';
    notice.textContent='Є нова версія Luna. Збережи відкриті зміни перед оновленням. ';
    for (const [label,action] of [['Пізніше',()=>notice.remove()],['Оновити',()=>{
      try { sessionStorage.setItem('luna.applied',version()); } catch (_) {}
      notice.remove();
      location.reload();
    }]]) {
      const button=document.createElement('button');
      button.textContent=label;
      button.style.cssText='margin:8px 4px 0;padding:8px 14px;border:0;border-radius:16px;background:#cfb2ff';
      button.onclick=action;
      notice.append(button);
    }
    document.body.append(notice);
  });
}
