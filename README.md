# B210_XC7K325T_Improvements

An open replacement FPGA image for the **USRP B210-compatible clones built on
a Xilinx Kintex-7 XC7K325T + AD9361**. These boards enumerate as an Ettus B210
and run the Ettus B200 FPGA design ported from Spartan-6, which leaves most of
the much larger FPGA unused. This image keeps full compatibility with **stock
UHD** and adds a working GPS, PPS fixes, monitoring, and a cleaner, more
robust FPGA design: a USB interface that is timing-constrained to the
FX3 datasheet instead of working by luck, a flat receive passband, optional
wideband filter profiles, and a transmit chain that no longer wraps at full
scale.

Free and open: FPGA code is LGPL-3.0-or-later (Ettus headers intact), host
tools are GPL-3.0.

**Nothing is flashed.** UHD loads the FPGA image over USB every time it opens
the board (`--args "type=b200,fpga=/path/to/image.bin"`). Trying this image
cannot brick a board; unplugging it or loading another image undoes it.

## What you get

| | Vendor image | This image |
|---|---|---|
| On-board GPS seen by UHD | No ("No GPSDO found") | **Yes**: stock UHD detects a generic NMEA GPS |
| GPS sensors (`gps_locked`, `gps_time`, GGA/RMC) | None | **Available in any UHD application** |
| `time_source=gpsdo` | Rejected | **Works**: device time = GPS time, PPS-aligned |
| GPS PPS vs SMA PPS | Merged into one signal for all time sources; **two edges per second** when both are connected | **Separate**: `gpsdo` = on-board GPS, `external` = SMA, never mixed |
| Internal PPS | Spurious extra edge 250 ms after each real one | Fixed |
| `clock_source=gpsdo` | Rejected | Accepted and safe: oscillator free-runs instead of being pulled ~14 ppm off |
| PPS / GPS / oscillator monitoring | None | PPS health, missed pulses, oscillator error vs GPS (0.01 ppm/s), PPS offset between sources, GPS UART diagnostics |
| ADC overload monitoring | None | Peak level, clip counts and sticky flags per channel |
| FPGA resources | ~56k LUTs, of which ~28k used as RAM by simulation-model FIFOs | ~31k LUTs; proper block-RAM clock-domain-crossing FIFOs with Vivado-checked constraints; much more timing margin |
| DDC halfband outputs | Truncate and can wrap on overflow | Rounded and saturating |
| RX passband (CIC droop) | Rolls off by up to 9.7 dB at 0.4 × the sample rate (odd decimations), 2.3 dB (even) | **Compensated** automatically at every decimation (13-tap FIR, design flatness 0.03 dB); can be turned off |
| Wideband band edges (decimation 1, 56–61.44 MS/s) | Unfiltered: the AD9361 leaves the outer ~15% of the band open to whatever folds in from beyond Nyquist | Optional 33-tap filter profiles, 45–61 dB stop band (off by default) |
| TX frequency shifter (CORDIC) at full scale | **Wraps around** when I and Q are both near full scale (e.g. full-scale QPSK): carrier collapses, products up to +16 dBc | Saturates: carrier holds, products ≤ −19 dBc even when driven past full scale |
| USB interface (FX3 ↔ FPGA) timing | **Not constrained**: each build works or fails at random depending on placement; data sampled mid-transition | Registers in the I/O cells, clock phase centred, constrained to the FX3 datasheet: every build meets worst case or the build stops |
| 2-channel (MIMO) channel order | **Swapped**: with two RX or two TX channels, each channel's settings act on the other channel's samples, and TX channel 0 comes out of channel 1's port | Fixed: channel 0 is channel 0 (the order UHD and the Ettus design use) |
| AD9361 data port (ADC/DAC samples) timing | **Not constrained**: RX data was sampled 5.3 ns after the clock edge, inside the AD9361's 4.5–5.7 ns output transition | Constrained (input/output delays, jitter): RX sampled 2.1 ns after the edge, ≥ 1.96 ns hold and 2.0 ns setup margin |

Everything works with stock UHD (no UHD fork, no patched drivers) and stock
applications such as SDR++ and GNU Radio. The added monitoring is read through
UHD's standard user-register interface (`enable_user_regs`) with the small
command-line tools in `tools/`.

## Measured on hardware

This release was measured again on one board (Linux, UHD 4.8) with the
repository's tools: everything below except the GPS timing, PPS and oscillator
items. Those come from the previous release (Linux, UHD 4.9, real-sky GPS
antenna): the GPS/PPS logic is unchanged in this release (only an `ASYNC_REG`
attribute on the PPS synchronizer), and stock UHD detects the GPS with this
image.

