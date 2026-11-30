function s = pm_get_sample(tdata)
%PM_GET_SAMPLE  Signed 24-bit sample from TDATA[27:4] (aud_pkg::get_sample).
v = mod(floor(double(tdata(:)) / 16), 2^24);
s = v - 2^24 * (v >= 2^23);
end
