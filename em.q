/ em.q: add statistical factors to a factor model by EM, after Tzikas, Candès, Hastie, Boyd,
/ Kochenderfer and Kahn, "Enhancing a Risk Model by Adding Transient Statistical Factors" (2026).
/ Model: r = X1 f1 + X2 f2 + u, with cov f1 = F1, cov f2 = I and cov u = diag Delta.
/ X1 is the given exposure matrix; EM fits F1, the new exposures X2 and Delta.
/ Runs on its own, with no shim:  q em.q
\S 42
nrm:{[m] (sqrt -2*log m?1f)*cos 2*acos[-1]*m?1f};              / standard normals, Box–Muller
eye:{"f"$x=/:x:til x};                                            / identity matrix
dg:{x@'til count x};                                              / a matrix's diagonal
ewma:{[T;hl] w:0.5 xexp reverse[til T]%hl; w%sum w};              / newest date weighs most
mom:{[R;w] flip[R*w] mmu R};                                      / weighted second moment, n×n (R is T×n)
covM:{[X;F;D] (X mmu F mmu flip X)+D*eye count D};                 / X F X' + diag D

/ the base model: factor returns by least squares, Delta from what they leave behind
base:{[S;X1] P:inv[flip[X1] mmu X1] mmu flip X1; M:eye[count X1]-X1 mmu P;
  `F1`D!(P mmu S mmu flip P; dg M mmu S mmu flip M)};

/ one EM step. E: the factor returns' posterior given each day's returns, summarised through S.
/ M: new F1, X2 and Delta from the expected moments. X1 never changes.
step:{[S;X1;st] k1:count X1 0; k2:count st[`X2] 0; F:X1,'st`X2;
  Oi:(inv[st`F1],'(k1;k2)#0f),((k2;k1)#0f),'eye k2;              / inverse of diag(F1, I)
  G:inv Oi+flip[F] mmu F%st`D;                                    / posterior covariance, k×k
  B:G mmu flip F%st`D;                                            / posterior mean = B r
  Sxz:S mmu flip B; Ezz:G+B mmu Sxz;                              / E[r z'] and E[z z']
  X2:((k1 _'Sxz)-X1 mmu k1 _'k1#Ezz) mmu inv k1 _'k1 _Ezz;
  F:X1,'X2;
  D:1e-12|(dg S)+(dg F mmu Ezz mmu flip F)-2*sum each F*Sxz;
  `F1`X2`D!(k1#'k1#Ezz; X2; D)};

/ synthetic returns: 50 names, 4 known factors and one the base model does not have
n:50; k1:4; T:750; Ttr:500;
X1:(n;k1)#nrm n*k1;
X2true:(n;1)#nrm n;
f1:(k1;T)#0.02*nrm k1*T; f2:(1;T)#0.02*nrm T; U:(T;n)#0.02*nrm T*n;
R:U+flip (X1 mmu f1)+X2true mmu f2;                               / daily returns, T×n
Rtr:Ttr#R; Rte:Ttr _ R;                                           / fit on 500 days, test on 250

S:mom[Rtr;ewma[Ttr;126]];
b0:base[S;X1];
st:30 step[S;X1]/ b0,enlist[`X2]!enlist (n;1)#0.01*nrm n;

Vb:covM[X1;b0`F1;b0`D];                                            / base model
Ve:covM[X1;st`F1;st`D]+(st`X2) mmu flip st`X2;                     / plus the statistical factor

/ the optimiser finds what the model misses: compare the minimum-variance portfolio of each
mv:{[V] x:inv[V] mmu (count V)#1f; x%sum x};
rep:{[V] h:mv V; `realisedBp`predictedBp!1e4*(sqrt avg (Rte mmu h) xexp 2; sqrt h mmu V mmu h)};
-1"recovered factor: |corr| with the hidden one = ",string abs cor[raze st`X2;raze X2true];
show ([]model:`base`extended),'(rep Vb;rep Ve);
