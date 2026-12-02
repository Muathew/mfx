# MFX: multi-effect guitar pedal on the AUP-ZU3

A guitar effects pedal on the RealDigital **AUP-ZU3** (Zynq UltraScale+ XCZU3EG, 8 GB) with its
TLV320AIC3104 audio codec. The audio is processed in the programmable logic at 48 kHz. Eight
slide switches and two push buttons control the effects, the processor prints the current
settings on the serial port, and a recording tap captures the dry and processed audio.

![Block diagram](docs/img/block_diagram.svg)

## Effects

| Pedal | What it does | Clean-up filters |
|---|---|---|
| **Noise gate** | mutes the signal below a threshold (-62 / -56 / -50 / -44 dBFS), with 6 dB hysteresis, 50 ms hold, 1 ms open and 80 ms close ramps | none needed: fully open it is bit-exact |
| **Distortion** | hard clipper with drive x1 / x2 / x4 / x8, clipping at 1/4 full scale | runs at 384 kHz between an 8x polyphase FIR interpolator and decimator (no audible aliasing); 6 Hz DC blocker |
| **Bitcrusher** | bit depth 24 / 8 / 4 / 2 and sample & hold /1 / /4 / /8 / /16 | 6 Hz DC blocker, 19 kHz 2nd-order low-pass |
| Codec input | the AIC3104's ADC high-pass, custom coefficients | 6 Hz |

The order is noise gate, distortion, bitcrusher. Gating before the distortion keeps the clipper's
gain from lifting pickup and cable noise. A pedal that is off is truly bypassed: its samples
pass bit-exact, and its filters are cleared so it starts from silence when switched on.

## Using it on the board

### Connections

