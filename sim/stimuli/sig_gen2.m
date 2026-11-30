close all; clear; clc;

f_s = 48e3;              % sampling frequency
f_1 = 1e3;               % 1 kHz tone
n   = (0:999).';

x       = 0.9*sin(2*pi*f_1/f_s*n);
x_fixed = fi(x, 1, 24, 23);          % signed, 24-bit, 23 fractional bits

bits  = cellstr(bin(x_fixed));       % 24-char two's complement strings
words = strcat('0000', bits, '0000');% pad to 32 bits: meta + sample + preamble

fid = fopen('input_signal.txt', 'w');
fprintf(fid, '%s\n', words{:});
fclose(fid);