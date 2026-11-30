function t = pm_set_sample(tdata, s)
%PM_SET_SAMPLE  Replace TDATA[27:4] with the signed 24-bit sample S (aud_pkg::set_sample).
tdata = double(tdata(:));
old = mod(floor(tdata / 16), 2^24);
t = tdata - old * 16 + mod(s(:), 2^24) * 16;
end
