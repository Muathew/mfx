function u = pm_fir_interp8(x, C)
%PM_FIR_INTERP8  Polyphase FIR interpolator, bit-exact model of rtl/dsp/fir_interp8.sv.
%
%   For every input sample x[n] the RTL computes OS outputs, phase p = 0..OS-1:
%       u[OS*n + p] = round_sat( sum_k FIR_H[OS*k + p] * x[n-k],  FIR_FRAC - log2(OS) )
%   The smaller shift gives the interpolation gain of OS. History starts at zero.
%   x : one channel's samples (column). u : OS*numel(x) samples (column).
os = C.fir.os;
hq = C.fir.hq(:);
shift = C.fir.frac - log2(os);
U = zeros(os, numel(x));
for p = 0:os - 1
    acc = filter(hq(p + 1:os:end), 1, x(:));     % exact: integer products and sums < 2^53
    U(p + 1, :) = pm_round_sat(acc, shift, 24).';
end
u = U(:);
end
