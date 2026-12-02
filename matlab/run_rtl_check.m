function ok = run_rtl_check(varargin)
%RUN_RTL_CHECK  MATLAB-in-the-loop verification of the pedal chain RTL against the model.
%
%   ok = run_rtl_check                     all 256 switch values + long 'guitar' segments +
%                                          noise-gate segments (every threshold, gate in front of
%                                          the other pedals)
%   ok = run_rtl_check('sw', [0 1 13], 'frames', 32, 'long', false)
%
%   Steps
%     1. checks that rtl/pkg/aud_coeffs_pkg.sv matches what gen_coeffs would write now
%     2. generates stimulus segments (one switch value each) -> build/matlab_check/stim.txt
%     3. compiles rtl/files.f + sim/tb_pedal_vectors.sv and runs it in xsim
%     4. compares every output beat bit-exact with pm_chain (TDATA and TID)
%
%   Options: 'sw' (switch values), 'frames' (stereo frames per value), 'long' (true/false),
%            'seed', 'keep' (keep the work folder).
p = inputParser;
p.addParameter('sw', 0:255);
p.addParameter('frames', 48);
p.addParameter('long', true);
p.addParameter('seed', 1);
p.addParameter('keep', true);
p.addParameter('gate', true);
p.addParameter('gateFrames', 14400);     % 0.3 s per gate segment
p.parse(varargin{:});
o = p.Results;

here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(fullfile(here, 'model'));
P = pedal_params();
C = design_filters(P);
work = fullfile(root, 'build', 'matlab_check');
if ~exist(work, 'dir'), mkdir(work); end

% ---------------- 1. generated package up to date ----------------
tmp = tempname;
gen_coeffs(tmp);
fresh = fileread(fullfile(tmp, 'rtl', 'pkg', 'aud_coeffs_pkg.sv'));
repo  = fileread(fullfile(root, 'rtl', 'pkg', 'aud_coeffs_pkg.sv'));
rmdir(tmp, 's');
if ~strcmp(strrep(fresh, sprintf('\r'), ''), strrep(repo, sprintf('\r'), ''))
    error('rtl/pkg/aud_coeffs_pkg.sv is stale: run gen_coeffs first');
end

% ---------------- 2. stimulus ----------------
rng(o.seed);
% gate = [on sel]
segs = struct('sw', {}, 'gate', {}, 'tdata', {}, 'tid', {});
for v = o.sw(:).'
    [td, id] = gen_stimulus(o.frames, 'mixed', P);
    segs(end + 1) = struct('sw', double(v), 'gate', [0 0], 'tdata', td, 'tid', id); %#ok<AGROW>
end
if o.long
    for v = [0x01 0x0D 0x6B 0x32 0xFF]
        [td, id] = gen_stimulus(2400, 'guitar', P);      % 50 ms
        segs(end + 1) = struct('sw', double(v), 'gate', [0 0], 'tdata', td, 'tid', id); %#ok<AGROW>
    end
end
if o.gate
    % notes decaying into a noise floor, with silences: the gate opens, holds, ramps, closes
    gs = {[1 0], [1 1], [1 2], [1 3], [1 1], [1 1], [1 2]};
    gv = [0x00 0x00 0x00 0x00 0x0D 0xFF 0x6B];
    for k = 1:numel(gs)
        [td, id] = gen_stimulus(o.gateFrames, 'gate', P);
        segs(end + 1) = struct('sw', double(gv(k)), 'gate', gs{k}, 'tdata', td, 'tid', id); %#ok<AGROW>
    end
end
stimFile = fullfile(work, 'stim.txt');
respFile = fullfile(work, 'resp.txt');
fid = fopen(stimFile, 'w');
fprintf(fid, '%d\n', numel(segs));
for k = 1:numel(segs)
    fprintf(fid, '%02x %x %d\n', segs(k).sw, segs(k).gate(1) * 4 + segs(k).gate(2), numel(segs(k).tdata));
    fprintf(fid, '%08x %x\n', [segs(k).tdata.'; segs(k).tid.']);
end
fclose(fid);
fprintf('stimulus: %d segments, %d beats\n', numel(segs), sum(arrayfun(@(s) numel(s.tdata), segs)));

