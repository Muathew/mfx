close all;
clear all;
clc;

f_max = 2.4e4; %%Nyquist maximum frequency
omega_max = 2*pi*f_max;

f_s = f_max * 2; %%Sampling frequency
f_1 = 1e3; %1kHz signal
omega_1 = 2*pi*f_1;

%%Input signal configuration and filtering
t = [1:1000];
x = sin(t*omega_1/f_s) 
x_fixed = fi(x, 1, 24); %%floating point to fixed point conversion

%%Input signal export
binary_x_fixed=strsplit(bin(x_fixed));
writecell(reshape(binary_x_fixed,1000,[]),'input_signal.txt');