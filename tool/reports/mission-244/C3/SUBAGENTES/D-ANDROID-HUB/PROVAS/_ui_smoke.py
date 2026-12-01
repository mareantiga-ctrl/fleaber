import subprocess, time, re, json, xml.etree.ElementTree as ET, os
ADB = r'C:\Users\Casa\android-sdk\platform-tools\adb.exe'
OUT = r'C:\Users\Casa\Desktop\Fleaber\fleaber\tool\reports\243-C3-auditoria-independente\SUBAGENTES\D-ANDROID-HUB\PROVAS'
os.makedirs(OUT, exist_ok=True)

def sh(*args, check=True):
    return subprocess.run([ADB, *args], capture_output=True, check=check)

def cap(name):
    png = os.path.join(OUT, f'{name}.png')
    xmlp = os.path.join(OUT, f'{name}.xml')
    with open(png, 'wb') as f:
        p = subprocess.run([ADB, 'exec-out', 'screencap', '-p'], capture_output=True)
        f.write(p.stdout)
    sh('shell', 'uiautomator', 'dump', '/sdcard/uidump.xml')
    sh('pull', '/sdcard/uidump.xml', xmlp)
    root = ET.parse(xmlp).getroot()
    nodes=[]
    for n in root.iter('node'):
        t=n.attrib.get('text',''); d=n.attrib.get('content-desc',''); b=n.attrib.get('bounds',''); c=n.attrib.get('clickable','false')
        if t or d:
            nodes.append({'text':t,'desc':d,'bounds':b,'clickable':c})
    with open(os.path.join(OUT, f'{name}.json'), 'w', encoding='utf-8') as f:
        json.dump({'nodes':nodes, 'png_bytes':os.path.getsize(png)}, f, ensure_ascii=False, indent=2)
    print(f'=== {name} png={os.path.getsize(png)} nodes={len(nodes)} ===')
    for n in nodes:
        label=(n['desc'] or n['text']).replace('\n',' / ')
        print(f"  {label} | {n['bounds']}")
    return nodes

def center(bounds):
    m=re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', bounds)
    if not m: return None
    x1,y1,x2,y2=map(int,m.groups())
    return ((x1+x2)//2, (y1+y2)//2)

def tap_re(nodes, pattern, prefer_clickable=True):
    rx=re.compile(pattern, re.I)
    cands=[]
    for n in nodes:
        hay=f"{n['text']} {n['desc']}"
        if rx.search(hay):
            cands.append(n)
    if prefer_clickable:
        c2=[n for n in cands if n['clickable']=='true']
        if c2: cands=c2
    if not cands:
        print('MISS', pattern); return False
    n=cands[0]
    xy=center(n['bounds'])
    if not xy: return False
    print('TAP', pattern, '->', xy, '|', (n['desc'] or n['text'])[:60])
    sh('shell', 'input', 'tap', str(xy[0]), str(xy[1]))
    return True

def swipe(x1,y1,x2,y2,ms=400):
    sh('shell', 'input', 'swipe', str(x1),str(y1),str(x2),str(y2),str(ms))

# Ensure Fleaber foreground
sh('shell', 'am', 'force-stop', 'com.android.dialer', check=False)
sh('shell', 'am', 'force-stop', 'com.google.android.dialer', check=False)
sh('shell', 'am', 'start', '-n', 'pt.fleaber.app/.MainActivity')
time.sleep(6)
nodes = cap('20-fleaber-resume')

# Bottom nav smoke: Home
tap_re(nodes, r'^In[ií]cio$|^In[ií]cio\b') or tap_re(nodes, r'In[ií]cio')
time.sleep(3)
nodes = cap('21-home')

# Mensagens
tap_re(nodes, r'Mensagens')
time.sleep(3)
nodes = cap('22-mensagens')

# Back / Home then marketplace-ish via Home scroll
tap_re(nodes, r'In[ií]cio')
time.sleep(3)
nodes = cap('23-home-again')

# Perfil
tap_re(nodes, r'Perfil')
time.sleep(3)
nodes = cap('24-perfil')

# Find Encomendas in profile - scroll if needed
found=False
for i in range(4):
    if tap_re(nodes, r'Encomenda'):
        found=True; break
    swipe(360,1200,360,500,350); time.sleep(1.2)
    nodes = cap(f'24b-perfil-scroll{i}')
if found:
    time.sleep(3)
    nodes = cap('25-encomendas')
    # Comprado tab
    tap_re(nodes, r'Comprado')
    time.sleep(2)
    nodes = cap('26-encomendas-comprado')
    # scroll looking for 13,25
    hit=False
    for i in range(6):
        blob='\n'.join(f"{n['text']}\n{n['desc']}" for n in nodes)
        if re.search(r'13[,.]25|13\s*[,.]\s*25', blob):
            hit=True; print('FOUND_13_25 at scroll', i); break
        if re.search(r'13[,.]2|1325|mão|Mao|hand', blob, re.I):
            print('NEAR_HIT', i)
            print(blob[:1500])
        swipe(360,1200,360,500,350); time.sleep(1.2)
        nodes = cap(f'26b-orders-scroll{i}')
    with open(os.path.join(OUT,'26-order-1325.json'),'w',encoding='utf-8') as f:
        json.dump({'found_13_25':hit}, f)
    print('RESULT_13_25', hit)
else:
    print('ENCOMENDAS_NOT_FOUND')
