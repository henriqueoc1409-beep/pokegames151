import math, json, random, sys, os, bisect
# Tabuleiro no formato da bandeira do Brasil (pedido do dono em 10/12/2026): 50 casas a mais que o mapa de 492.
# uso: python gerar_mapa_bandeira.py [casas desejadas] [arquivo de saída]
# O caminho é uma espiral: começa no canto do verde, dá a volta no retângulo, entra no losango amarelo,
# dá a volta nele e termina no Castelo, no centro do círculo azul. As 9 bifurcações e as regras de
# equilíbrio (rota segura mais longa com baús e salário; arriscada mais curta com lamaçais) são as mesmas
# do gerar_mapa.py, e os nomes das regiões também (assim encontros, HMs e cenário continuam valendo).
ALVO = int(sys.argv[1]) if len(sys.argv) > 1 else 542
OUT = sys.argv[2] if len(sys.argv) > 2 else "mapa_bandeira.json"
U = 170                                  # bandeira 20 x 14 unidades
W, H = 20 * U, 14 * U                    # 3400 x 2380
CX, CY = W / 2, H / 2
LOS = [(1.7 * U, CY), (CX, 1.7 * U), (W - 1.7 * U, CY), (CX, H - 1.7 * U)]   # losango: esquerda, topo, direita, baixo
RAIO = 3.5 * U                           # círculo azul
TRUNK = ["Floresta", "Praia", "Montanha", "Pântano", "Planalto Real"]
FORKS = [("Bosque Antigo", "Ravina das Vespas"), ("Trilha do Farol", "Caverna Escura"), ("Cidade Portuária", "Ponte Velha"),
         ("Vale dos Ventos", "Desfiladeiro"), ("Mosteiro", "Cratera"), ("Bosque Enevoado", "Pântano Tóxico"),
         ("Aldeia dos Pescadores", "Lamaçal Profundo"), ("Jardins Reais", "Escadaria do Trovão"), ("Estrada Real", "Atalho das Sombras")]

def poly_len(pts): return sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))
def densify(pts, step=4):
    out = [pts[0]]
    for a, b in zip(pts, pts[1:]):
        n = max(1, int(math.dist(a, b) / step))
        for k in range(1, n + 1): out.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
    return out
