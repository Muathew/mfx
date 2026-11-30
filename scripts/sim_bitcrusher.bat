@echo off
rem ---------------------------------------------------------------------------
rem Standalone xsim run of the aud_bitcrusher unit testbench (no project, no BD, no wrapper)
rem
rem   scripts\sim_bitcrusher.bat         batch run, prints the result table, writes a waveform db
rem   scripts\sim_bitcrusher.bat gui     opens the xsim GUI with the key signals added
rem
rem Outputs go to build\sim_bitcrusher\ (bitcrusher_out.csv, test_bitcrusher.wdb, logs)
rem Set XILINX_VIVADO to override the default install location.
rem ---------------------------------------------------------------------------
setlocal
if not defined XILINX_VIVADO set "XILINX_VIVADO=D:\Xilinx\Vivado\2024.1"
set "PATH=%XILINX_VIVADO%\bin;%PATH%"

set "ROOT=%~dp0.."
rem xsim reads -tclbatch paths as Tcl, where backslashes are escapes: pass forward slashes
set "ROOT_TCL=%ROOT:\=/%"
set "OUT=%ROOT%\build\sim_bitcrusher"
if not exist "%OUT%" mkdir "%OUT%"
pushd "%OUT%"

call xvlog -sv "%ROOT%\rtl\dsp\bitcrusher.sv" "%ROOT%\sim\bitcrusher_tb.sv" || goto :fail
call xelab -debug typical --timescale 1ns/1ps test_bitcrusher -s test_bitcrusher || goto :fail

if /i "%~1"=="gui" (
    call xsim test_bitcrusher -gui -tclbatch "%ROOT_TCL%/sim/bitcrusher_wave.tcl" || goto :fail
) else (
    call xsim test_bitcrusher -tclbatch "%ROOT_TCL%/sim/bitcrusher_batch.tcl" || goto :fail
)

popd
exit /b 0

:fail
popd
echo SIMULATION FLOW FAILED
exit /b 1
