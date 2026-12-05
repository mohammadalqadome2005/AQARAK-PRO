"""Collect distinct licensed illustrative photos for the public catalog. No database writes."""
import hashlib, html, io, json, re, time, pathlib
from concurrent.futures import ThreadPoolExecutor
import requests
from PIL import Image, ImageOps
root=pathlib.Path(__file__).resolve().parents[1]
out=root/"assets"/"property-photos"
out.mkdir(exist_ok=True)
cloud=(root/"aqarak-cloud.js").read_text()
base,key=re.search(r'const base="([^"]+)", key="([^"]+)"',cloud).groups()
headers={"User-Agent":"AQARAK-property-illustrations/1.0 (https://github.com/mohammadalqadome2005/AQARAK-PRO)"}
def get(url,**kwargs):
    for attempt in range(3):
        try:
            r=requests.get(url,headers=headers|kwargs.pop("headers",{}),timeout=35,**kwargs)
            r.raise_for_status()
            return r
        except requests.RequestException:
            if attempt==2: raise
            time.sleep(2**attempt)
catalog=get(base+"/rest/v1/aqarak_demo_catalog",params={"id":"eq.1","select":"payload"},headers={"apikey":key}).json()[0]["payload"]
props=catalog["properties"]
groups={"فيلا":["villa exterior","modern villa","detached house"],"منزل":["residential house exterior","stone house","single family house"],"أرض":["vacant land","building plot","empty field landscape"],"شقة":["apartment building exterior","residential apartment building","apartment interior"],"محل":["shop storefront","retail store interior","storefront"],"مكتب":["office building exterior","office interior","office building"]}
manifest={}
seen=set()
hashes=[]
def plain(v):
    return html.unescape(re.sub(r"<[^>]+>","",v or "")).strip()[:250]
def candidate(page):
    info=page.get("imageinfo",[{}])[0]
    meta=info.get("extmetadata",{})
    license=plain(meta.get("LicenseShortName",{}).get("value",""))
    title=page.get("title","")
    if not (license.startswith(("CC BY","CC0","Public domain")) and not re.search(r"NC|ND",license)):return
    if not info.get("thumburl") or info.get("mime") not in ("image/jpeg","image/png","image/webp"):return
    if re.search(r"logo|map|diagram|floor plan|drawing|portrait|flag|poster|people|stamp|screenshot",title,re.I):return
    if info.get("width",0)<600 or info.get("height",0)<350:return
    try:
        raw=get(info["thumburl"]).content
        img=ImageOps.exif_transpose(Image.open(io.BytesIO(raw))).convert("RGB")
        if img.width<250 or img.height<150:return
        img.thumbnail((850,600))
        px=list(img.convert("L").resize((9,8)).getdata())
        ph=sum((px[i]>px[i+1])<<k for k,i in enumerate(j for j in range(72) if j%9!=8))
        b=io.BytesIO();img.save(b,"WEBP",quality=79)
        data=b.getvalue();sha=hashlib.sha256(data).hexdigest()
        return data,sha,ph,{"url":info.get("descriptionurl",""),"credit":plain(meta.get("Artist",{}).get("value",""))+" · "+license}
    except Exception:return
for kind,queries in groups.items():
    rows=sorted((p for p in props if p["type"]==kind),key=lambda p:int(p["id"]))
    found=0
    for query in queries:
        if found>=len(rows):break
        for offset in range(0,250,50):
            if found>=len(rows):break
            try:
                res=get("https://commons.wikimedia.org/w/api.php",params={"action":"query","format":"json","generator":"search","gsrnamespace":6,"gsrsearch":query+" filetype:bitmap","gsrlimit":50,"gsroffset":offset,"prop":"imageinfo","iiprop":"url|size|mime|extmetadata","iiurlwidth":720,"iiextmetadatafilter":"LicenseShortName|Artist|LicenseUrl"}).json()
                pages=sorted(res.get("query",{}).get("pages",{}).values(),key=lambda p:p.get("index",0))
            except Exception as exc:
                print("Collection request unavailable",kind,type(exc).__name__,flush=True);break
            if not pages:break
            with ThreadPoolExecutor(max_workers=3) as ex:
                for item in ex.map(candidate,pages):
                    if found>=len(rows):break
                    if not item:continue
                    data,sha,ph,credit=item
                    if sha in seen or any((ph^h).bit_count()<6 for h in hashes):continue
                    seen.add(sha);hashes.append(ph)
                    pid=str(rows[found]["id"]);file=f"assets/property-photos/{pid}.webp"
                    (root/file).write_bytes(data)
                    manifest[pid]={"type":kind,"file":file,**credit}
                    found+=1
            time.sleep(1)
    print("Collected",kind,found,"of",len(rows),flush=True)
assert len(manifest)>0,"No licensed photos collected; do not publish an empty library"
(root/"assets"/"property-photo-index.js").write_text("window.aqPhotoIndex="+json.dumps(manifest,ensure_ascii=False,separators=(",",":"))+";\n")
print("Unique licensed photos:",len(manifest),"of",len(props),flush=True)
