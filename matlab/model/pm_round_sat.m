function y = pm_round_sat(acc, shift, w)
%PM_ROUND_SAT  Round half up, shift right by SHIFT bits, optionally saturate to W-bit signed.
%   Same rule as aud_pkg::round_sat / rshift_round in the RTL.
%   ACC must hold exact integers below 2^53 (true for every caller in this model).
if shift > 0
    y = floor((acc + 2^(shift - 1)) / 2^shift);
else
    y = acc;
end
if nargin > 2
    y = pm_sat(y, w);
end
end
