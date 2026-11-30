function y = pm_bitcrusher(x, depthSel, rateSel, P)
%PM_BITCRUSHER  Sample & hold + bit-depth truncation, model of rtl/dsp/bitcrusher.sv.
%   Hold windows start with the first sample (the RTL clears its counters while bypassed).
bits = P.crush.bits(min(depthSel, 4) + 1);
n    = P.crush.fact(min(rateSel, 4) + 1);
x = x(:);
held = x(floor((0:numel(x) - 1).' / n) * n + 1);
q = 2^(24 - bits);
y = floor(held / q) * q;               % AND mask on two's complement = floor
end