def rounded(pts, r=220, seg=10):  # cantos arredondados de uma linha poligonal
    out = [pts[0]]
    for i in range(1, len(pts) - 1):
        p0, p1, p2 = pts[i - 1], pts[i], pts[i + 1]
        d1, d2 = math.dist(p0, p1), math.dist(p1, p2); rr = min(r, d1 / 2.2, d2 / 2.2)
        a = (p1[0] + (p0[0] - p1[0]) * rr / d1, p1[1] + (p0[1] - p1[1]) * rr / d1)
        b = (p1[0] + (p2[0] - p1[0]) * rr / d2, p1[1] + (p2[1] - p1[1]) * rr / d2)
        for k in range(seg + 1):
            t = k / seg; out.append(((1 - t) ** 2 * a[0] + 2 * (1 - t) * t * p1[0] + t * t * b[0], (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * p1[1] + t * t * b[1]))
    out.append(pts[-1]); return out
def resample(pts, n):  # n pontos estritamente entre o primeiro e o último
    segs = [(pts[i], pts[i + 1]) for i in range(len(pts) - 1)]; L = [math.dist(a, b) for a, b in segs]; tot = sum(L); out = []
    for k in range(1, n + 1):
        t = tot * k / (n + 1); acc = 0
        for (a, b), l in zip(segs, L):
            if acc + l >= t and l > 0:
                f = (t - acc) / l; out.append((a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f)); break
            acc += l
    return out

# ---------- o caminho principal (espiral pela bandeira) ----------
M = 150
los_in = [(CX + (x - CX) * .84, CY + (y - CY) * .84) for x, y in LOS]   # volta por dentro do losango
L_, T_, R_, B_ = los_in
ret = [(M, H - M - 60), (M, M), (W - M, M), (W - M, H - M), (CX + 420, H - M)]
los = [(CX + 420, H - M), (B_[0] + 150, B_[1] + 40), B_, L_, T_, R_, (CX + 330, CY + 420)]
base = rounded(ret + los[1:], 230)
# espiral do círculo: começa na borda de dentro do losango e fecha no centro
a0 = math.atan2(base[-1][1] - CY, base[-1][0] - CX); esp = []
VOLTAS, R0, R1 = 1.3, math.dist(base[-1], (CX, CY)), 190
for k in range(1, 400):
    t = k / 400; ang = a0 - 2 * math.pi * VOLTAS * t   # sentido horário na tela
    r = R0 + (R1 - R0) * t ** .85
    esp.append((CX + r * math.cos(ang), CY + r * math.sin(ang)))
esp += [(CX + (esp[-1][0] - CX) * f, CY + (esp[-1][1] - CY) * f) for f in (.6, .3)] + [(CX, CY)]
path = densify(base + esp, 4)
S_ = [0]
for a, b in zip(path, path[1:]): S_.append(S_[-1] + math.dist(a, b))
TOT = S_[-1]
def at(s):  # ponto e normal (à direita do sentido, que aponta para dentro) no comprimento s
    i = max(1, min(len(path) - 1, bisect.bisect_left(S_, s)))
    (ax, ay), (bx, by) = path[i - 1], path[i]; l = math.dist((ax, ay), (bx, by)) or 1
    f = (s - S_[i - 1]) / l if l else 0; tx, ty = (bx - ax) / l, (by - ay) / l
    return (ax + (bx - ax) * f, ay + (by - ay) * f), (-ty, tx)
def s_of(pt):  # comprimento até o ponto do caminho mais perto de pt
    return S_[min(range(len(path)), key=lambda k: math.dist(path[k], pt))]
def s_in_base(pt):
    best = min(range(len(path)), key=lambda k: math.dist(path[k], pt) + (0 if S_[k] < S_base_end else 1e9)); return S_[best]
S_base_end = poly_len(densify(base, 4)) + 1

# regiões do tronco: pontos de troca ao longo do caminho
corte = [s_in_base((M, M + 400)), s_in_base((W - M, M + 300)), s_in_base((CX + 420, H - M)), S_base_end - 5]
def reg_tronco(s): return TRUNK[sum(s > c for c in corte)]

# bifurcações: [centro (ponto de referência), comprimento, lado (+1 para dentro, -1 para fora), amplitude]
FDEF = [((M, H * .68), 900, 1, 290), ((W * .25, M), 900, 1, 290), ((W * .62, M), 900, 1, 290), ((W - M, H * .31), 880, 1, 290),
        ((W - M, H * .74), 780, 1, 270), ((W * .73, H - M), 800, 1, 240),
        (((B_[0] + L_[0]) / 2, (B_[1] + L_[1]) / 2), 900, -1, 260), (((L_[0] + T_[0]) / 2, (L_[1] + T_[1]) / 2), 900, -1, 260),
        (((T_[0] + R_[0]) / 2, (T_[1] + R_[1]) / 2), 900, -1, 260)]

FORKS_S = sorted([(s_of(c) - ln / 2, s_of(c) + ln / 2, d, A, i) for i, (c, ln, d, A) in enumerate(FDEF)])
FORKS_S = [(a, b, d, A, FORKS[k]) for k, (a, b, d, A, _) in enumerate(FORKS_S)]
def gerar(ESP):
    random.seed(151)
    nodes = []
    def add(x, y, region, branch, kind="normal", value=0):
        nodes.append(dict(id=len(nodes), x=round(x), y=round(y), kind=kind, value=value, region=region, branch=branch, next_a=None, next_b=None)); return len(nodes) - 1
    def risky_kinds(n):
        ks = ["recuo"] * round(n * .45) + ["carta"] * round(n * .2) + ["raio"] * max(1, round(n * .1)) + ["bau"] * round(n * .1)
        ks += ["normal"] * (n - len(ks)); ks = ks[:n]; random.shuffle(ks)
        if ks[0] == "recuo": ks[0], ks[-1] = ks[-1], ks[0]
        return ks
    def safe_kinds(n):
        ks = ["bau"] * round(n * .18) + ["pagamento"] * 2 + ["xp"] * round(n * .1) + ["avanco"] * max(1, round(n * .06))
        ks += ["normal"] * (n - len(ks)); ks = ks[:n]; random.shuffle(ks); return ks
    TR = lambda i: ("raio" if i % 23 == 17 else "troca" if i % 29 == 13 else "avanco" if i % 17 == 9 else "recuo" if i % 19 == 14 else
                    "pagamento" if i % 13 == 6 else "carta" if i % 8 == 3 else "bau" if i % 11 == 7 else "xp" if i % 21 == 11 else "normal")
    forks = FORKS_S
    info = []; counter = 0
    def tronco(s0, s1, primeiro):
        nonlocal counter
        n = max(1, round((s1 - s0) / ESP)); ids = []
        for k in range(0 if primeiro else 1, n + 1):
            s = s0 + (s1 - s0) * k / n; (x, y), _ = at(s); counter += 1; kd = TR(counter)
            ids.append(add(x, y, reg_tronco(s), "tronco", kd, 3 if kd in ("avanco", "recuo") else 0))
        for a, b in zip(ids, ids[1:]): nodes[a]["next_a"] = b
        return ids
    pos = 0.0; prev = None; first = True
    for (a, b, d, A, names) in forks + [(TOT, TOT, 0, 0, None)]:
        ids = tronco(pos, a, first); first = False
        if prev is not None: nodes[prev]["next_a"] = ids[0]
        prev = ids[-1]
        if names is None: break
        for i in ids[-2:]:
            if nodes[i]["kind"] not in ("inicio",): nodes[i]["kind"] = "normal"; nodes[i]["value"] = 0
        fork = prev
        dense = [a + (b - a) * k / 60 for k in range(61)]
        safe_pts = []; risky_pts = []
        for k, s in enumerate(dense):
            (x, y), (nx, ny) = at(s); w = math.sin(math.pi * k / 60)
            safe_pts.append((x + nx * d * A * w, y + ny * d * A * w)); risky_pts.append((x - nx * d * 45 * w, y - ny * d * 45 * w))
        ns = max(12, round(poly_len(safe_pts) / ESP)); nr = max(9, round(ns * .8))
        s_ids = [add(x, y, names[0], "seguro", k, 2 if k == "avanco" else 0) for (x, y), k in zip(resample(safe_pts, ns), safe_kinds(ns))]
        r_ids = [add(x, y, names[1], "arriscado", k, 6 if k == "recuo" else 0) for (x, y), k in zip(resample(risky_pts, nr), risky_kinds(nr))]
        for p, q in zip(s_ids, s_ids[1:]): nodes[p]["next_a"] = q
        for p, q in zip(r_ids, r_ids[1:]): nodes[p]["next_a"] = q
        nodes[fork]["kind"] = "bifurcacao"; nodes[fork]["value"] = 0; nodes[fork]["next_a"] = s_ids[0]; nodes[fork]["next_b"] = r_ids[0]
        (mx, my), _ = at(b); merge = add(mx, my, reg_tronco(b), "tronco", "normal")
        nodes[s_ids[-1]]["next_a"] = merge; nodes[r_ids[-1]]["next_a"] = merge
        info.append(dict(fork=fork, safe=s_ids, risky=r_ids, names=names))
        prev = merge; pos = b
        # duas casas comuns depois da junção
    nodes[0]["kind"] = "inicio"; nodes[0]["value"] = 0
    last = prev; nodes[last]["kind"] = "castelo"; nodes[last]["region"] = "Castelo da Liga"; nodes[last]["value"] = 0
    # junções e vizinhas da junção ficam comuns
    for f in info:
        mg = nodes[f["safe"][-1]]["next_a"]; nodes[mg]["kind"] = "normal"; nodes[mg]["value"] = 0
    return nodes, info

# acha o espaçamento que dá o número de casas pedido
lo, hi = 30.0, 90.0
for _ in range(40):
    mid = (lo + hi) / 2; n = len(gerar(mid)[0])
    if n > ALVO: lo = mid
    else: hi = mid
best = None
for e in [hi + k * .005 for k in range(-400, 401)]:
    nn, ff = gerar(e)
    if len(nn) == ALVO: best = (e, nn, ff); break
if not best: e = hi; nn, ff = gerar(e); best = (e, nn, ff)
ESP, nodes, forks_info = best

# distância até o castelo
castle = [n for n in nodes if n["kind"] == "castelo"][0]["id"]
dist = {castle: 0}; changed = True
while changed:
    changed = False
    for n in nodes:
        c = [dist[x] for x in (n["next_a"], n["next_b"]) if x is not None and x in dist]
        if c and (n["id"] not in dist or dist[n["id"]] > 1 + min(c)): dist[n["id"]] = 1 + min(c); changed = True
assert len(dist) == len(nodes), "nós sem caminho até o castelo"
for n in nodes: n["dist"] = dist[n["id"]]
def walk(choice):
    i, s = 0, 0
    while nodes[i]["kind"] != "castelo":
        n = nodes[i]; i = n["next_b"] if (choice == "b" and n["next_b"] is not None) else n["next_a"]; s += 1
    return s
from collections import Counter
md = min(math.dist((a["x"], a["y"]), (nodes[a["next_a"]]["x"], nodes[a["next_a"]]["y"])) for a in nodes if a["next_a"] is not None)
# casas de trechos diferentes muito perto (o que importa para não embolar o desenho)
viz = {n["id"]: {n["next_a"], n["next_b"]} for n in nodes}
for n in nodes:
    for t in (n["next_a"], n["next_b"]):
        if t is not None: viz[t].add(n["id"])
perto = [(a["id"], b["id"], round(math.dist((a["x"], a["y"]), (b["x"], b["y"])))) for a in nodes for b in nodes
         if a["id"] < b["id"] and b["id"] not in viz[a["id"]] and math.dist((a["x"], a["y"]), (b["x"], b["y"])) < 46]
inside = all(40 < n["x"] < W - 40 and 60 < n["y"] < H - 40 for n in nodes)
print("espaçamento:", round(ESP, 2), "| casas:", len(nodes), "| todo seguro:", walk("a"), "| todo arriscado:", walk("b"), "| bifurcações:", len(forks_info))
print("menor passo:", round(md), "| pares perto (<46px, não vizinhos):", len(perto), perto[:8], "| dentro:", inside)
print(Counter(n["kind"] for n in nodes))
MOVE = 13.5; SAL = 90
print("\nbifurcação | seguro | arriscado | dist. efetiva segura x arriscada | moedas extras na segura")
for f in forks_info:
    S2 = [nodes[i] for i in f["safe"]]; R2 = [nodes[i] for i in f["risky"]]
    ls, lr = len(S2) + 1, len(R2) + 1
    p_rec = sum(n["kind"] == "recuo" for n in R2) / len(R2); loss = p_rec * 6
    gain_s = sum(n["kind"] == "avanco" for n in S2) / len(S2) * 2
    eff_r = lr + (lr / MOVE) * loss; eff_s = ls - (ls / MOVE) * gain_s
    coins = sum(n["kind"] == "pagamento" for n in S2) * SAL + (ls / MOVE) * (sum(n["kind"] == "bau" for n in S2) / len(S2)) * 30
    print(f"{f['names'][0][:18]:18s} x {f['names'][1][:18]:18s} | {ls:3d} | {lr:3d} | {eff_s:5.1f} x {eff_r:5.1f} | +{coins:.0f}")
# placas das 5 regiões do tronco: no meio de cada trecho
labels = []
for r in TRUNK:
    ns = sorted([n for n in nodes if n["region"] == r and n["branch"] == "tronco"], key=lambda n: -n["dist"])
    if r == "Planalto Real": labels.append([r, round(CX), round(CY - RAIO * .63)]); continue
    k = ns[len(ns) // 2]; dx, dy = CX - k["x"], CY - k["y"]; d = math.hypot(dx, dy) or 1
    sinal = -1 if r == "Pântano" else 1   # no losango a placa vai para fora; no retângulo, para dentro
    labels.append([r, round(k["x"] + sinal * dx / d * 80), round(k["y"] + sinal * dy / d * 80)])
meta = {"w": W, "h": H, "water": [], "bandeira": True, "losango": [[round(x), round(y)] for x, y in LOS], "circulo": [round(CX), round(CY), round(RAIO)], "labels": labels}
json.dump(dict(nodes=nodes, meta=meta), open(os.path.join(os.path.dirname(os.path.abspath(__file__)), OUT), "w", encoding="utf-8"), ensure_ascii=False)
print("salvo em", OUT)
