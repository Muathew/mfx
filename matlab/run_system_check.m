function ok = run_system_check(runs)
%RUN_SYSTEM_CHECK  System simulation with the real Xilinx I2S IPs, checked by the MATLAB model.
%
%   ok = run_system_check                    default set of runs (below)
%   ok = run_system_check({[2 0x6B]})        list of [mode switches] pairs
%
%   Runs scripts/sim_system.tcl in Vivado batch mode. Per run the bench (sim/i2s_sys_tb.sv)
%   checks ADC -> RX and TX -> DAC itself; this function adds the middle part:
%   the beats the chain sent to the transmitter must equal pm_chain(beats from the receiver).
%     mode 0 : RX -> TX direct             expected PASS
%     mode 1 : chain with TID forced to 0  expected FAIL (negative control)
%     mode 2 : chain                       expected PASS
if nargin < 1
    runs = {[0 0x00], [1 0x01], [2 0x00], [2 0x01], [2 0x0D], [2 0x12], [2 0x6B], [2 0xFF]};
end
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'model'));
P = pedal_params();
C = design_filters(P);
out = fullfile(root, 'build', 'sim_system', 'out');

% ---------------- project + xsim scripts (Vivado batch) ----------------
bin = fullfile(P.vivado, 'bin');
t0 = tic;
[st, log] = system(sprintf('cd /d "%s" && "%s" -mode batch -nojournal -nolog -source scripts/sim_system.tcl', ...
                           root, fullfile(bin, 'vivado.bat')));
if ~exist(fullfile(root, 'build', 'sim_system'), 'dir'), mkdir(fullfile(root, 'build', 'sim_system')); end
fid = fopen(fullfile(root, 'build', 'sim_system', 'vivado_batch.log'), 'w');
fprintf(fid, '%s', log);
fclose(fid);
simDir = regexp(log, '(?m)^=== sim_system: SIM_DIR (\S+)', 'tokens', 'once');   % not the echoed source
if st ~= 0 || isempty(simDir)
    error('sim_system.tcl failed, see build/sim_system/vivado_batch.log');
end
simDir = strrep(simDir{1}, '/', '\');   % cmd: scripts are not found under a forward-slash cd
fprintf('Vivado project/scripts: %.0f s\n', toc(t0));

% ---------------- compile once, then elaborate + simulate per run ----------------
% PATH via setenv: expanding MATLAB's long PATH inside the command line overflows cmd's limit
oldPath = getenv('PATH');
cleanup = onCleanup(@() setenv('PATH', oldPath));
setenv('PATH', [bin ';' oldPath]);
env = sprintf('cd /d "%s"', simDir);
[st, o1] = system(sprintf('%s && call .\\compile.bat', env));   % .\ : current dir is not searched here
assert(st == 0, 'compile.bat failed:\n%s', o1);
elab = fileread(fullfile(simDir, 'elaborate.bat'));
libs = strjoin(regexp(elab, '-L \S+', 'match'), ' ');

ok = true;
for i = 1:numel(runs)
    mode = runs{i}(1);
    sw   = double(runs{i}(2));
    tag  = sprintf('%d_%02X', mode, sw);
    dir  = fullfile(out, tag);
    if ~exist(dir, 'dir'), mkdir(dir); end
    t0 = tic;
    [st, o2] = system(sprintf(['%s && xelab --incr --debug off --relax -generic_top "MODE=%d" ' ...
                               '-generic_top "SWITCHES=%d" %s --snapshot sys_%s xil_defaultlib.i2s_sys_tb ' ...
                               'xil_defaultlib.glbl'], env, mode, sw, libs, tag));
    assert(st == 0, 'xelab failed:\n%s', o2);
    [~, simlog] = system(sprintf('%s && xsim sys_%s -runall', env, tag));
    for f = {'rx_beats.txt', 'tx_beats.txt'}
        copyfile(fullfile(simDir, f{1}), fullfile(dir, f{1}));
    end
    fid = fopen(fullfile(dir, 'simulate.log'), 'w'); fprintf(fid, '%s', simlog); fclose(fid);
    fprintf('\n--- mode %d, switches %s (%.0f s)\n', mode, dec2bin(sw, 8), toc(t0));
    lines = regexp(simlog, '(?m)^(MODE=|AXIS beats|A\.|B\.|RESULT).*$', 'match', 'dotexceptnewline');
    lines = strtrim(lines);
    fprintf('    %s\n', lines{:});
    benchPass = contains(simlog, 'RESULT: PASS');

    chainPass = true;
    if mode == 2
        [rd, rid] = read_beats(fullfile(dir, 'rx_beats.txt'));
        [td, tid] = read_beats(fullfile(dir, 'tx_beats.txt'));
        expd = pm_chain(rd, rid, sw, P, C, [1 P.gate.defaultSel]);   % gate is on after reset
        n = numel(td);
        chainPass = n > 100 && all(td == expd(1:n)) && all(tid == rid(1:n));
        fprintf('    C. RX -> TX vs MATLAB model: %d beats, %d differ\n', n, ...
                nnz(td ~= expd(1:n) | tid ~= rid(1:n)));
    end

    pass = benchPass && chainPass;
    expectPass = mode ~= 1;
    verdict = 'as expected';
    if pass ~= expectPass
        verdict = 'UNEXPECTED';
        ok = false;
    end
    fprintf('    => %s (%s)\n', ternary(pass, 'PASS', 'FAIL'), verdict);
end
fprintf('\nsystem check: %s\n', ternary(ok, 'PASS', 'FAIL'));
end

function [d, id] = read_beats(f)
c = textscan(read_text(f), '%s %s');
d  = hex2dec(c{1});
id = hex2dec(c{2});
end

function t = read_text(f)
if exist(f, 'file')
    t = fileread(f);
else
    t = '';
end
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end
