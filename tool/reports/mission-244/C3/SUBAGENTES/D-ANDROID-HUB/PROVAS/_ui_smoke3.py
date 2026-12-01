import subprocess, time, re, json, xml.etree.ElementTree as ET, os
ADB = r"C:\Users\Casa\android-sdk\platform-tools\adb.exe"
OUT = r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\D-ANDROID-HUB\PROVAS"

def run(args):
    return subprocess.run([ADB, *args], capture_output=True)

def cap(name):
    png = os.path.join(OUT, f"{name}.png")
    xmlp = os.path.join(OUT, f"{name}.xml")
    p = subprocess.run([ADB, "exec-out", "screencap", "-p"], capture_output=True)
    open(png, "wb").write(p.stdout)
    run(["shell", "uiautomator", "dump", "/sdcard/uidump.xml"])
    run(["pull", "/sdcard/uidump.xml", xmlp])
    root = ET.parse(xmlp).getroot()
    nodes = []
    for n in root.iter("node"):
        t = n.attrib.get("text", ""); d = n.attrib.get("content-desc", ""); b = n.attrib.get("bounds", ""); c = n.attrib.get("clickable", "false")
        if t or d:
            nodes.append({"text": t, "desc": d, "bounds": b, "clickable": c})
    open(os.path.join(OUT, f"{name}.json"), "w", encoding="utf-8").write(json.dumps({"nodes": nodes}, ensure_ascii=False, indent=2))
    print(f"=== {name} ===")
    for n in nodes:
        print(" ", (n["desc"] or n["text"]).replace("\n"," / ")[:100], "|", n["bounds"])
    return nodes

def center(bounds):
    m = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", bounds.strip())
    if not m:
        print("BAD_BOUNDS", repr(bounds)); return None
    return ((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)

def tap_xy(x,y):
    print(f"TAPXY {x},{y}")
    run(["shell", "input", "tap", str(x), str(y)])

def tap_re(nodes, pattern, exclude=None):
    rx = re.compile(pattern, re.I)
    ex = re.compile(exclude, re.I) if exclude else None
    cands = []
    for n in nodes:
        hay = f"{n['text']} {n['desc']}"
        if rx.search(hay) and (not ex or not ex.search(hay)):
            cands.append(n)
    clickable = [n for n in cands if n["clickable"] == "true"]
    if clickable: cands = clickable
    # prefer non-zero bounds
    cands = [n for n in cands if n["bounds"] != "[0,0][0,0]"]
    if not cands:
        print("MISS", pattern); return False
    n = cands[0]
    xy = center(n["bounds"])
    if not xy: return False
    print(f"TAP {pattern} -> {xy} | {(n['desc'] or n['text'])[:70]!r}")
    tap_xy(*xy)
    return True

# Relaunch clean
run(["shell", "am", "start", "-n", "pt.fleaber.app/.MainActivity"])
time.sleep(4)
nodes = cap("40-resume")
# Bottom nav Perfil - prefer bottom bar bounds y>1300
perfil = [n for n in nodes if re.search(r"Perfil", f"{n['text']}{n['desc']}", re.I) and "1344" in n["bounds"] or (re.search(r"Perfil", f"{n['text']}{n['desc']}", re.I) and center(n["bounds"]) and center(n["bounds"])[1] > 1300)]
if not perfil:
    tap_re(nodes, r"Perfil")
else:
    xy = center(perfil[0]["bounds"]); tap_xy(*xy)
time.sleep(3)
nodes = cap("41-perfil")

# Scroll profile looking for Encomendas e Compras / As minhas encomendas - NOT Cancelar
found = False
for i in range(6):
    # exact-ish labels
    if tap_re(nodes, r"Encomendas e Compras|As [Mm]inhas [Ee]ncomendas|Encomendas$", exclude=r"Cancelar"):
        found = True
        break
    # try content with only Encomendas word but exclude cancelar
    cands = []
    for n in nodes:
        hay = f"{n['text']} {n['desc']}"
        if re.search(r"Encomenda", hay, re.I) and not re.search(r"Cancelar", hay, re.I):
            cands.append(n)
    if cands:
        xy = center(cands[0]["bounds"])
        if xy:
            print("TAP soft Encomenda", xy, cands[0])
            tap_xy(*xy); found = True; break
    run(["shell", "input", "swipe", "360", "1200", "360", "500", "350"])
    time.sleep(1.2)
    nodes = cap(f"41s{i}")

if found:
    time.sleep(3)
    nodes = cap("42-encomendas")
    tap_re(nodes, r"Comprado")
    time.sleep(2)
    nodes = cap("43-comprado")
    hit = False
    for i in range(8):
        blob = "\n".join(f"{n['text']}\n{n['desc']}" for n in nodes)
        if re.search(r"13\s*[,.]\s*25", blob):
            hit = True
            print("FOUND_IN_ENCOMENDAS", i)
            break
        run(["shell", "input", "swipe", "360", "1200", "360", "500", "350"])
        time.sleep(1.1)
        nodes = cap(f"43s{i}")
    open(os.path.join(OUT, "43-encomendas-1325.json"), "w", encoding="utf-8").write(json.dumps({"found_in_encomendas_list": hit}, ensure_ascii=False, indent=2))
    print("ENCOMENDAS_13_25", hit)
else:
    print("STILL_MISS_ENCOMENDAS_ENTRY")
    open(os.path.join(OUT, "43-encomendas-1325.json"), "w", encoding="utf-8").write(json.dumps({"found_in_encomendas_list": False, "entry":"miss"}, ensure_ascii=False, indent=2))

# Seek: Home -> first GRAVADO
tap_re(nodes, r"In[ií]cio")
time.sleep(2)
nodes = cap("44-home")
# open first gravado card
grav = [n for n in nodes if re.search(r"GRAVADO", f"{n['text']}{n['desc']}", re.I) and n["bounds"] != "[0,0][0,0]"]
if grav:
    xy = center(grav[0]["bounds"])
    if xy:
        tap_xy(*xy)
        time.sleep(4)
        nodes = cap("45-gravado-open")
        # seek: tap progress bar mid if present, else swipe on timeline area
        # from earlier: progress at [44,276][676,300] approx; tap ~70%
        tap_xy(500, 288)
        time.sleep(2)
        nodes = cap("46-gravado-seek")
        blob = "\n".join(f"{n['text']}\n{n['desc']}" for n in nodes)
        open(os.path.join(OUT, "46-seek.json"), "w", encoding="utf-8").write(json.dumps({"ui_blob": blob[:2000]}, ensure_ascii=False, indent=2))
        print("SEEK_BLOB", blob[:500])
        # back
        run(["shell", "input", "keyevent", "4"])
        time.sleep(1)

# Notif -> conversa
run(["shell", "am", "start", "-n", "pt.fleaber.app/.MainActivity"])
time.sleep(2)
nodes = cap("47-for-notif")
tap_re(nodes, r"Mensagens")
time.sleep(2)
nodes = cap("48-mensagens-tabs")
tap_re(nodes, r"Notifica")
time.sleep(2)
nodes = cap("49-notificacoes")
# tap first notification-like row if any
rows = [n for n in nodes if n["bounds"].startswith("[0,") and ("Notifica" not in (n["desc"]+n["text"])) and n["clickable"]=="true"]
if not rows:
    rows = [n for n in nodes if re.search(r"Ana|encomenda|mensagem|Comprado", f"{n['text']}{n['desc']}", re.I)]
if rows:
    xy = center(rows[0]["bounds"])
    if xy:
        tap_xy(*xy)
        time.sleep(2)
        nodes = cap("50-notif-destino")
print("DONE")
