module demonwld_ika32010_dsp
(
    input  wire        CLK,
    input  wire        RST_N,
    input  wire        EN,

    input  wire        CE_F,

    input  wire        RS_N,
    input  wire        INT_N,
    input  wire        BIO_N,

    output wire [11:0] A,
    input  wire [15:0] DI,
    output wire [15:0] DO,

    output wire [11:0] PC,
    input  wire [15:0] ROM_Q,

    output wire        WE_N,
    output wire        DEN_N,
    output wire        MEN_N,

    // IKA32010 state port (PLAN 7.8 M3): SS_FRZ holds CLKIN off and makes the port live
    input  wire        SS_FRZ,
    input  wire        SS_EN,
    input  wire        SS_WE,
    input  wire  [8:0] SS_A,
    input  wire [15:0] SS_D,
    output wire [15:0] SS_Q
);

wire        ika_rs_n = RST_N & RS_N;
wire        ika_men_n;
wire        ika_den_n;
wire        ika_we_n;
wire [11:0] ika_addr;
wire [15:0] ika_din;
wire [15:0] ika_dout;
wire        ika_dout_oe;
wire        ika_clkout_ncen;   // read only by the testbench (DSP instruction cycles per 68000 hold)

// one CLKIN enable per 14 MHz slot: CLKIN 14 MHz as on TP-016, so CLKOUT (instruction rate) 3.5 MHz
wire        ika_clkin_pcen = (EN | ~ika_rs_n) && CE_F && !SS_FRZ;

assign A  = ika_addr;
assign PC = ika_addr;
assign DO = ika_dout;

assign MEN_N = ~EN | ika_men_n;
assign DEN_N = ~EN | ika_den_n;
assign WE_N  = ~EN | ika_we_n | ~ika_dout_oe;

assign ika_din = !ika_men_n ? ROM_Q :
                 !ika_den_n ? DI :
                              ROM_Q;

IKA32010 u_ika32010
(
    .i_EMUCLK      (CLK),
    .i_CLKIN_PCEN  (ika_clkin_pcen),

    .o_CLKOUT      (),
    .o_CLKOUT_PCEN (),
    .o_CLKOUT_NCEN (ika_clkout_ncen),

    .i_RS_n        (ika_rs_n),

    .o_MEN_n       (ika_men_n),
    .o_DEN_n       (ika_den_n),
    .o_WE_n        (ika_we_n),
    .o_AOUT        (ika_addr),
    .i_DIN         (ika_din),
    .o_DOUT        (ika_dout),
    .o_DOUT_OE     (ika_dout_oe),

    .i_BIO_n       (BIO_N),
    .i_INT_n       (INT_N),

    .i_SS_FRZ      (SS_FRZ),
    .i_SS_EN       (SS_EN),
    .i_SS_WE       (SS_WE),
    .i_SS_A        (SS_A),
    .i_SS_D        (SS_D),
    .o_SS_Q        (SS_Q)
);

endmodule
