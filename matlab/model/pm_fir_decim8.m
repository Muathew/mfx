function y = pm_fir_decim8(v, C)
%PM_FIR_DECIM8  FIR decimator, bit-exact model of rtl/dsp/fir_decim8.sv.
%
%   The RTL keeps the last FIR_TAPS high-rate samples and computes one output after
%   every OS-th input (the one with TLAST):
%       y[n] = round_sat( sum_m FIR_H[m] * v[OS*n + OS-1 - m],  FIR_FRAC )
%   History starts at zero.
os = C.fir.os;
acc = filter(C.fir.hq(:), 1, v(:));
y = pm_round_sat(acc(os:os:end), C.fir.frac, 24);
end
