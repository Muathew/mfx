function v = pm_clipper(u, drive, threshold)
%PM_CLIPPER  Hard clipper with pre-gain 2^DRIVE, model of rtl/dsp/clipper.sv.
v = min(max(u * 2^drive, -threshold), threshold);
end
