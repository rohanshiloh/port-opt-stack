"""Labs B4 and C4 in NumPy: pay.q's mirror, on the same random stream (Park and Miller's, as in the other three papers).
Writes bench/pay_expected.csv, which pay.q reads back and compares, and bench/pay.json for the charts.

    cd ~/Code/port-opt-stack && python3 bench/pay.py          (needs numpy, scipy, osqp)

B4  what a doubt about alpha does to today's trades, and what each redraw costs beside a fill
C4  the loop closed: a decaying signal, targets executed, every cost paid, with a signal that works and one that does not"""
import json, os, sys, time
import numpy as np, scipy.sparse as sp, osqp
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from model import single, mpc, INF

M31 = 2 ** 31 - 1
PW = np.empty(4096, np.int64); x = 1
for i in range(4096): x = x * 16807 % M31; PW[i] = x
class Rng:
    """x -> 16807 x mod 2^31 - 1, in blocks of 4096"""
    def __init__(s, seed): s.s = seed
    def u(s, n):
        out = []
        for _ in range(-(-n // 4096)): b = PW * s.s % M31; out.append(b); s.s = int(b[-1])
        r = np.concatenate(out)[:n]; s.s = int(r[-1]); return r / M31
    def nrm(s, n):
        h = (n + 1) // 2; u = s.u(h); v = s.u(h); r = np.sqrt(-2 * np.log(u)); t = 2 * np.pi * v
        return np.r_[r * np.cos(t), r * np.sin(t)][:n]

def uni(g, n, k):
    """port.q's universe on the shared stream, with uncorrelated factors. Annual units."""
    X = .3 * g.nrm(n * k).reshape(n, k); X[:, 0] += 1
    fv = np.r_[.18, .02 + .06 * g.u(k - 1)]; De = (.15 + .3 * g.u(n)) ** 2; ka = 1e-4 * (2 + 6 * g.u(n)); et = .25 + .75 * g.u(n)
    al = .03 * g.nrm(n); h0 = .5 + g.u(n)
    return dict(alpha=al, X=X, F=np.diag(fv ** 2), fv=fv, Delta=De, h0=h0 / h0.sum(), lo=np.zeros(n), hi=np.full(n, max(.02, 15 / n)), kappa=ka,
                eta=et, lam=2., tau=.1, tmax=np.full(n, INF), fl=np.full(k, -INF), fu=np.full(k, INF), budget=1.)

def setup(prob, n):
    P, q, A, l, u = prob[:5]; m = osqp.OSQP()
    m.setup(sp.triu(P).tocsc(), q, A.tocsc(), l, u, verbose=False, eps_abs=1e-7, eps_rel=1e-7, max_iter=200000, rho=max(.1, n / 70)); return m
def solve(m):
    t = time.perf_counter(); r = m.solve(); ms = 1e3 * (time.perf_counter() - t); assert r.info.status == "solved", r.info.status; return r.x, ms, r.info.iter

E = []
def put(k, v, tol): E.append((k, float(v), tol))

# ---- B4: which of today's trades survive a doubt about alpha -----------------------------------------------------
B4 = dict(n=500, k=50, D=500, s=(.01, .03, .10))
def b4():
    n, k, D = B4["n"], B4["k"], B4["D"]; g = Rng(11); d = uni(g, n, k); pr = single(d); P, q, A, l, u, ix = pr; m = setup(pr, n)
    x, cold, _ = solve(m); h = x[:n]; h0 = d["h0"]; tr = h - h0; tick = 1e-5; on = np.abs(tr) > tick; rT, rO = ix["rT"], k + 1 + 4 * n
    l2, u2 = l.copy(), u.copy(); tf = []                     # forty fills, for the clock: 1% of names, a quarter of the way
    c = max(1, n // 100)
    for e in range(40):
        a = (7 * e + np.arange(c)) % n; dh = np.zeros(n); dh[a] = .25 * (h[a] - l2[rT + a]); l2[rT:rT + n] += dh; u2[rT:rT + n] += dh
        u2[rO] = max(0, u2[rO] - np.abs(dh).sum()); m.update(l=l2, u=u2); tf.append(solve(m)[1:])
    m.update(l=l, u=u); solve(m); Z = g.nrm(D * n).reshape(D, n); rows = []; q2 = q.copy()
    put("b4.traded", on.sum(), 0); put("b4.turn", np.abs(tr).sum(), 1e-5)
    out = dict(cold=cold, fillMs=float(np.median([t for t, _ in tf])), fillIter=float(np.median([i for _, i in tf])), levels=[])
    for s in B4["s"]:
        W = np.empty((D, n)); tm = []
        for i in range(D): q2[:n] = -(d["alpha"] + s * Z[i]); m.update(q=q2); x, ms, it = solve(m); W[i] = x[:n]; tm.append((ms, it))
        T = W - h0; keep = ((np.abs(T) > tick) & (np.sign(T) == np.sign(tr))).mean(0); tag = f"b4.{round(100 * s)}"
        put(tag + ".sure", (keep[on] >= .9 - 1e-9).mean(), .02); put(tag + ".avgKeep", keep[on].mean(), .01); put(tag + ".dist", .5 * np.abs(W - h).sum(1).mean(), 1e-3)
        out["levels"].append(dict(s=s, ms=float(np.median([t for t, _ in tm])), iter=float(np.median([i for _, i in tm])), keep=sorted(keep[on].tolist(), reverse=True), total=sum(t for t, _ in tm) / 1e3))
    return out

# ---- C4: the loop closed -------------------------------------------------------------------------------------------
PHI, IC, T, NW, N, K, H = .9, .02, 250, 20, 100, 5, 3
RULES = ["hold", "equal", "single", "scaled", "mpo"]
def world(w, skill):
    g = Rng(100 + w); d = uni(g, N, K); d["F"] = d["F"] / 252; d["Delta"] = d["Delta"] / 252; d["eta"] = d["eta"] * N / 2000; d["alpha"] = np.zeros(N); d["h0"] = np.full(N, 1 / N)
    sd = np.sqrt(d["Delta"]); EF, EU, EA = g.nrm(T * K).reshape(T, K), g.nrm(T * N).reshape(T, N), g.nrm(T * N).reshape(T, N)
    A = np.empty((T, N)); A[0] = EA[0]
    for t in range(1, T): A[t] = PHI * A[t - 1] + (1 - PHI ** 2) ** .5 * EA[t]
    A *= IC * sd; R = (EF * d["fv"] / 252 ** .5) @ d["X"].T + EU * sd + skill * A
    def opt(H_, mult):
        pr = single(d) if H_ == 1 else mpc(d, H_, PHI); q, l, u = pr[1].copy(), pr[3].copy(), pr[4].copy(); m = setup(pr, N); N1 = 3 * N + K
        def f(h, a):
            for j in range(H_): q[j * N1:j * N1 + N] = -mult * a * PHI ** j
            l[K:K + N] = h; u[K:K + N] = h; m.update(q=q, l=l, u=u); w = np.maximum(solve(m)[0][:N], 0); return w / w.sum()
        return f
    pol = dict(hold=lambda h, a: h, equal=lambda h, a: np.full(N, 1 / N), single=opt(1, 1), scaled=opt(1, 1 / (1 - PHI)), mpo=opt(H, 1)); out = []
    for nm in RULES:
        h = d["h0"]; x = []; to = c = ea = 0.
        for t in range(T):
            w_ = pol[nm](h, A[t]); dw = np.abs(w_ - h); ct = d["kappa"] @ dw + d["eta"] @ dw ** 2; r = w_ @ R[t]
            x.append(r - ct); to += dw.sum(); c += ct; ea += w_ @ A[t]; h = w_ * (1 + R[t]) / (1 + r)
        x = np.array(x); a = 252 / T; out.append((252 * x.mean(), 252 ** .5 * x.std(), a * to, a * c, a * (skill * ea - c)))
    return out
MEAS = ["ret", "vol", "turn", "cost", "net"]
def c4():
    out = {}
    for skill in (1, 0):
        O = np.array([world(w, skill) for w in range(NW)]); out[skill] = O.tolist()
        for j, nm in enumerate(RULES):
            for i, me in enumerate(MEAS): put(f"c4.{skill}.{nm}.{me}", O[:, j, i].mean(), dict(turn=.02).get(me, 2e-4))
            dd = O[:, j, 0] - O[:, 0, 0]; put(f"c4.{skill}.{nm}.d", dd.mean(), 2e-4); put(f"c4.{skill}.{nm}.se", dd.std(ddof=1) / NW ** .5, 2e-4)
        for a, b in ((4, 3), (3, 2)):
            z = O[:, a, 4] - O[:, b, 4]; put(f"c4.{skill}.{RULES[a]}.{RULES[b]}", z.mean(), 2e-4); put(f"c4.{skill}.{RULES[a]}.{RULES[b]}.se", z.std(ddof=1) / NW ** .5, 2e-4)
    return out

if __name__ == "__main__":
    t = time.time(); B = b4(); print("B4 %.0fs" % (time.time() - t), flush=True); t = time.time(); C = c4(); print("C4 %.0fs" % (time.time() - t))
    with open(os.path.join(HERE, "pay_expected.csv"), "w") as f: f.write("name,val,tol\n" + "".join(f"{k},{v!r},{tol!r}\n" for k, v, tol in E))
    json.dump(dict(b4=B, c4=C, rules=RULES, meas=MEAS), open(os.path.join(HERE, "pay.json"), "w"))
    print({k: B[k] for k in ("cold", "fillMs", "fillIter")}, [{k: v for k, v in L.items() if k != "keep"} for L in B["levels"]])
    for k, v, _ in E: print(f"{k:28s} {v:.6g}")
