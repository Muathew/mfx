function P = pedal_params()
%PEDAL_PARAMS  Single source of truth for the pedal's DSP design and fixed-point formats.
%
%   Everything the RTL and the codec setup need is derived from these values by
%   gen_coeffs.m, which writes rtl/pkg/aud_coeffs_pkg.sv and sw/app/aic3104_hpf_coeffs.h.
%   The bit-exact model in matlab/model uses the same values, so changing a number here
%   and re-running gen_coeffs + run_rtl_check keeps RTL, model and codec consistent.

% ---------------- stream ----------------
P.fs      = 48000;          % I2S frame rate (needs C_32BIT_LR = 1 on both I2S IPs)
P.sampleW = 24;             % signed sample in TDATA[27:4]

% ---------------- switches (must match rtl/ctrl/switch_ctrl.sv) ----------------
% SW0 distortion on, SW1 bitcrusher on, SW3:2 drive, SW5:4 depth, SW7:6 downsample
P.sw.depthSel = [0 2 3 4];  % aud_bitcrusher depth_sel code for SW5:4 = 0..3
P.sw.rateSel  = [0 2 3 4];  % aud_bitcrusher rate_sel  code for SW7:6 = 0..3

% ---------------- bitcrusher core (rtl/dsp/bitcrusher.sv) ----------------
P.crush.bits = [24 12 8 4 2];   % by select code 0..4 (5..7 clamp to 4)
P.crush.fact = [1 2 4 8 16];

% ---------------- noise gate (first pedal; BTN0 on/off, BTN1 threshold) ----------------
% Peak envelope E (sample units * 2^envFrac): E = max(|x|*2^envFrac, E - E/2^relShift).
% Opens when E > open threshold, closes after holdMs once E < close threshold (hysteresis),
% gain ramps 0 -> 1 in attackMs and 1 -> 0 in releaseMs. Fully open = bit-exact pass-through.
P.gate.thresholdsDb = [-62 -56 -50 -44];   % open thresholds selectable with BTN1, dBFS
P.gate.defaultSel   = 1;                    % after reset: -56 dBFS
P.gate.hystDb       = 6;                    % close threshold = open - hystDb
P.gate.envFrac      = 8;                    % fractional bits of the envelope
P.gate.relShift     = 8;                    % envelope decay: tau = 2^8 samples = 5.3 ms
P.gate.holdMs       = 50;
P.gate.attackMs     = 1;
P.gate.releaseMs    = 80;
P.gate.gainFrac     = 15;                   % gain 0 .. 2^15 (= 1.0)

% ---------------- distortion: 8x oversampled hard clipper ----------------
P.dist.threshold = 2^21;        % clip level, 1/4 full scale
P.dist.maxDrive  = 3;           % drive = x2^0 .. x2^3

P.os.factor     = 8;            % 48 kHz <-> 384 kHz
P.os.taps       = 128;          % one prototype FIR, used for both interpolation and decimation
P.os.fpass      = 18e3;         % passband edge
P.os.fstop      = 30e3;         % stopband edge: images/aliases above this are rejected
P.os.stopWeight = 10;           % equiripple weight of the stopband
P.os.coefW      = 18;           % signed coefficient width (DSP48 B port)
P.os.frac       = 19;           % fractional bits of the coefficients

% ---------------- output DC blockers: y = x - x[-1] + a*y[-1] ----------------
P.dc.fc = 6;                    % Hz, -3 dB corner
P.dc.F  = 6;                    % extra fractional bits kept in the y state
P.dc.C  = 20;                   % fractional bits of a
P.dc.YW = P.sampleW + P.dc.F + 2;   % state width (|y| <= 2 full scale)

% ---------------- bitcrusher output low-pass: 2nd-order Butterworth, direct form I ----------------
P.lpf.fc    = 19e3;
P.lpf.F     = 4;                % extra fractional bits kept in the y state
P.lpf.C     = 20;               % fractional bits of the coefficients
P.lpf.coefW = 22;               % signed coefficient width (|coef| < 2)
P.lpf.YW    = P.sampleW + P.lpf.F + 2;

% ---------------- codec ADC high-pass (TLV320AIC3104, page 1 regs 65-76) ----------------
% H(z) = (N0 + N1 z^-1) / (32768 - D1 z^-1), 16-bit two's complement coefficients
P.codec.hpf_fc = 6;

% ---------------- tools ----------------
P.vivado = getenv('XILINX_VIVADO');
if isempty(P.vivado)
    P.vivado = 'D:\Xilinx\Vivado\2024.1';
end
end
