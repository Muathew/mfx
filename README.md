# MFX: multi-effect guitar pedal on the AUP-ZU3

A guitar effects pedal on the RealDigital **AUP-ZU3** (Zynq UltraScale+ XCZU3EG, 8 GB) with its
TLV320AIC3104 audio codec. The audio is processed in the programmable logic at 48 kHz. Eight
slide switches choose the effects, and the processor prints the current settings on the
serial port.

![Block diagram](docs/img/block_diagram.svg)

## Effects

| Pedal | What it does | Clean-up filters |
|---|---|---|
| **Distortion** | hard clipper with drive x1 / x2 / x4 / x8, clipping at 1/4 full scale | runs at 384 kHz between an 8x polyphase FIR interpolator and decimator (no audible aliasing); 6 Hz DC blocker |
| **Bitcrusher** | bit depth 24 / 8 / 4 / 2 and sample & hold /1 / /4 / /8 / /16 | 6 Hz DC blocker, 19 kHz 2nd-order low-pass |
| Codec input | the AIC3104's ADC high-pass, custom coefficients | 6 Hz |

The order is distortion, then bitcrusher. A pedal that is off is truly bypassed: its samples
pass bit-exact, and its filters are cleared so it starts from silence when switched on.

## Using it on the board

### Connections

| Board | Use |
|---|---|
| Audio codec line input | guitar, or any line-level source |
| Audio codec headphone output | amplifier or headphones |
| USB-UART (the board's serial port, COM3 on the development PC) | status terminal, 115200 baud, 8N1 |
| USB-JTAG | programming from Vitis |

### Run

1. Open the Vitis workspace (`build/mfx_workspace`, platform `mfx_zu3`, app `mfx_audio`) and run
   `mfx_audio` on the hardware. This programs the bitstream, initialises the PS and starts the app.
2. Open a serial terminal (PuTTY: *Serial*, COM3, 115200, 8 data bits, no parity, 1 stop bit, no
   flow control). After the start-up messages the app prints one line per switch change, and repeats
   it every 10 s:

```
I2S RX/TX successful!
Configuring AIC3104 over AXI via polling...
AIC3104 Audio Loopback Path Initialized successfully!

AUDIO CODEC LOOPBACK RUNNING! Pedal settings follow the slide switches:
[SW7..0 = 0000 0000]  Distortion: off           |  Bitcrusher: off
[SW7..0 = 0000 1101]  Distortion: ON  drive x8  |  Bitcrusher: off
```

### Slide switches

A switch that is on reads as 1. A change takes effect once the switches have been still for 10 ms.

| Switches | Function | 00 | 01 | 10 | 11 |
|---|---|---|---|---|---|
| SW0 | Distortion on / off | | | | |
| SW1 | Bitcrusher on / off | | | | |
| SW3 SW2 | Distortion drive | x1 | x2 | x4 | x8 |
| SW5 SW4 | Bitcrusher bit depth | 24 (none) | 8 | 4 | 2 |
| SW7 SW6 | Bitcrusher downsampling | none | /4 (12 kHz) | /8 (6 kHz) | /16 (3 kHz) |

| SW7 … SW0 | Sound |
|---|---|
| `0000 0000` | clean |
| `0000 0001` | light distortion |
| `0000 1101` | maximum distortion |
| `0001 0010` | 8-bit crush |
| `0110 0010` | 4-bit crush, /4 |
| `0110 1011` | distortion x4 into a 4-bit, /4 crush |
| `1111 1111` | everything at maximum |

All 256 settings are listed in [docs/switch_map.md](docs/switch_map.md).

### Known issues

* **Guitar noise is prominent**, especially with distortion: the clipper's gain lifts the pickup
  and cable noise along with the signal. A **noise gate** in front of the distortion is planned
  and not implemented yet.
* Low bit depths turn the small noise around zero into audible steps (hiss with nothing playing).
  The noise gate should help here too.

## Resource usage

XCZU3EG-SFVC784-2, routed design, Vivado 2024.1. Timing met at 100 MHz (WNS +3.99 ns, WHS +0.011 ns).
Estimated on-chip power 2.66 W, almost all of it in the PS.

| Resource | Used | Available | % |
|---|---|---|---|
| LUTs | 3,911 | 70,560 | 5.5 % |
| of which LUTRAM | 128 (+ 89 shift registers) | 28,800 | 0.8 % |
| Flip-flops | 5,933 | 141,120 | 4.2 % |
| DSP48E2 | 8 | 360 | 2.2 % |
| Block RAM | 1 tile (2 x RAMB18, in the I2S IPs) | 216 | 0.5 % |
| MMCM | 1 (codec master clock) | 3 | 33 % |
| I/O pins | 36 | 252 | 14 % |

| Block | LUTs | Flip-flops | DSPs |
|---|---|---|---|
| **Pedal chain** (`rtl/`) | **1,728** | **1,156** | **8** |
| ├ Distortion: interpolator, clipper, decimator, DC blocker | ~910 | ~440 | 4 |
| ├ Bitcrusher: core, DC blocker, low-pass | ~780 | ~670 | 4 |
| └ Switch control | ~35 | ~50 | 0 |
| I2S receiver + transmitter (Xilinx IPs) | 1,005 | 3,365 | 0 |
| AXI interconnect | 637 | 731 | 0 |
| AXI I2C (codec setup) | 386 | 374 | 0 |
| GPIOs (LEDs, codec reset, switch status) | 127 | 236 | 0 |
| Reset blocks | 31 | 71 | 0 |

The per-pedal split is from the previous build's hierarchical report (within a few LUTs of the
current one). The chain is small because each filter reuses one multiplier over time: a sample
arrives about every 1,000 clocks and the busiest block needs about 180.

