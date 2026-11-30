function y = pm_dc_blocker(x, A, D)
%PM_DC_BLOCKER  First-order DC blocker, bit-exact model of rtl/dsp/dc_blocker.sv.
%
%   State Y holds y with D.F extra fractional bits, a = A / 2^D.C:
%       Y[n] = sat_YW( (x[n] - x[n-1]) * 2^F + round(A * Y[n-1] / 2^C) )
%       y[n] = round_sat( Y[n] / 2^F ) to 24 bits
%   State starts at zero.
x = x(:);
y = zeros(size(x));
x1 = 0;
Y1 = 0;
for n = 1:numel(x)
    Y = (x(n) - x1) * 2^D.F + pm_round_sat(A * Y1, D.C);
    Y = pm_sat(Y, D.YW);
    y(n) = pm_round_sat(Y, D.F, 24);
    x1 = x(n);
    Y1 = Y;
end
end