- **RX streaming**: 0 dropped samples, overruns or sequence errors in 10 s
  runs at 30.72, 40, 56 and 61.44 MS/s (1 channel) and 2 × 15.36 / 2 × 30.72
  MS/s, full 16-bit samples, with `num_recv_frames=128,recv_frame_size=16360`.
  (The vendor image gives the same throughput; this image does not change it.)
- **TX streaming**: 0 sequence errors, underflows or overflows in 10 s TX and
  full-duplex runs at 15.36, 30.72 and 61.44 MS/s (1 channel) and 2 × 15.36 /
  2 × 30.72 MS/s (`tools/gpif_stress.py`, zero-valued samples at minimum gain).
- **Transmit** (`tools/tx_test.py`, −6 dBFS tone, TX gain 50 dB, gain steps
  exactly 10 dB per 10 dB). This release, channel 0 TX/RX cabled to channel 0
  RX2, tone at 433.92 MHz: LO leakage −44 dBc, image −57 dBc, third-order
  products −68 dBc or lower; the previous image on the same setup gave the
  same figures within 0.9 dB. Previous release over the air (channel 0 TX to
  channel 1 RX, 915 MHz ISM band, low power): LO leakage −37 dBc, image
  −47 dBc, third-order products below −49 dBc (the measurement floor).
  Full-scale I = Q through the CORDIC: carrier holds (it collapsed by 17 dB
  with the stock design), products −19 to −22 dBc instead of +6 to +16 dBc.
- **Wideband profiles** (decimation 1): 43–53 dB measured stop band (limited by
  the measurement), passband within 0.07–0.11 dB of the design.
- **USB reliability**: 20 of 20 UHD opens in a row, each running UHD's full
  initialization (USB interface and codec reset, register self-tests).
- **Passband**: at decimation 15 the passband ripple drops from 9.7 dB to
  0.9 dB (the rest is the analog front end); the compensator's measured
  effect matches its design model within 0.07–0.23 dB at every decimation
  tested (`tools/droop_test.py`).
- **GPS**: detected by stock UHD on every open after the first one following a
  power-up; `gps_time` matches the host clock to the second; after
  `set_time_next_pps`, device time follows GPS with every PPS edge 1 s apart.
- **PPS health**: unplugging the GPS antenna marks the PPS invalid within ~1 s
  and counts each missing pulse; it recovers ~2 s after the pulses return.
- **PPS isolation**: with a second GPSDO's PPS on the SMA, `gpsdo` and
  `external` each see only their own source, one edge per second.
- **Oscillator**: free-running error −0.66 ppm on the test board, measured in
  the FPGA against GPS. With an external GPSDO's 10 MHz on 10M IN and
  `clock_source=external`, the error is −0.001 ppm.
- **ADC monitor**: peak tracks RX gain as expected (−20.9 dBFS at 20 dB on
  the antenna channel, the channel without antenna at its noise floor);
  clipping is counted and flagged from 40 dB.
- **2-channel order** (UHD 4.8, one 2-channel streamer, 7.68 MS/s): raising
  channel 0's RX gain 10 → 40 moves stream 0 (−39.4 → −7.8 dBFS) and leaves
  stream 1; channel 1's gain moves stream 1. With two TX channels each tone
  comes out of its own channel's port (72.4 dB above the floor on the cabled
  port, as with channel 0 alone). The previous image crossed both.
- **RX capture**: same samples and latency as the previous image in a
  simulation of the data port (0 mismatches over 2000 SISO and 2000 MIMO
  samples, 12000 TX pin checks); on air the same stations at the same signed
  offsets (no I/Q swap); 20 s at 7.68 MS/s with 0 overflows.

Details: `docs/technical-notes.md`.

## Limitations (please read)

- **Tested on one board.** Other boards of the same clone family are very
  likely identical, but only one has been tested. If a board's GPS is wired
  differently, the GPS auto-configuration does nothing and the board behaves
  like it has no GPS; it never drives a GPS pin it hasn't verified is safe.
- **Transmit: tested relative, not calibrated.** Streaming, spectral purity
  and gain linearity were measured over the air at low power (see above);
  absolute output power and EVM have not been measured.
- **Full duplex: keep the TX and RX LOs several MHz apart (or equal).** With
  the two LOs within ~2 MHz of each other the AD9361's synthesizers interact
  and the receiver shows strong spurs that are not on the air. This is the
  chip, not the FPGA image.
