function y = pm_noise_gate(x, sel, C)
%PM_NOISE_GATE  Noise gate, bit-exact model of rtl/dsp/noise_gate.sv (one channel).
%
%   Per sample, in this order (state starts at zero = gate closed, gain 0):
%     A    = |x| * 2^envFrac
%     E    = A               if A > E
%            E - floor(E / 2^relShift)   otherwise          (peak envelope, exponential decay)
%     closed: opens when E > open(sel)*2^envFrac, hold = HOLD
%     open  : E >= close(sel)*2^envFrac -> hold = HOLD
%             else hold > 0 -> hold - 1, else close
%     G    = min(G + ATT, 2^gainFrac) if open, max(G - REL, 0) if closed
%     y    = round_sat(x * G / 2^gainFrac)   (G = 2^gainFrac passes x bit-exact)
g = C.gate;
k = sel + 1;
To = g.open(k) * 2^g.envFrac;
Tc = g.close(k) * 2^g.envFrac;
Gmax = 2^g.gainFrac;
x = x(:);
y = zeros(size(x));
E = 0; isOpen = false; hold = 0; G = 0;
for n = 1:numel(x)
    A = abs(x(n)) * 2^g.envFrac;
    if A > E
        E = A;
    else
        E = E - floor(E / 2^g.relShift);
    end
    if ~isOpen
        if E > To
            isOpen = true;
            hold = g.hold;
        end
    elseif E >= Tc
        hold = g.hold;
    elseif hold > 0
        hold = hold - 1;
    else
        isOpen = false;
    end
    if isOpen
        G = min(G + g.att, Gmax);
    else
        G = max(G - g.rel, 0);
    end
    y(n) = pm_round_sat(x(n) * G, g.gainFrac, 24);
end
end
