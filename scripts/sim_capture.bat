@echo off
rem Standalone xsim run of the aud_capture unit test. Outputs go to build\sim_capture\.
rem Set XILINX_VIVADO to override the default install location.
setlocal
if not defined XILINX_VIVADO set "XILINX_VIVADO=D:\Xilinx\Vivado\2024.1"
set "PATH=%XILINX_VIVADO%\bin;%PATH%"
set "ROOT=%~dp0.."
set "OUT=%ROOT%\build\sim_capture"
if not exist "%OUT%" mkdir "%OUT%"
pushd "%OUT%"
call xvlog -sv "%ROOT%\rtl\capture\fifo_fwft.sv" "%ROOT%\rtl\capture\capture.sv" "%ROOT%\sim\tb_capture.sv" || goto :fail
call xelab --timescale 1ns/1ps tb_capture -s tb_capture || goto :fail
call xsim tb_capture -runall || goto :fail
popd
exit /b 0
:fail
popd
echo SIMULATION FLOW FAILED
exit /b 1
