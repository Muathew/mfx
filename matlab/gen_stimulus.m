function [tdata, tid] = gen_stimulus(frames, kind, P)
%GEN_STIMULUS  Stereo test signal as I2S-receiver AXI4-Stream beats (L, R interleaved).
%
%   kind = 'mixed'  : per channel a random-level tone + harmonic + noise + DC offset, with a
%                     random level so every drive setting clips differently, and full-scale
%                     peaks now and then (exercises saturation)
%   kind = 'gate'   : hiss + hum floor near the gate thresholds, short plucks and silences
%   kind = 'guitar' : decaying plucked notes with a DC offset (long segments: DC blockers,
%                     IIR state, oversampled clipping on a realistic envelope)
%
%   TDATA metadata and preamble nibbles are random so their pass-through is checked.
%   Uses the global random stream: seed it with rng() before calling.
fs = P.fs;
n = (0:frames - 1).';
x = zeros(frames, 2);
for c = 1:2
    switch kind
        case 'mixed'
            f   = 60 * 2^(5 * rand);                        % 60 Hz .. 1.9 kHz
            lvl = 10^(-2 * rand);                            % 0 .. -40 dBFS
            s = sin(2*pi*f*n/fs + 2*pi*rand) + 0.3 * sin(2*pi*3.01*f*n/fs) ...
                + 0.05 * randn(frames, 1);
            s = lvl * s / 1.35 + 0.05 * (2*rand - 1);
            pk = rand(frames, 1) < 0.01;                     % occasional full-scale spikes
            s(pk) = sign(randn(nnz(pk), 1)) * 1.2;
        case 'guitar'
            s = zeros(frames, 1);
            onset = 1;
            while onset < frames
                f0  = 82.4 * 2^(randi(24) / 12);
                len = frames - onset + 1;
                t   = (0:len - 1).' / fs;
                env = exp(-t / (0.15 + 0.5 * rand));
                note = zeros(len, 1);
                for hN = 1:8
                    note = note + (0.7^hN) * sin(2*pi*hN*f0*t + 2*pi*rand);
                end
                s(onset:end) = s(onset:end) + (0.2 + 0.7 * rand) * env .* note;
                onset = onset + round(fs * (0.05 + 0.15 * rand));
            end
            s = 0.6 * s / max(abs(s)) + 0.03;
        case 'gate'
            % noise floor (hiss + 50 Hz hum) around the gate thresholds, plucks with silences
            floorDb = -72 + 20 * rand;                       % -72 .. -52 dBFS
            t = n / fs;
            s = 10^(floorDb / 20) * (0.7 * randn(frames, 1) / 3 + 0.5 * sin(2*pi*50*t + 2*pi*rand));
            onset = round(fs * (0.02 + 0.03 * rand));
            while onset < frames
                f0  = 82.4 * 2^(randi(24) / 12);
                len = min(round(fs * (0.04 + 0.08 * rand)), frames - onset + 1);
                tt  = (0:len - 1).' / fs;
                note = (0.05 + 0.5 * rand) * exp(-tt / (0.01 + 0.02 * rand)) .* sin(2*pi*f0*tt);
                s(onset:onset + len - 1) = s(onset:onset + len - 1) + note;
                onset = onset + len + round(fs * (0.10 + 0.20 * rand));   % silence after it
            end
        otherwise
            error('unknown stimulus kind %s', kind);
    end
    x(:, c) = s;
end
smp = round(x * 2^23);
smp = min(max(smp, -2^23), 2^23 - 1);

% interleave L, R
smp = reshape(smp.', [], 1);
tid = repmat([0; 1], frames, 1);
meta = randi([0 15], 2 * frames, 1);
pre  = randi([0 15], 2 * frames, 1);
tdata = meta * 2^28 + mod(smp, 2^24) * 16 + pre;
end
