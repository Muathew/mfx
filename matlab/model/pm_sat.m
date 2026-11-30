function y = pm_sat(x, w)
%PM_SAT  Saturate to the range of a W-bit two's complement number (aud_pkg::sat_w).
y = min(max(x, -2^(w - 1)), 2^(w - 1) - 1);
end
