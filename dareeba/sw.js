const CACHE='dareeba-app-v11';
const ASSETS=['./','./index.html','./manifest.json','./icon.svg','../dareeba-icon-192.png','../dareeba-icon-512.png','../dareeba-icon-maskable-512.png'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(CACHE).then(c=>c.addAll(ASSETS)).then(()=>self.skipWaiting()));});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k.startsWith('dareeba-')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));});
self.addEventListener('fetch',e=>{const r=e.request;if(r.method!=='GET'||new URL(r.url).origin!==self.location.origin)return;
if(r.mode==='navigate'){e.respondWith(fetch(r).then(res=>{const c=res.clone();caches.open(CACHE).then(cache=>cache.put('./index.html',c));return res;}).catch(()=>caches.match('./index.html')));return;}
e.respondWith(caches.match(r,{ignoreSearch:true}).then(cached=>{const net=fetch(r).then(res=>{if(res.ok){const c=res.clone();caches.open(CACHE).then(cache=>cache.put(r,c));}return res;}).catch(()=>cached);return cached||net;}));});
