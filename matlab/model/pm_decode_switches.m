function S = pm_decode_switches(sw, P)
%PM_DECODE_SWITCHES  Slide-switch value -> pedal settings (rtl/ctrl/switch_ctrl.sv).
sw = double(sw);                       % hex literals such as 0x0D are uint8 in MATLAB
S.distOn   = bitand(sw, 1) ~= 0;
S.crushOn  = bitand(sw, 2) ~= 0;
S.drive    = bitand(bitshift(sw, -2), 3);
S.depthSel = P.sw.depthSel(bitand(bitshift(sw, -4), 3) + 1);
S.rateSel  = P.sw.rateSel(bitand(bitshift(sw, -6), 3) + 1);
end