- **The oscillator is not GPS-disciplined.** `clock_source=gpsdo` gives GPS
  *time* but the 40 MHz oscillator free-runs (about −0.7 ppm on the test
  board: ~700 Hz error at 1 GHz). For frequency accuracy, feed a GPSDO's
  10 MHz into 10M IN and use `clock_source=external`, or correct in software
  using the measured error. True on-board disciplining needs a hardware change
  on these boards (a missing resistor) and is not part of this release.
- **First open after power-up**: UHD's GPS check can run before the FPGA has
  configured the GPS module, so the first open may say "No GPSDO found".
  Open again (or keep the app open): later opens detect it.
- **GPS needs sky view and ~5 minutes after power-up** to get a fix: the
  module has no backup battery on these boards, so every power-up is a cold
  start.
- **One process at a time.** As with any UHD device, only the application
  that has the board open can read GPS sensors and telemetry.
- `gps_servo` is listed by UHD but always errors (it only exists on Ettus's
  own GPSDO module). `ref_locked` can read "locked" even with
  `clock_source=internal`; don't rely on it in that mode.
- **Platforms**: verified on Linux. macOS streaming was verified with the
  vendor image; this image's GPS features on macOS and anything on Windows
  are not yet tested.
- **Building it yourself** needs a Vivado licence that covers the XC7K325T
  (the free Vivado edition does not). Built with Vivado 2024.1 and 2025.2.
  See `docs/building.md`.
- **GPS timing not re-measured with this release.** The GPS timing, PPS and
  oscillator figures above are from the previous release with a real-sky GPS
  antenna; this release leaves that logic unchanged and was checked only for
  GPS detection.
- Receive DSP: the droop compensator adds a fixed delay of 6 output samples
  (also when it is turned off, so timing doesn't change when you toggle it).
  Between 0.4 and 0.5 × the sample rate, outside the flat passband, its gain
  rises (up to about 4×) to offset the CIC, so signals right at the band edge
  are attenuated less than with the stock design; the output saturates rather
  than wraps.

## Quick start

1. Get the image: `release/b210_k7.bin` (check it against `release/SHA256SUMS`),
   or build it yourself (`docs/building.md`).
2. Check the board and image:
   ```bash
   uhd_usrp_probe --args "type=b200,fpga=/path/to/b210_k7.bin"
   ```
   Expect "Found a generic NMEA GPS device" (open twice after a power-up) and
   clock sources `internal, external, gpsdo`.
3. Make it the default for your board so every UHD application uses it
   (`~/.config/uhd.conf`, matched by serial so other USRPs keep their images):
   ```ini
   [serial=YOURSERIAL]
   fpga=/path/to/b210_k7.bin
   num_recv_frames=128
   recv_frame_size=16360
   ```
4. Build the tools and look at the GPS and PPS:
   ```bash
   make -C tools
   tools/gnss_status --seconds 30
   ```

Full instructions: `docs/user-guide.md`. Register map: `docs/registers.md`.

## Repository

| Path | Contents |
|---|---|
| `fpga/top/b200/` | Board top level (7-series port of the Ettus `b200`), pin constraints, new blocks (GPS, PPS, monitors) |
| `fpga/lib/` | The Ettus USRP FPGA library files this design uses |
| `fpga/ip/` | Vivado clock IP (`.xci`) |
| `fpga/scripts/` | Non-project Vivado build (`build.tcl`, `sources.tcl`) |
| `fpga/sim/` | Icarus Verilog testbenches, full-design elaboration check, Vivado xsim test of the FIFOs |
| `sw/dsp_models/` | Python reference models used for bit-exact tests |
| `tools/` | `gnss_status`, `pps_probe`, `adc_status`, `baseline.sh`, `gpif_stress.py`, `droop_test.py`, `wb_test.py`, `tx_test.py` (stock UHD) |
| `docs/` | User guide, register map, build instructions, technical notes |
| `release/` | Prebuilt image, checksum and release notes |

## Principles

- Stock UHD wherever possible; host-side changes kept small and upstreamable.
- All work original. FPGA code stays LGPL-3.0-or-later with the Ettus
  copyright headers intact; host code is GPL-3.0.
- Measure first: every change in this image was verified in simulation and on
  hardware, and the limitations above are what has *not* been verified yet.

Not affiliated with Ettus Research, National Instruments, AMD/Xilinx, Analog
Devices or u-blox. USRP is a trademark of National Instruments. Provided as
is, without warranty.