% ---------------- 3. xsim ----------------
files = read_file_list(fullfile(root, 'rtl', 'files.f'), root);
sv = files(endsWith(files, '.sv'));
bin = fullfile(P.vivado, 'bin');
q = @(s) ['"' s '"'];
run_tool(work, sprintf('%s -sv %s %s', q(fullfile(bin, 'xvlog.bat')), ...
         strjoin(cellfun(q, sv, 'UniformOutput', false), ' '), ...
         q(fullfile(root, 'sim', 'tb_pedal_vectors.sv'))), 'xvlog');
run_tool(work, sprintf('%s --timescale 1ns/1ps tb_pedal_vectors -s tb_pedal_vectors', ...
         q(fullfile(bin, 'xelab.bat'))), 'xelab');
t0 = tic;
% stim.txt / resp.txt are the bench's default names, in the run folder
% (the quotes keep xsim.bat from splitting the argument at '=')
run_tool(work, sprintf('%s tb_pedal_vectors -runall -testplusarg "SEED=%d"', ...
         q(fullfile(bin, 'xsim.bat')), o.seed), 'xsim');
fprintf('xsim: %.0f s\n', toc(t0));

% ---------------- 4. compare ----------------
[rseg, rdata, rtid, done] = read_response(respFile);
ok = true;
nBad = 0;
nBeats = 0;
for k = 1:numel(segs)
    sel = rseg == k - 1;
    expd = pm_chain(segs(k).tdata, segs(k).tid, segs(k).sw, P, C, segs(k).gate);
    got = rdata(sel);
    gid = rtid(sel);
    nBeats = nBeats + numel(got);
    if numel(got) ~= numel(expd)
        fprintf('  sw=%08s gate=%s: %d beats out, %d expected\n', dec2bin(segs(k).sw, 8), mat2str(segs(k).gate), numel(got), numel(expd));
        ok = false; nBad = nBad + 1;
        continue;
    end
    bad = find(got ~= expd | gid ~= segs(k).tid);
    if ~isempty(bad)
        ok = false; nBad = nBad + 1;
        i = bad(1);
        fprintf('  sw=%08s gate=%s: %d of %d beats differ, first #%d ch%d: got %08x (%d) expected %08x (%d)\n', ...
                dec2bin(segs(k).sw, 8), mat2str(segs(k).gate), numel(bad), numel(expd), i, segs(k).tid(i), ...
                got(i), pm_get_sample(got(i)), expd(i), pm_get_sample(expd(i)));
    end
end
fprintf('response: %d beats in, %d out, %d protocol errors\n', done(1), done(2), done(3));
if done(3) ~= 0 || done(1) ~= done(2)
    ok = false;
end
fprintf('%d of %d segments bit-exact, %d beats compared\n', numel(segs) - nBad, numel(segs), nBeats);
if ok
    fprintf('RESULT: PASS\n');
else
    fprintf('RESULT: FAIL\n');
end
end

% -----------------------------------------------------------------------------
function files = read_file_list(f, root)
L = strtrim(splitlines(fileread(f)));
L = L(~cellfun(@isempty, L) & ~startsWith(L, '#'));
files = cellfun(@(x) fullfile(root, x), L, 'UniformOutput', false);
end

function run_tool(dir, cmd, name)
[st, out] = system(sprintf('cd /d "%s" && %s', dir, cmd));
if st ~= 0
    disp(out);
    error('%s failed (exit %d)', name, st);
end
errs = regexp(out, '(?m)^(ERROR|FATAL).*$', 'match');
if ~isempty(errs)
    fprintf('%s\n', errs{:});
end
done = regexp(out, '(?m)^DONE.*$', 'match');
if ~isempty(done)
    fprintf('%s: %s\n', name, done{1});
end
end

function [seg, data, tid, done] = read_response(f)
L = splitlines(strtrim(fileread(f)));
last = L{end};
assert(startsWith(last, 'DONE'), 'response file incomplete');
done = sscanf(last(5:end), '%d').';
L = L(1:end - 1);
c = textscan(strjoin(L, newline), '%d %s %s');
seg  = double(c{1});
data = hex2dec(c{2});
tid  = hex2dec(c{3});
end
