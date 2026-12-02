function C = design_filters(P)
%DESIGN_FILTERS  Designs and quantises every filter of the pedal and the codec HPF.
%
%   C.fir     oversampling FIR (prototype for the 8x interpolator and the 8x decimator)
%   C.distDc  DC blocker at the distortion output
%   C.crushDc DC blocker at the bitcrusher output
%   C.lpf     2nd-order low-pass at the bitcrusher output
%   C.codec   AIC3104 ADC high-pass coefficients (N0, N1, D1)
%
%   Floating-point designs are kept next to the integer coefficients (suffix q) so the
%   quantisation error can be reported.

% ---------------- oversampling FIR ----------------
fsHi = P.fs * P.os.factor;
edges = [0 P.os.fpass P.os.fstop fsHi/2] / (fsHi/2);
h = firpm(P.os.taps - 1, edges, [1 1 0 0], [1 P.os.stopWeight]);
h = h / sum(h);                                 % DC gain exactly 1 (decimator)
hq = round(h * 2^P.os.frac);
assert(max(abs(hq)) < 2^(P.os.coefW - 1), 'FIR coefficient does not fit %d bits', P.os.coefW);
assert(mod(P.os.taps, P.os.factor) == 0 && bitand(P.os.taps / P.os.factor, P.os.taps / P.os.factor - 1) == 0, ...
       'taps per phase must be a power of two');

C.fir.os   = P.os.factor;
C.fir.h    = h(:);
C.fir.hq   = hq(:);
C.fir.frac = P.os.frac;
C.fir.coefW = P.os.coefW;

% ---------------- DC blockers ----------------
w = tan(pi * P.dc.fc / P.fs);
a = (1 - w) / (1 + w);                           % pole of the bilinear 1st-order HPF
C.distDc.a  = a;
C.distDc.A  = round(a * 2^P.dc.C);
C.crushDc   = C.distDc;                          % same spec for both outputs

% ---------------- bitcrusher low-pass ----------------
[b, a2] = butter(2, P.lpf.fc / (P.fs / 2));
C.lpf.b   = b;
C.lpf.a   = a2;
C.lpf.Bq  = round(b * 2^P.lpf.C);
C.lpf.NAq = round(-a2(2:3) * 2^P.lpf.C);         % stored negated: every term is added
lim = 2^(P.lpf.coefW - 1);
assert(all(abs([C.lpf.Bq C.lpf.NAq]) < lim), 'LPF coefficient does not fit %d bits', P.lpf.coefW);

% ---------------- noise gate ----------------
G = P.gate;
C.gate.open   = round(10.^(G.thresholdsDb / 20) * 2^23);
C.gate.close  = round(10.^((G.thresholdsDb - G.hystDb) / 20) * 2^23);
C.gate.hold   = round(G.holdMs * P.fs / 1000);
C.gate.att    = ceil(2^G.gainFrac / (G.attackMs * P.fs / 1000));
C.gate.rel    = ceil(2^G.gainFrac / (G.releaseMs * P.fs / 1000));
C.gate.envFrac  = G.envFrac;
C.gate.relShift = G.relShift;
C.gate.gainFrac = G.gainFrac;
C.gate.defaultSel = G.defaultSel;
assert(numel(C.gate.open) == 4 && all(C.gate.close < C.gate.open));

% ---------------- codec ADC HPF ----------------
wc = tan(pi * P.codec.hpf_fc / P.fs);
ac = (1 - wc) / (1 + wc);
D1 = round(ac * 32768);
N0 = floor((32768 + D1) / 2);                    % unity gain at fs/2
C.codec.N0 = N0;
C.codec.N1 = -N0;
C.codec.D1 = D1;
assert(all(abs([N0 D1]) <= 32767));
end
