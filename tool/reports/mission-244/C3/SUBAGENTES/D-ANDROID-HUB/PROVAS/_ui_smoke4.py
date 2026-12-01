import subprocess, time, re, json, xml.etree.ElementTree as ET, os
ADB=r"C:\Users\Casa\android-sdk\platform-tools\adb.exe"
OUT=r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\D-ANDROID-HUB\PROVAS"

def run(a):
    return subprocess.run([ADB,*a],capture_output=True)
def cap(name):
    png=os.path.join(OUT,f"{name}.png"); xmlp=os.path.join(OUT,f"{name}.xml")
    open(png,"wb").write(subprocess.run([ADB,"exec-out","screencap","-p"],capture_output=True).stdout)
    run(["shell","uiautomator","dump","/sdcard/uidump.xml"]); run(["pull","/sdcard/uidump.xml",xmlp])
    root=ET.parse(xmlp).getroot(); nodes=[]
    for n in root.iter("node"):
        t=n.attrib.get("text",""); d=n.attrib.get("content-desc",""); b=n.attrib.get("bounds","")
        if t or d: nodes.append({"text":t,"desc":d,"bounds":b,"clickable":n.attrib.get("clickable","false")})
    open(os.path.join(OUT,f"{name}.json"),"w",encoding="utf-8").write(json.dumps({"nodes":nodes},ensure_ascii=False,indent=2))
    print("===",name,"===")
    for n in nodes: print(" ",(n["desc"] or n["text"]).replace("\n"," / ")[:110],"|",n["bounds"])
    return nodes
def center(b):
    m=re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", b.strip())
    if not m: return None
    return ((int(m.group(1))+int(m.group(3)))//2,(int(m.group(2))+int(m.group(4)))//2)
def tap(x,y):
    print("TAP",x,y); run(["shell","input","tap",str(x),str(y)])

run(["shell","am","start","-n","pt.fleaber.app/.MainActivity"]); time.sleep(3)
nodes=cap("51-home")
# Marketplace tab then back Diretos
for n in nodes:
    if re.search(r"Marketplace", f"{n['text']}{n['desc']}", re.I) and n["bounds"]!="[0,0][0,0]":
        xy=center(n["bounds"]); 
        if xy: tap(*xy); break
time.sleep(2); nodes=cap("52-marketplace")
for n in nodes:
    if re.search(r"Diretos", f"{n['text']}{n['desc']}", re.I) and "Tab" in f"{n['text']}{n['desc']}":
        xy=center(n["bounds"]);
        if xy: tap(*xy); break
time.sleep(2); nodes=cap("53-diretos")
grav=[n for n in nodes if "GRAVADO" in f"{n['text']}{n['desc']}" and n["bounds"]!="[0,0][0,0]"]
if grav:
    xy=center(grav[0]["bounds"]); tap(*xy); time.sleep(5); nodes=cap("54-gravado")
    # seek ~70% of progress bar y~288
    tap(520,288); time.sleep(2); nodes=cap("55-seek")
    blob="\n".join(f"{n['text']}|{n['desc']}" for n in nodes)
    open(os.path.join(OUT,"55-seek.json"),"w",encoding="utf-8").write(json.dumps({"blob":blob[:2500]},ensure_ascii=False,indent=2))
    print("SEEK",blob[:400])
    run(["shell","input","keyevent","4"]); time.sleep(1)

# notif -> open first notif
run(["shell","am","start","-n","pt.fleaber.app/.MainActivity"]); time.sleep(2)
nodes=cap("56-home2")
for n in nodes:
    if n.get("desc")=="Mensagens" or n.get("text")=="Mensagens":
        xy=center(n["bounds"]);
        if xy and xy[1]>1300: tap(*xy); break
time.sleep(2); nodes=cap("57-msg")
for n in nodes:
    if re.search(r"Notifica", f"{n['text']}{n['desc']}", re.I):
        xy=center(n["bounds"]);
        if xy: tap(*xy); break
time.sleep(2); nodes=cap("58-notif")
# tap first notif row
for n in nodes:
    hay=f"{n['text']}{n['desc']}"
    if re.search(r"encomenda|gostou|Ana|mensagem|pago|Comprado", hay, re.I) and not re.search(r"^Notifica|^Mensagens|^In[ií]cio|^Perfil|^Vender", hay, re.I):
        xy=center(n["bounds"])
        if xy and xy[1]>150:
            tap(*xy); time.sleep(3); nodes=cap("59-notif-open"); break
print("DONE2")
