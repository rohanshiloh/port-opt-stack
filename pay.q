/ pay.q: Labs B4 and C4. Are the weights any good, and what does it cost to ask?
/ B4  redraw alpha within its error, re-solve, and count which of today's trades keep their direction.
/ C4  close the loop: a signal that decays, targets executed, every cost paid, scored against doing nothing.
/ bench/pay.py is the same thing in NumPy on the same random stream; its answers are in bench/pay_expected.csv,
/ and this file ends by comparing with them, number by number.
/   cd ~/Code/port-opt-stack && q pay.q
\l qp.q
\l port.q

/ ── the random stream of the other three papers (Park and Miller) ───────────
/ x -> 16807 x mod 2^31-1, in blocks of 4096. Products are split at 16 bits, so every one stays below 2^48.
.lb.m31:2147483647;
.lb.mul:{[x;c] h:c div 65536; l:c-65536*h; ((65536*(x*h) mod .lb.m31)+x*l) mod .lb.m31};
.lb.pw:1_{.lb.mul[x;16807]}\[4096;1];
.lb.ab:last .lb.pw;
.lb.s:42;                                                         / the state; set it to seed
.lb.u:{[n] k:ceiling n%4096;
  r:n#raze .lb.mul[;.lb.ab]\[k-1;.lb.mul[.lb.pw;.lb.s]];
  .lb.s::last r; r%.lb.m31};
