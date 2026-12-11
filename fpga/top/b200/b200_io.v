//
// Copyright 2015 Ettus Research, A National Instruments Company
// SPDX-License-Identifier: LGPL-3.0
//
// Description: E31X IO for CMOS interface
//

module b200_io (
  input areset,
  input mimo,
  // Baseband sample interface
  output radio_clk,
  output radio_rst,
  output reg [11:0] rx_i0,
  output reg [11:0] rx_q0,
  output reg [11:0] rx_i1,
  output reg [11:0] rx_q1,
  output reg rx_stb,
  input [11:0] tx_i0,
  input [11:0] tx_q0,
  input [11:0] tx_i1,
  input [11:0] tx_q1,
  output reg tx_stb,
  // AD9361 interface
  input rx_clk,
  input rx_frame,
  input [11:0] rx_data,
  output tx_clk,
  output tx_frame,
  output [11:0] tx_data
);

  // Synchronize asynchronous reset and MIMO
  synchronizer #(.STAGES(3), .INITIAL_VAL(1'b1)) sychronizer_radio_rst (
    .clk(radio_clk), .rst(areset), .in(1'b0), .out(radio_rst));

  wire mimo_sync;
  synchronizer synchronizer_mimo (.clk(radio_clk), .rst(radio_rst), .in(mimo), .out(mimo_sync));

  /****************************************************************************
  ** RX Capture Interface
  ****************************************************************************/
  wire rx_clk_bufr; // Capture clock
  wire rx_clk_mimo_bufr;
  
  BUFG bufr_rx_clk (.I(rx_clk), .O(rx_clk_bufr));
  
  BUFR #(
   .BUFR_DIVIDE("2"),   // Values: "BYPASS, 1, 2, 3, 4, 5, 6, 7, 8"
   .SIM_DEVICE("7SERIES")  // Must be set to "7SERIES"
  )
  BUFR_inst (
    .O(rx_clk_mimo_bufr),    
    .CE(1'b1),   
    .CLR(areset), 
    .I(rx_clk)     
  );

  BUFGMUX #(
    )
    BUFGMUX_inst (
       .O(radio_clk),   
       .I0(rx_clk_bufr), 
       .I1(rx_clk_mimo_bufr), 
       .S(mimo_sync)    
    );


  // The IDDRs are clocked by a regional I/O clock, as Ettus' B200 clocks them by BUFIO2. An IDDR samples on both
  // edges, so only the clock's arrival time decides where it samples. Through the BUFG the clock reached the IDDRs
  // 5.3 ns after the DATA_CLK pin edge (slow corner, timing report), inside the data transition that the AD9361
  // makes 4.5..5.7 ns after the edge (UHD's 0xF data delay; b210.xdc, AD9361 data port); the BUFR of the same pin
  // reaches them 2.1 ns after the edge, inside the valid window (setup and hold slack about 2 ns each).
  wire rx_clk_io;
  BUFR #(
   .BUFR_DIVIDE("BYPASS"),
   .SIM_DEVICE("7SERIES")
  )
  bufr_rx_io (
    .O(rx_clk_io),
    .CE(1'b1),
    .CLR(1'b0),
    .I(rx_clk)
  );

  wire [11:0] rx_i, rx_q;
  genvar n;
  generate
    for (n = 0; n < 12; n = n + 1) begin
      IDDR #(.DDR_CLK_EDGE("SAME_EDGE")) iddr (
        .C(rx_clk_io), .CE(1'b1), .R(1'b0), .S(1'b0),
        .D(rx_data[n]), .Q1(rx_q[n]), .Q2(rx_i[n]));
    end
  endgenerate

  wire rx_frame_rising, rx_frame_falling;
  IDDR #(.DDR_CLK_EDGE("SAME_EDGE")) iddr_frame (
    .C(rx_clk_io), .CE(1'b1), .R(1'b0), .S(1'b0),
    .D(rx_frame), .Q1(rx_frame_rising), .Q2(rx_frame_falling));

  // Into the BUFG clock on its falling edge, as Ettus' B200 takes the IDDR outputs on the negedge of siso_clk:
  // the BUFG clock arrives about 3 ns after the BUFR clock, so its rising edge would sample the IDDR outputs
  // just after they change, with little hold margin; the falling edge comes half a cycle later, leaving margin
  // on both sides. The samples taken and the latency to radio_clk are the same as before.
  reg [11:0] rx_i_g, rx_q_g;
  reg rx_frame_rising_g;
  always @(negedge rx_clk_bufr) begin
    rx_i_g            <= rx_i;
    rx_q_g            <= rx_q;
    rx_frame_rising_g <= rx_frame_rising;
  end

  reg [11:0] rx_i0_p, rx_q0_p, rx_i1_p, rx_q1_p;
  reg rx_stb_p;
  always @(posedge rx_clk_bufr or posedge radio_rst) begin
    if (radio_rst) begin
      rx_stb_p <= 1'b0;
    end else begin
      if (mimo_sync) begin
        // The AD9361 sends FE1 then FE2 in each frame. UHD maps channel 0 to FE2 on a B210
        // (b200_impl.cpp, frontend mapping), so FE2 goes to channel 0, as in Ettus' b200_io.v.
        if (rx_frame_rising_g) begin
          rx_i1_p <= rx_i_g;
          rx_q1_p <= rx_q_g;
        end else begin
          rx_i0_p <= rx_i_g;
          rx_q0_p <= rx_q_g;
        end
        rx_stb_p  <= ~rx_frame_rising_g;
      end else begin
        rx_i0_p   <= rx_i_g;
        rx_q0_p   <= rx_q_g;
        rx_i1_p   <= rx_i_g;
        rx_q1_p   <= rx_q_g;
        rx_stb_p  <= 1'b1;
      end
    end
  end

  // Outputs change on the falling edge, half a cycle from every radio_clk rising edge: in MIMO, radio_clk
  // (DATA_CLK / 2 through the BUFR and the BUFGMUX) rises together with this clock, plus the skew between the two
  // paths, so data changing on the same edge had no hold margin. Ettus' B200 gives the radio its negedge copy in
  // MIMO for the same reason. No reset here: rx_stb_p is reset, and a radio_clk reset into a falling-edge register
  // would only halve its recovery time.
  always @(negedge rx_clk_bufr) begin
    rx_i0  <= rx_i0_p;
    rx_q0  <= rx_q0_p;
    rx_i1  <= rx_i1_p;
    rx_q1  <= rx_q1_p;
    rx_stb <= rx_stb_p;
  end

  /****************************************************************************
  ** TX Output Interface
  ****************************************************************************/
  reg [11:0] tx_i, tx_q;
  reg tx_frame_int = 1'b1;
  generate
    for (n = 0; n < 12; n = n + 1) begin
      ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) oddr (
        .C(rx_clk_bufr), .CE(1'b1), .R(1'b0), .S(1'b0),
        .D1(tx_i[n]), .D2(tx_q[n]), .Q(tx_data[n]));
    end
  endgenerate

  ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) oddr_frame (
    .C(rx_clk_bufr), .CE(1'b1), .R(1'b0), .S(1'b0),
    // In SISO mode, TX frame is asserted only on the falling edge
    .D1(tx_frame_int), .D2(tx_frame_int & mimo_sync), .Q(tx_frame));

  ODDR #(.DDR_CLK_EDGE("SAME_EDGE")) oddr_clk (
    .C(rx_clk_bufr), .CE(1'b1), .R(1'b0), .S(1'b0),
    .D1(1'b1), .D2(1'b0), .Q(tx_clk));

  reg [11:0] tx_i0_hold, tx_q0_hold;
  always @(posedge rx_clk_bufr or posedge radio_rst) begin
    if (radio_rst) begin
      tx_stb       <= 1'b0;
      tx_frame_int <= 1'b1;
    end else begin
      if (mimo_sync) begin
        tx_stb       <= ~tx_stb;
        tx_frame_int <= tx_stb;
        // FE1 first, then FE2: channel 1 (FE1) in the first slot, channel 0 (FE2) in the second
        if (tx_stb) begin
          tx_i       <= tx_i1;
          tx_q       <= tx_q1;
          tx_i0_hold <= tx_i0;
          tx_q0_hold <= tx_q0;
        end else begin
          tx_i       <= tx_i0_hold;
          tx_q       <= tx_q0_hold;
        end
      end else begin
        tx_stb       <= 1'b1;
        tx_frame_int <= 1'b1;
        if ({tx_i0,tx_q0} != 24'd0) begin
          tx_i <= tx_i0;
          tx_q <= tx_q0;
        end else begin
          tx_i <= tx_i1;
          tx_q <= tx_q1;
        end
      end
    end
  end

endmodule