## How it is built

| Folder | Contents |
|---|---|
| `rtl/` | SystemVerilog: `pkg/` shared definitions and generated coefficients, `dsp/` reusable blocks, `fx/` the two pedals, `ctrl/` switch control, `top/` chain and block-design wrapper. Compile order in `rtl/files.f` |
| `matlab/` | parameters, filter design, coefficient generation and the bit-exact reference model |
| `sim/` | testbenches |
| `scripts/` | block-design update, simulation and Vitis helpers, switch-map generator |
| `sw/app/` | PS application: codec (I2C) and I2S setup, pedal status on the UART |
| `constraints/` | pin constraints (codec, switches) |
| `docs/` | architecture, switch map, block diagram |

Details of every block, the fixed-point formats and the filter responses are in
[docs/dsp_architecture.md](docs/dsp_architecture.md).

### MATLAB is the reference

`matlab/pedal_params.m` holds every design parameter. `gen_coeffs` designs the filters and writes
`rtl/pkg/aud_coeffs_pkg.sv` and `sw/app/aic3104_hpf_coeffs.h`. The model in `matlab/model` is
bit-exact with the RTL, and two scripts run the simulator from MATLAB and compare:

```matlab
cd matlab
gen_coeffs                 % after changing pedal_params.m
ok = run_rtl_check         % all 256 switch settings + long guitar-like signals, bit-exact
ok = run_system_check      % with the real Xilinx I2S IPs at 48 kHz
```

Other benches: `scripts/sim_switch_ctrl.bat`, `scripts/sim_bitcrusher.bat`.

### Hardware build

Tools: Vivado / Vitis 2024.1, MATLAB R2026b (Signal Processing, DSP System, Fixed-Point toolboxes).
The Vivado project and Vitis workspace live in `build/`, which is not tracked.

1. In the Vivado project (block design with the PS, the I2S RX/TX IPs, the codec I2C and reset GPIO;
   `scripts/codec_loopback.tcl` is the original loopback design), run
   `source scripts/add_pedal_chain.tcl`. It adds the RTL from `rtl/files.f`, puts the pedal chain
   between the I2S IPs, sets both IPs to 32-bit slots (48 kHz frames), connects the slide switches and
   adds the status GPIO. Then generate the bitstream and export the XSA.
2. Update the Vitis platform and rebuild the app:
   `vitis -s scripts/vitis_update.py build/mfx_workspace <xsa> sw/app`.
