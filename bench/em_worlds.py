"""Lab B3 over many draws: em.q's experiment in NumPy, 200 times with fresh random numbers. Writes bench/em_worlds.json.

    cd ~/Code/port-opt-stack && python3 bench/em_worlds.py"""
import json, os
import numpy as np
def run(seed, n=50, k1=4, T=750, Tr=500):
    """one world: the daily risk, realised over the test days and predicted, of each model's minimum-variance book, in bp"""
    g = np.random.default_rng(seed); X1 = g.standard_normal((n, k1)); Xt = g.standard_normal((n, 1))
    R = .02 * g.standard_normal((T, n)) + (X1 @ (.02 * g.standard_normal((k1, T))) + Xt @ (.02 * g.standard_normal((1, T)))).T
    a, b = R[:Tr], R[Tr:]; w = .5 ** (np.arange(Tr)[::-1] / 126); w /= w.sum(); S = (a * w[:, None]).T @ a
    P = np.linalg.inv(X1.T @ X1) @ X1.T; F = P @ S @ P.T; M = np.eye(n) - X1 @ P; D = np.diag(M @ S @ M.T).copy()
    Vb = X1 @ F @ X1.T + np.diag(D); X2 = .01 * g.standard_normal((n, 1))
    for _ in range(30):
        Z = np.hstack([X1, X2]); O = np.zeros((k1 + 1, k1 + 1)); O[:k1, :k1] = np.linalg.inv(F); O[k1, k1] = 1
        G = np.linalg.inv(O + Z.T @ (Z / D[:, None])); B = G @ (Z / D[:, None]).T; Sx = S @ B.T; E = G + B @ Sx
        F = E[:k1, :k1]; X2 = (Sx[:, k1:] - X1 @ E[:k1, k1:]) / E[k1, k1]; Z = np.hstack([X1, X2])
        D = np.maximum(1e-12, np.diag(S) + np.einsum("ij,jk,ik->i", Z, E, Z) - 2 * (Z * Sx).sum(1))
    Ve = X1 @ F @ X1.T + X2 @ X2.T + np.diag(D); o = []
    for V in (Vb, Ve): h = np.linalg.solve(V, np.ones(n)); h /= h.sum(); o += [1e4 * np.sqrt(np.mean((b @ h) ** 2)), 1e4 * np.sqrt(h @ V @ h)]
    return o
if __name__ == "__main__":
    A = np.array([run(s) for s in range(200)]); se = lambda x: float(x.std(ddof=1) / len(x) ** .5); d = A[:, 0] - A[:, 2]
    out = dict(worlds=200, base=A[:, :2].mean(0).tolist(), ext=A[:, 2:].mean(0).tolist(), diff=float(d.mean()), se=se(d), wins=int((d > 0).sum()),
               baseBias=float((A[:, 0] / A[:, 1] - 1).mean()), baseBiasSe=se(A[:, 0] / A[:, 1]), extBias=float((A[:, 2] / A[:, 3] - 1).mean()), baseLow=float((A[:, 0] > A[:, 1]).mean()))
    json.dump(out, open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "em_worlds.json"), "w"), indent=1); print(out)
