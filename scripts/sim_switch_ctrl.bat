@echo off
rem Standalone xsim run of the aud_switch_ctrl unit test. Outputs go to build\sim_switch_ctrl\.
rem Set XILINX_VIVADO to override the default install location.
setlocal
if not defined XILINX_VIVADO set "XILINX_VIVADO=D:\Xilinx\Vivado\2024.1"
set "PATH=%XILINX_VIVADO%\bin;%PATH%"
set "ROOT=%~dp0.."
set "OUT=%ROOT%\build\sim_switch_ctrl"
if not exist "%OUT%" mkdir "%OUT%"
pushd "%OUT%"
call xvlog -sv "%ROOT%\rtl\ctrl\debounce.sv" "%ROOT%\rtl\ctrl\switch_ctrl.sv" "%ROOT%\sim\tb_switch_ctrl.sv" || goto :fail
call xelab --timescale 1ns/1ps tb_switch_ctrl -s tb_switch_ctrl || goto :fail
call xsim tb_switch_ctrl -runall || goto :fail
popd
exit /b 0
:fail
popd
echo SIMULATION FLOW FAILED
exit /b 1
