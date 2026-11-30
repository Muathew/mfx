function y = pm_biquad(x, L, D)
%PM_BIQUAD  2nd-order IIR (direct form I), bit-exact model of rtl/dsp/biquad.sv.
%
%   Coefficients L.Bq = [B0 B1 B2], L.NAq = [-A1 -A2] with D.C fractional bits.
%   State Y holds y with D.F extra fractional bits:
%       acc  = B0 x*2^F + B1 x[-1]*2^F + B2 x[-2]*2^F + NA1 Y[-1] + NA2 Y[-2]
%       Y    = sat_YW( round(acc / 2^C) )
%       y    = round_sat( Y / 2^F ) to 24 bits
%   State starts at zero.
x = x(:);
y = zeros(size(x));
B = L.Bq;
NA = L.NAq;
s = 2^D.F;
x1 = 0; x2 = 0; Y1 = 0; Y2 = 0;
for n = 1:numel(x)
    acc = B(1) * x(n) * s + B(2) * x1 * s + B(3) * x2 * s + NA(1) * Y1 + NA(2) * Y2;
    Y = pm_sat(pm_round_sat(acc, D.C), D.YW);
    y(n) = pm_round_sat(Y, D.F, 24);
    x2 = x1; x1 = x(n);
    Y2 = Y1; Y1 = Y;
end
end
