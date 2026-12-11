# Prebuilt image

`b210_k7.bin`: built from this repository with Vivado 2025.2
(`cd fpga && make`), xc7k325tffg676-2, timing met (WNS +0.126 ns, WHS
+0.035 ns) including the USB (FX3) interface against the FX3 datasheet and,
new, the AD9361 data port. Verify the download against `SHA256SUMS`
(`sha256sum -c SHA256SUMS`).

| | |
|---|---|
| GNSS/PPS telemetry | v1.8 (`docs/registers.md`) |
| ADC monitor | v1.0 |
| UHD compat | 16.0 (stock UHD sees a B210) |
| Utilization | 32.5k LUTs (15.9%), 89.5 BRAM tiles (20%), 232 DSP (28%) |

## Changes in this release

- **2-channel (MIMO) channel order fixed.** With two RX or two TX channels
  the channels were swapped: each channel's gain and antenna acted on the
  other channel's samples, and TX channel 0 came out of channel 1's port.
  Channel 0 is now channel 0, as UHD and the Ettus design expect. Measured
  with one 2-channel streamer at 7.68 MS/s: channel 0's gain 10 → 40 moves
  stream 0 from −39.4 to −7.8 dBFS (the old image moved stream 1); two TX
  tones each come out of their own port.
- **AD9361 data port timed.** The RX data was sampled 5.3 ns after the
  clock edge, inside the AD9361's 4.5–5.7 ns output transition (it worked on
  the test board, with no margin). The input registers now run on a regional
  clock of the data clock pin and sample 2.1 ns after the edge; RX input
  delays, TX output delays and clock jitter are constrained, so every build is
  checked: RX setup +2.0 ns / hold +1.96 ns, TX setup +1.5 ns / hold +4.2 ns.
  Same samples and latency as before (simulated against the previous design:
  0 mismatches).
- **Clock mux constrained.** The 1-channel and 2-channel radio clocks behind
  the clock mux are declared exclusive; Vivado 2025.2 otherwise timed paths
  between them (over 100000 false hold violations, routing that never
  converged).
- PPS synchronizer flip-flops marked `ASYNC_REG`; the build script runs with
  Vivado 2025.2.
- `tools/adc_status`: with two channels the columns follow the corrected
  channel order (with this image the old mapping showed each channel's ADC
  level under the other channel).

Tested on hardware (one board, Linux, UHD 4.8): image loads, register
self-tests, 20/20 UHD opens, GPS detected by UHD; 1-channel RX 20 s at
7.68 MS/s with 0 overflows and the same stations at the same offsets as the
previous image; 2-channel RX and TX channel order as above. Streaming, 10 s
each, 0 drops, overruns, sequence errors or underflows: RX at 30.72, 40, 56
and 61.44 MS/s and 2 × 15.36 / 2 × 30.72 MS/s; TX and full duplex at 15.36,
30.72 and 61.44 MS/s and 2 × 15.36 / 2 × 30.72 MS/s (full duplex up to
30.72 MS/s, 2 × 15.36 MS/s). Transmit tests (`tools/tx_test.py`, cabled
loopback at 433.92 MHz) the same as the previous image within 0.9 dB,
CORDIC saturation included. Wideband profiles 43–53 dB stop band, passband
within 0.11 dB of the design; droop compensation within 0.23 dB of its
design; ADC monitor peak and clipping as expected. The GPS/PPS logic is
unchanged (`ASYNC_REG` only); the real-sky GPS timing figures in the
top-level `README.md` are from the previous release.

## Changes in the previous release

- **Transmit: no more wrap-around at full scale.** The TX frequency shifter
  (CORDIC) wrapped to the opposite sign when I and Q were both near full scale
  (full-scale QPSK/QAM with any digital tuning offset): the carrier collapsed
  by up to 17 dB with products up to +16 dBc. It now saturates; measured over
  the air the carrier holds and products stay at −19 to −22 dBc even when
  driven past full scale.
- **Wideband filter profiles** at decimation 1 (56–61.44 MS/s, where the
  AD9361 leaves the band edges open): three 33-tap profiles with 45–61 dB stop
  bands, selected with telemetry CTRL[7:6]. Off by default (no change unless
  you turn one on).
- **Transmit measured over the air** at low power: LO leakage −37 dBc, image
  −47 dBc, third-order products below −49 dBc, linear gain.
- New tools: `tools/tx_test.py` (transmit checks, transmits) and
  `tools/wb_test.py` (wideband profiles).

Release before that: USB interface timing fix, CIC droop compensation, TX
streaming tested.

Previous release tested on hardware (one board, Linux, UHD 4.9): 20/20 UHD opens, GPS detection
and telemetry, RX streaming up to 61.44 MS/s and 2 × 30.72 MS/s with zero
drops, TX / full duplex with no lost packets, droop compensation within
0.11 dB of its design, wideband profiles, transmit tests above. See the
limitations in the top-level `README.md`.

Load it with `--args "type=b200,fpga=/path/to/b210_k7.bin"` or a `uhd.conf`
entry (`docs/user-guide.md`). Nothing is written to the board.
