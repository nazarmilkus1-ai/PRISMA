"use client";

import {useCallback,useEffect,useMemo,useRef,useState} from "react";

export type TMarker={id:string;kind:string;title:string;x:number;z:number;color?:string|null;world:string};
export type TVillage={id:string;clan_id?:string|null;name:string;center_x:number;center_z:number;radius:number;world:string;clans?:{name?:string;tag?:string;color?:string}|null};
type Region={world:string;x:number;z:number;v:number};
type View={cx:number;cz:number;scale:number};

const BASE=(process.env.NEXT_PUBLIC_SUPABASE_URL||"").replace(/\/$/,"")+"/storage/v1/object/public/world-map";
const REGION=512;

export function useTileIndex(){
  const [regions,setRegions]=useState<Region[]|null>(null);
  useEffect(()=>{
    let alive=true;
    fetch(`${BASE}/index.json?t=${Math.floor(Date.now()/60000)}`,{cache:"no-store"})
      .then(r=>r.ok?r.json():null)
      .then(j=>{if(alive)setRegions(Array.isArray(j?.regions)?j.regions:[]);})
      .catch(()=>{if(alive)setRegions([]);});
    return()=>{alive=false;};
  },[]);
  return regions;
}

export function TerrainMap({world,regions,markers,villages,ownClanId,onSelect}:{world:string;regions:Region[];markers:TMarker[];villages:TVillage[];ownClanId?:string|null;onSelect:(s:{type:"marker";id:string}|{type:"village";id:string})=>void}){
  const canvasRef=useRef<HTMLCanvasElement>(null);
  const wrapRef=useRef<HTMLDivElement>(null);
  const images=useRef(new Map<string,HTMLImageElement>());
  const [size,setSize]=useState({w:600,h:520});
  const mine=useMemo(()=>regions.filter(r=>r.world===world),[regions,world]);
  const initial=useCallback((w:number,h:number):View=>{
    const pts:[number,number][]=[];
    mine.forEach(r=>{pts.push([r.x*REGION,r.z*REGION],[(r.x+1)*REGION,(r.z+1)*REGION]);});
    villages.filter(v=>v.world===world).forEach(v=>pts.push([v.center_x,v.center_z]));
    if(!pts.length)return{cx:0,cz:0,scale:1};
    const xs=pts.map(p=>p[0]),zs=pts.map(p=>p[1]);
    const minX=Math.min(...xs),maxX=Math.max(...xs),minZ=Math.min(...zs),maxZ=Math.max(...zs);
    const scale=Math.min(4,Math.max(.05,Math.min(w/Math.max(maxX-minX,200),h/Math.max(maxZ-minZ,200))*.9));
    return{cx:(minX+maxX)/2,cz:(minZ+maxZ)/2,scale};
  },[mine,villages,world]);
  const [view,setView]=useState<View>({cx:0,cz:0,scale:1});
  const fitted=useRef("");
  const [tick,setTick]=useState(0);

  useEffect(()=>{
    const el=wrapRef.current;if(!el)return;
    const ro=new ResizeObserver(()=>setSize({w:el.clientWidth,h:Math.max(360,Math.min(640,Math.round(el.clientWidth*.85)))}));
    ro.observe(el);return()=>ro.disconnect();
  },[]);
  useEffect(()=>{
    const key=world+":"+mine.length;
    if(fitted.current===key)return;
    fitted.current=key;
    setView(initial(size.w,size.h));
  },[world,mine.length,initial,size.w,size.h]);

  useEffect(()=>{
    const canvas=canvasRef.current;if(!canvas)return;
    const dpr=Math.min(2,window.devicePixelRatio||1);
    canvas.width=size.w*dpr;canvas.height=size.h*dpr;
    const ctx=canvas.getContext("2d");if(!ctx)return;
    ctx.setTransform(dpr,0,0,dpr,0,0);
    ctx.fillStyle="#1b2420";ctx.fillRect(0,0,size.w,size.h);
    ctx.imageSmoothingEnabled=false;
    const sx=(x:number)=>size.w/2+(x-view.cx)*view.scale;
    const sz=(z:number)=>size.h/2+(z-view.cz)*view.scale;
    for(const r of mine){
      const x0=sx(r.x*REGION),z0=sz(r.z*REGION),span=REGION*view.scale;
      if(x0>size.w||z0>size.h||x0+span<0||z0+span<0)continue;
      const url=`${BASE}/${encodeURIComponent(r.world)}/r.${r.x}.${r.z}.png?v=${r.v}`;
      let img=images.current.get(url);
      if(!img){img=new Image();img.crossOrigin="anonymous";img.onload=()=>setTick(t=>t+1);img.src=url;images.current.set(url,img);}
      if(img.complete&&img.naturalWidth)ctx.drawImage(img,x0,z0,span,span);
    }
    // faint grid every 512 blocks
    ctx.strokeStyle="rgba(255,255,255,.06)";ctx.lineWidth=1;
    for(const r of mine){const x0=sx(r.x*REGION),z0=sz(r.z*REGION),span=REGION*view.scale;ctx.strokeRect(x0,z0,span,span);}
    for(const v of villages){
      if(v.world!==world)continue;
      const own=!!ownClanId&&v.clan_id===ownClanId;
      const color=v.clans?.color||"#7c5cff";
      const x=sx(v.center_x),z=sz(v.center_z),r=Math.max(6,v.radius*view.scale);
      ctx.beginPath();ctx.arc(x,z,r,0,Math.PI*2);
      ctx.globalAlpha=own?.35:.2;ctx.fillStyle=color;ctx.fill();ctx.globalAlpha=1;
      ctx.lineWidth=own?3:1.5;ctx.strokeStyle=own?"#ffffff":color;ctx.stroke();
      ctx.font="600 12px system-ui,sans-serif";ctx.textAlign="center";
      const label=(v.clans?.tag?`[${v.clans.tag}] `:"")+v.name+(own?" · ваш клан":"");
      ctx.lineWidth=3;ctx.strokeStyle="rgba(0,0,0,.7)";ctx.strokeText(label,x,z-r-5);ctx.fillStyle="#fff";ctx.fillText(label,x,z-r-5);
    }
    for(const m of markers){
      if(m.world!==world)continue;
      const x=sx(m.x),z=sz(m.z);
      ctx.beginPath();ctx.arc(x,z,5,0,Math.PI*2);ctx.fillStyle=m.color||"#ffcc33";ctx.fill();ctx.lineWidth=1.5;ctx.strokeStyle="#fff";ctx.stroke();
      if(view.scale>.25){ctx.font="11px system-ui,sans-serif";ctx.textAlign="left";ctx.lineWidth=3;ctx.strokeStyle="rgba(0,0,0,.7)";ctx.strokeText(m.title,x+8,z+4);ctx.fillStyle="#fff";ctx.fillText(m.title,x+8,z+4);}
    }
  },[view,size,mine,villages,markers,world,ownClanId,tick]);

  const pointers=useRef(new Map<number,{x:number;y:number}>());
  const moved=useRef(0);
  const pinch=useRef(0);
  const zoomAt=(px:number,py:number,factor:number)=>setView(v=>{
    const scale=Math.min(8,Math.max(.03,v.scale*factor));
    const wx=v.cx+(px-size.w/2)/v.scale,wz=v.cz+(py-size.h/2)/v.scale;
    return{scale,cx:wx-(px-size.w/2)/scale,cz:wz-(py-size.h/2)/scale};
  });
  const localPoint=(e:{clientX:number;clientY:number})=>{const b=canvasRef.current!.getBoundingClientRect();return{x:e.clientX-b.left,y:e.clientY-b.top};};

  return <div ref={wrapRef} className="relative">
    <canvas ref={canvasRef} style={{width:size.w,height:size.h,touchAction:"none"}} className="block w-full cursor-grab active:cursor-grabbing"
      onWheel={e=>{const p=localPoint(e);zoomAt(p.x,p.y,e.deltaY<0?1.2:1/1.2);}}
      onPointerDown={e=>{e.currentTarget.setPointerCapture(e.pointerId);pointers.current.set(e.pointerId,localPoint(e));moved.current=0;pinch.current=0;}}
      onPointerMove={e=>{
        const prev=pointers.current.get(e.pointerId);if(!prev)return;
        const cur=localPoint(e);pointers.current.set(e.pointerId,cur);
        if(pointers.current.size>=2){
          const [a,b]=[...pointers.current.values()];const d=Math.hypot(a.x-b.x,a.y-b.y);
          if(pinch.current>0)zoomAt((a.x+b.x)/2,(a.y+b.y)/2,d/pinch.current);
          pinch.current=d;moved.current+=10;return;
        }
        const dx=cur.x-prev.x,dy=cur.y-prev.y;moved.current+=Math.abs(dx)+Math.abs(dy);
        setView(v=>({...v,cx:v.cx-dx/v.scale,cz:v.cz-dy/v.scale}));
      }}
      onPointerUp={e=>{
        pointers.current.delete(e.pointerId);pinch.current=0;
        if(moved.current>6)return;
        const p=localPoint(e);
        const wx=view.cx+(p.x-size.w/2)/view.scale,wz=view.cz+(p.y-size.h/2)/view.scale;
        const near=6/view.scale;
        const m=markers.find(m=>m.world===world&&Math.hypot(m.x-wx,m.z-wz)<=near);
        if(m){onSelect({type:"marker",id:m.id});return;}
        const v=villages.find(v=>v.world===world&&Math.hypot(v.center_x-wx,v.center_z-wz)<=Math.max(v.radius,near));
        if(v)onSelect({type:"village",id:v.id});
      }}
      onPointerCancel={e=>{pointers.current.delete(e.pointerId);pinch.current=0;}}/>
    <div className="absolute right-3 top-3 flex flex-col gap-1">
      <button type="button" aria-label="Приблизить" onClick={()=>zoomAt(size.w/2,size.h/2,1.5)} className="rounded-lg border bg-black/55 px-3 py-1.5 text-sm text-white backdrop-blur">+</button>
      <button type="button" aria-label="Отдалить" onClick={()=>zoomAt(size.w/2,size.h/2,1/1.5)} className="rounded-lg border bg-black/55 px-3 py-1.5 text-sm text-white backdrop-blur">−</button>
      <button type="button" aria-label="Показать всё" onClick={()=>setView(initial(size.w,size.h))} className="rounded-lg border bg-black/55 px-2 py-1.5 text-[10px] text-white backdrop-blur">всё</button>
    </div>
    <div className="pointer-events-none absolute bottom-2 left-3 rounded bg-black/55 px-2 py-0.5 font-mono text-[10px] text-white">X {Math.round(view.cx)} · Z {Math.round(view.cz)} · {view.scale.toFixed(2)} px/блок</div>
  </div>;
}
