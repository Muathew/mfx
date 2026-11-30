function [tdataOut, stages] = pm_chain(tdata, tid, sw, P, C)
%PM_CHAIN  Bit-exact model of rtl/top/pedal_chain.sv for one block of AXI4-Stream beats.
%
%   tdata, tid : beats as they enter the chain (TDATA[27:4] = sample, TID[0] = channel)
%   sw         : slide-switch value (0..255), constant for the whole block
%   Every enabled pedal starts from zeroed state, as in the RTL after a pedal is engaged.
%
%   distortion : 8x interpolator -> clipper (drive) -> 8x decimator -> DC blocker
%   bitcrusher : sample & hold + truncation -> DC blocker -> 19 kHz low-pass
%   A pedal that is off passes the beat bit-exact.
%
%   stages (optional) returns per-channel intermediate signals for plotting.
S = pm_decode_switches(sw, P);
s = pm_get_sample(tdata);
ch = bitand(tid(:), 1);
y = s;
stages = struct();
for c = 0:1
    k = find(ch == c);
    x = s(k);
    stages(c + 1).in = x;
    if S.distOn
        u = pm_fir_interp8(x, C);
        v = pm_clipper(u, S.drive, P.dist.threshold);
        x = pm_fir_decim8(v, C);
        x = pm_dc_blocker(x, C.distDc.A, P.dc);
        stages(c + 1).os_clipped = v;
    end
    stages(c + 1).dist = x;
    if S.crushOn
        x = pm_bitcrusher(x, S.depthSel, S.rateSel, P);
        x = pm_dc_blocker(x, C.crushDc.A, P.dc);
        x = pm_biquad(x, C.lpf, P.lpf);
    end
    stages(c + 1).out = x;
    y(k) = x;
end
tdataOut = pm_set_sample(tdata, y);
end