| Board | Use |
|---|---|
| Audio codec line input | guitar, or any line-level source |
| Audio codec headphone output | amplifier or headphones |
| USB-UART (the board's serial port, COM3 on the development PC) | status terminal, 115200 baud, 8N1 |
| USB-JTAG | programming from Vitis, reading recordings |

### Run

1. Open the Vitis workspace (`build/mfx_workspace`, platform `mfx_zu3`, app `mfx_audio`) and run
   `mfx_audio` on the hardware. This programs the bitstream, initialises the PS and starts the app.
2. Open a serial terminal (PuTTY: *Serial*, COM3, 115200, 8 data bits, no parity, 1 stop bit, no
   flow control). After the start-up messages the app prints one line per switch or button change,
   and repeats it every 10 s:

```
I2S RX/TX successful!
Configuring AIC3104 over AXI via polling...
AIC3104 Audio Loopback Path Initialized successfully!

AUDIO CODEC LOOPBACK RUNNING! Pedal settings follow the switches and buttons:
[SW7..0 = 0000 0000]  Gate: ON -56 dBFS  |  Distortion: off           |  Bitcrusher: off
[SW7..0 = 0000 1101]  Gate: ON -56 dBFS  |  Distortion: ON  drive x8  |  Bitcrusher: off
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

### Push buttons (noise gate)

| Button | Action | After reset |
|---|---|---|
| BTN0 | noise gate on / off | on |
| BTN1 | next gate threshold: -62 → -56 → -50 → -44 → -62 dBFS | -56 dBFS |
| BTN2, BTN3 | not used | |

Pick the lowest threshold that silences the guitar when you are not playing: too high and the
gate cuts the tails of quiet notes.

### Audio samples

Two 24-bit, 48 kHz stereo recordings of the same 5 s take, made with the board's recording tap.
GitHub plays them in the browser: open a file and press play.

| File | Content |
|---|---|
| [`docs/audio/sample_dry.wav`](docs/audio/sample_dry.wav) | what the pedal chain receives: the clean guitar (DI) signal |
| [`docs/audio/sample_wet.wav`](docs/audio/sample_wet.wav) | what the chain sends to the codec, after the gate, distortion and bitcrusher |

The dry file is meant for re-amping through amp sims, impulse responses and other plug-ins. The two
files are sample-accurate: the wet file is the dry file processed, a fraction of a millisecond later.

### Recording tap

The FPGA copies every sample entering and leaving the chain into two FIFOs without ever stalling
the audio (`rtl/capture/`). The app (`sw/app/capture.c`) drains them into DDR (up to 60 s) when a
request is written to a mailbox in DDR, and the recording is then read out over JTAG.
Details in [docs/dsp_architecture.md](docs/dsp_architecture.md).

### Known issues

* The noise gate removes the noise between notes, not under them: while you play, the pickup
  and cable noise is still amplified by the distortion along with the guitar.
* Low bit depths turn small signals into audible steps; with the gate closed there is silence.

## Resource usage

XCZU3EG-SFVC784-2, routed design, Vivado 2024.1. Timing met at 100 MHz (WNS +4.41 ns, WHS +0.011 ns).
Estimated on-chip power 2.67 W, almost all of it in the PS.

| Resource | Used | Available | % |
|---|---|---|---|
| LUTs | 4,517 | 70,560 | 6.4 % |
| of which LUTRAM | 128 (+ 89 shift registers) | 28,800 | 0.8 % |
| Flip-flops | 6,351 | 141,120 | 4.5 % |
| DSP48E2 | 9 | 360 | 2.5 % |
| Block RAM | 7 tiles (6 x RAMB36 capture FIFOs, 2 x RAMB18 in the I2S IPs) | 216 | 3.2 % |
| MMCM | 1 (codec master clock) | 3 | 33 % |
| I/O pins | 40 | 252 | 16 % |

| Block | LUTs | Flip-flops | DSPs | BRAM36 |
|---|---|---|---|---|
| **Pedal chain + capture** (`rtl/`) | **2,299** | **1,501** | **9** | **6** |
| ├ Noise gate | 372 | 195 | 1 | |
| ├ Distortion: interpolator, clipper, decimator, DC blocker | 928 | 437 | 4 | |
| ├ Bitcrusher: core, DC blocker, low-pass | 754 | 667 | 4 | |
| ├ Switch + button control | 78 | 91 | 0 | |
| └ Audio capture (2 FIFOs of 4096 samples, AXI-Lite) | 176 | 111 | 0 | 6 |
| I2S receiver + transmitter (Xilinx IPs) | ~1,000 | ~3,370 | 0 | |
| AXI interconnect, I2C, GPIOs, resets | ~1,200 | ~1,480 | 0 | |

The chain is small because each filter reuses one multiplier over time: a sample arrives about
every 1,000 clocks and the busiest block needs about 180.

## How it is built

| Folder | Contents |
|---|---|
| `rtl/` | SystemVerilog: `pkg/` shared definitions and generated coefficients, `dsp/` reusable blocks, `fx/` the three pedals, `ctrl/` switch and button control, `capture/` audio recording tap, `top/` chain and block-design wrapper. Compile order in `rtl/files.f` |
| `matlab/` | parameters, filter design, coefficient generation and the bit-exact reference model |
| `sim/` | testbenches |
| `scripts/` | block-design update, simulation and Vitis helpers, switch-map generator |
| `sw/app/` | PS application: codec (I2C) and I2S setup, pedal status on the UART, recording to DDR |
| `constraints/` | pin constraints (codec, switches, push buttons) |
| `docs/` | architecture, switch map, block diagram, audio samples |

Details of every block, the fixed-point formats and the filter responses are in
[docs/dsp_architecture.md](docs/dsp_architecture.md).

### MATLAB is the reference

`matlab/pedal_params.m` holds every design parameter. `gen_coeffs` designs the filters and writes
`rtl/pkg/aud_coeffs_pkg.sv`, `sw/app/aic3104_hpf_coeffs.h` and `sw/app/pedal_params.h`. The model in `matlab/model` is
bit-exact with the RTL, and two scripts run the simulator from MATLAB and compare:

```matlab
cd matlab
gen_coeffs                 % after changing pedal_params.m
ok = run_rtl_check         % all 256 switch settings, long guitar-like signals and the noise gate
                           % at every threshold, bit-exact
ok = run_system_check      % with the real Xilinx I2S IPs at 48 kHz
```

Other benches: `scripts/sim_switch_ctrl.bat`, `scripts/sim_bitcrusher.bat`, `scripts/sim_capture.bat`.

### Hardware build

Tools: Vivado / Vitis 2024.1, MATLAB R2026b (Signal Processing, DSP System, Fixed-Point toolboxes).
The Vivado project and Vitis workspace live in `build/`, which is not tracked.

1. In the Vivado project (block design with the PS, the I2S RX/TX IPs, the codec I2C and reset GPIO;
   `scripts/codec_loopback.tcl` is the original loopback design), run
   `source scripts/add_pedal_chain.tcl`. It adds the RTL from `rtl/files.f`, puts the pedal chain
   between the I2S IPs, sets both IPs to 32-bit slots (48 kHz frames), connects the slide switches and
   push buttons, adds the status GPIO and maps the capture registers at 0x8006_0000. Then generate the bitstream and export the XSA.
2. Update the Vitis platform and rebuild the app:
   `vitis -s scripts/vitis_update.py build/mfx_workspace <xsa> sw/app`.
