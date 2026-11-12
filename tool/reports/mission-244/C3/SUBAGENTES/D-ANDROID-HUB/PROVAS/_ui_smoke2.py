import subprocess, time, re, json, xml.etree.ElementTree as ET, os
ADB = r"C:\Users\Casa\android-sdk\platform-tools\adb.exe"
OUT = r"C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\D-ANDROID-HUB\PROVAS"
os.makedirs(OUT, exist_ok=True)

def run(args, check=False):
    return subprocess.run([ADB, *args], capture_output=True)

def cap(name):
    png = os.path.join(OUT, f"{name}.png")
    xmlp = os.path.join(OUT, f"{name}.xml")
    p = subprocess.run([ADB, "exec-out", "screencap", "-p"], capture_output=True)
    with open(png, "wb") as f:
        f.write(p.stdout)
    run(["shell", "uiautomator", "dump", "/sdcard/uidump.xml"])
    run(["pull", "/sdcard/uidump.xml", xmlp])
    root = ET.parse(xmlp).getroot()
    nodes = []
    for n in root.iter("node"):
        t = n.attrib.get("text", "")
        d = n.attrib.get("content-desc", "")
        b = n.attrib.get("bounds", "")
        c = n.attrib.get("clickable", "false")
        if t or d:
            nodes.append({"text": t, "desc": d, "bounds": b, "clickable": c})
    with open(os.path.join(OUT, f"{name}.json"), "w", encoding="utf-8") as f:
        json.dump({"nodes": nodes, "png_bytes": os.path.getsize(png)}, f, ensure_ascii=False, indent=2)
    print(f"=== {name} png={os.path.getsize(png)} nodes={len(nodes)} ===")
    for n in nodes:
        label = (n["desc"] or n["text"]).replace("\n", " / ")[:90]
        print(f"  {label} | {n['bounds']}")
    return nodes

def center(bounds):
    # ONLY digits from bounds pattern
    m = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", bounds.strip())
    if not m:
        print("BAD_BOUNDS", repr(bounds))
        return None
    x1, y1, x2, y2 = (int(m.group(1)), int(m.group(2)), int(m.group(3)), int(m.group(4)))
    return ((x1 + x2) // 2, (y1 + y2) // 2)

def tap_re(nodes, pattern):
    rx = re.compile(pattern, re.I)
    cands = [n for n in nodes if rx.search(f"{n['text']} {n['desc']}")]
    clickable = [n for n in cands if n["clickable"] == "true"]
    if clickable:
        cands = clickable
    if not cands:
        print("MISS", pattern)
        return False
    n = cands[0]
    xy = center(n["bounds"])
    if not xy:
        return False
    x, y = xy
    print(f"TAP {pattern} -> {x},{y} | {(n['desc'] or n['text'])[:60]!r}")
    run(["shell", "input", "tap", str(x), str(y)])
    return True

def swipe():
    run(["shell", "input", "swipe", "360", "1200", "360", "480", "350"])

# Bring Fleaber foreground
run(["shell", "am", "force-stop", "com.android.dialer"])
run(["shell", "am", "force-stop", "com.google.android.contacts"])
run(["shell", "am", "start", "-n", "pt.fleaber.app/.MainActivity"])
time.sleep(5)
nodes = cap("30-resume")

# Home via bottom nav
tap_re(nodes, r"In[ií]cio")
time.sleep(2.5)
nodes = cap("31-home")

# Mensagens smoke
tap_re(nodes, r"Mensagens")
time.sleep(2.5)
nodes = cap("32-mensagens")

# Home again
tap_re(nodes, r"In[ií]cio")
time.sleep(2.5)
nodes = cap("33-home2")

# Perfil
ok = tap_re(nodes, r"^Perfil$|Perfil")
time.sleep(2.5)
nodes = cap("34-perfil")

found = False
for i in range(5):
    if tap_re(nodes, r"Encomenda"):
        found = True
        break
    swipe()
    time.sleep(1.2)
    nodes = cap(f"34s{i}-perfil")

if not found:
    print("ENCOMENDAS_LINK_MISS")
else:
    time.sleep(3)
    nodes = cap("35-encomendas")
    tap_re(nodes, r"Comprado")
    time.sleep(2.5)
    nodes = cap("36-comprado")
    hit = False
    blob_all = []
    for i in range(7):
        blob = "\n".join(f"{n['text']}\n{n['desc']}" for n in nodes)
        blob_all.append(blob)
        if re.search(r"13\s*[,.]\s*25", blob):
            hit = True
            print("FOUND_13_25 scroll", i)
            break
        swipe()
        time.sleep(1.2)
        nodes = cap(f"36s{i}-comprado")
    full = "\n---\n".join(blob_all)
    with open(os.path.join(OUT, "36-order-1325.json"), "w", encoding="utf-8") as f:
        json.dump({
            "found_13_25_ui": hit,
            "note": "buyer device account != order buyer 223e7d82 per coordinator",
            "sample_texts": full[:4000]
        }, f, ensure_ascii=False, indent=2)
    print("RESULT_13_25", hit)

# Nav: try notifications if visible from home/perfil
tap_re(nodes, r"In[ií]cio")
time.sleep(2)
nodes = cap("37-home-final")
# Look for notification bell / live / gravados hints on home
tap_re(nodes, r"Direto|Live|Gravad")
time.sleep(2)
nodes = cap("38-diretos-attempt")
print("DONE_SMOKE")