.lb.nrm:{[n] h:ceiling n%2; u:.lb.u h; v:.lb.u h; r:sqrt -2*log u; t:2*acos[-1]*v; n#(r*cos t),r*sin t};

/ port.q's universe on that stream, with uncorrelated factors. Annual units. fv: the factor vols
.lb.uni:{[n;k]
  X:(0.3*(n;k)#.lb.nrm n*k)+\:1f,(k-1)#0f;
  fv:0.18,0.02+0.06*.lb.u k-1; Dl:{x*x}0.15+0.3*.lb.u n;
  ka:1e-4*2+6*.lb.u n; et:0.25+0.75*.lb.u n; al:0.03*.lb.nrm n; h0:0.5+.lb.u n;
  `alpha`X`F`Delta`h0`lo`hi`kappa`eta`lambda`tau`tmax`fl`fu`budget`fv!(
    al; X; (fv*fv)*"f"${x=/:x}til k; Dl; h0%sum h0; n#0f; n#0.02|15%n; ka; et;
    2f; 0.1; n#.qp.inf; k#neg .qp.inf; k#.qp.inf; 1f; fv)};

.lb.S:{[n] `eps_abs`eps_rel`max_iter`rho!(1e-7;1e-7;200000;0.1|n%70)};
.lb.solve:{[hs] t0:.z.p; r:.qp.solve hs; ms:1e-6*`long$.z.p-t0;
  if[not `solved=r`status; '"osqp: ",string r`status]; (r`x;ms;r`iter)};
.lb.E:();
.lb.put:{[k;v] .lb.E,:enlist (`$k;`float$v);};

/ ── Lab B4: 500 names, 500 redraws of alpha at each of three sizes of doubt ───
.lb.fill:{[hs;h;c;st;e] b:st 0; n:b`n; a:((7*e)+til c) mod n;
  dh:@[n#0f;a;:;0.25*(h a)-(b`l) b[`rT]+a];
  b:.po.fill[b;dh]; .qp.update[hs;::;b`l;b`u]; (b;.lb.solve[hs] 1)};
.lb.draw:{[c;s;z] b:.po.alpha[c`b;(c`alpha)+s*z]; .qp.update[c`hs;b`q;::;::];
  r:.lb.solve c`hs; ((b`n)#r 0;r 1;r 2)};
.lb.level:{[c;s] R:.lb.draw[c;s] each c`Z; W:R[;0]; T:W-\:c`h0;
  keep:(avg (1e-5<abs T)&(signum T)=\:signum c`tr) where c`on;     / share of draws that trade each name the same way
  tag:"b4.",string `long$100*s;
  .lb.put[tag,".sure";avg keep>=0.9-1e-9]; .lb.put[tag,".avgKeep";avg keep];
  .lb.put[tag,".dist";avg 0.5*sum each abs W-\:c`h];
  `doubt`redrawMs`iterations`tradesKept`sureTrades!(s;med R[;1];med R[;2];avg keep;avg keep>=0.9-1e-9)};
.lb.b4:{[n;k;D] .lb.s:11; d:.lb.uni[n;k]; b:.po.single d; hs:.po.setup[b;.lb.S n];
  r:.lb.solve hs; h:n#r 0; tr:h-d`h0; on:1e-5<abs tr;
  F:.lb.fill[hs;h;1|n div 100]\[(b;0n);til 40];                    / forty fills, for the clock
  .qp.update[hs;::;b`l;b`u]; .lb.solve hs;
  .lb.put["b4.traded";sum on]; .lb.put["b4.turn";sum abs tr];
  c:`hs`b`alpha`h0`h`tr`on`Z!(hs;b;d`alpha;d`h0;h;tr;on;(D;n)#.lb.nrm D*n);
  t:.lb.level[c] each 0.01 0.03 0.1; .qp.free hs;
  -1"B4: ",string[sum on]," names trade; a fill re-solves in ",string[med F[;1]]," ms";
  t};

/ ── Lab C4: 20 worlds of 250 days, 100 names, five rules ──────────────────────
.lb.PHI:0.9; .lb.IC:0.02; .lb.RULES:`hold`equal`single`scaled`mpo; .lb.MEAS:`ret`vol`turn`cost`net;
/ a rule that optimises: H periods, alpha scaled by mult. Every day only q (alpha) and h0 move. Returns (handle;rule)
.lb.opt:{[d;H;mult] n:count d`h0; b:$[H=1;.po.single d;.po.mpo[d;H;.lb.PHI]]; hs:.po.setup[b;.lb.S n];
  ix:raze (((b`N) div H)*til H)+\:til n;
  (hs;{[hs;b;ix;ql;h;a] n:count h; r:(b`rT)+til n;
    .qp.update[hs;@[b`q;ix;:;raze neg ql*\:a];@[b`l;r;:;h];@[b`u;r;:;h]];
    w:0f|n#first .lb.solve hs; w%sum w}[hs;b;ix;mult*.lb.PHI xexp til H])};
/ one day: see the signal, trade at the close, pay, earn tomorrow's return, drift
/ state: weights; net returns; turnover; cost; the signal earned
.lb.day:{[d;f;st;a;r] h:st 0; w:f[h;a]; dw:abs w-h; c:((d`kappa) wsum dw)+(d`eta) wsum dw*dw; g:w wsum r;
  (w*(1+r)%1+g; st[1],g-c; st[2]+sum dw; st[3]+c; st[4]+w wsum a)};
.lb.score:{[T;skill;st] x:st 1; y:252%T; (252*avg x;(sqrt 252f)*dev x;y*st 2;y*st 3;y*(skill*st 4)-st 3)};
.lb.world:{[n;k;T;H;skill;w] .lb.s:100+w; d:.lb.uni[n;k];
  d[`F]:d[`F]%252; d[`Delta]:d[`Delta]%252; d[`eta]:d[`eta]*n%2000; d[`alpha]:n#0f; d[`h0]:n#1%n;
  sd:sqrt d`Delta; EF:(T;k)#.lb.nrm T*k; EU:(T;n)#.lb.nrm T*n; EA:(T;n)#.lb.nrm T*n;
  A:(enlist EA 0),{[p;x;e] (p*x)+e*sqrt 1-p*p}[.lb.PHI]\[EA 0;1_EA];
  A:A*\:.lb.IC*sd;                                                 / the signal: a daily expected return per name
  R:((EF*\:(d`fv)%sqrt 252f) mmu flip d`X)+(EU*\:sd)+skill*A;
  o:(.lb.opt[d;1;1f];.lb.opt[d;1;1%1-.lb.PHI];.lb.opt[d;H;1f]);
  fs:({[h;a] h};{[h;a] (count h)#1%count h}),o[;1];
  z:{[d;A;R;f] .lb.day[d;f]/[(d`h0;0#0f;0f;0f;0f);A;R]}[d;A;R] each fs;
  .qp.free each o[;0];
  .lb.score[T;skill] each z};
.lb.c4:{[skill] O:.lb.world[100;5;250;3;skill] each til 20; tag:"c4.",string[skill],"."; se:{(sdev x)%sqrt count x};
  {[O;tag;se;j] nm:tag,string .lb.RULES j; .lb.put'[(nm,"."),/:string .lb.MEAS;avg O[;j]];
    z:O[;j;0]-O[;0;0]; .lb.put[nm,".d";avg z]; .lb.put[nm,".se";se z]}[O;tag;se] each til 5;
  {[O;tag;se;p] nm:tag,"." sv string .lb.RULES p; z:O[;p 0;4]-O[;p 1;4]; .lb.put[nm;avg z]; .lb.put[nm,".se";se z]}[O;tag;se] each (4 3;3 2);
  M:avg O; ([] rule:.lb.RULES; netPct:100*M[;4]; costBp:1e4*M[;3]; turnover:M[;2]; volPct:100*M[;1])};

/ ── run, then compare with the mirror ─────────────────────────────────────────
show .lb.b4[500;50;500];
-1"C4, a signal that works: a year, after costs"; show .lb.c4 1;
-1"C4, a signal that is noise"; show .lb.c4 0;
X:1!("SFF";enlist ",") 0: `:bench/pay_expected.csv;
T:([] name:.lb.E[;0]; q:.lb.E[;1]) lj X;
T:update ok:tol>=(abs q-val)-1e-12 from T;
if[count bad:select from T where not ok; show bad];
-1 string[sum T`ok]," of ",string[count X]," match bench/pay_expected.csv";
