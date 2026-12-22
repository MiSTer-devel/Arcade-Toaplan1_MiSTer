// audio_gain: one-channel gain with saturation, replacing jtframe_mixer (JTFRAME, Jose Tejada, GPL-3.0).
// Same arithmetic and three-register pipeline as jtframe_mixer with ch1-ch3 at zero, so samples are identical.

`default_nettype none

module audio_gain (
    input  wire               clk,
    input  wire               rst,      // synchronous; output halves each clock while held
    input  wire signed [15:0] din,
    input  wire        [7:0]  gain,     // 4.4 fixed point
    output reg  signed [15:0] dout
);

reg  signed [23:0] prod;                          // gain * sample
reg  signed [25:0] acc;                           // two guard bits
wire signed [21:0] whole = acc[25:4];             // fraction dropped
wire               over  = whole[21:16] != {6{whole[15]}};

always @(posedge clk) begin
    prod <= $signed({1'b0, gain}) * din;
    acc  <= prod;
    if (rst)
        dout <= dout >>> 1;
    else if (over)
        dout <= whole[21] ? 16'sh8000 : 16'sh7fff;
    else
        dout <= whole[15:0];
end

endmodule

`default_nettype wire

// t1_opl: YM3812 and audio chain from the trunk top level (Zero Wing a6f4292 + Phase 1).
// Its own module; the Phase 2 jtopl proof hookup's ports were removed in Phase 6 step 3.
// Save states use opl2_fpga's state port; its reset is the IC clear (PLAN 7.8 M2).

module t1_opl
(
    input  wire              clk_sys,
    input  wire              CLK_AUDIO,
    input  wire              reset,
    input  wire              reset_n,
    input  wire              dw_gain,       // board 8 (Demon's World): its doubled level table (PHASE5_FOLDMAP 2.13)
    input  wire        [1:0] level,         // status[44:43], opl2 audio mix
    input  wire              pause_cpu,

    input  wire              z80_sound0_cs,
    input  wire              z80_sound1_cs,
    input  wire              z80_rd_n,
    input  wire              z80_wr_n,
    input  wire        [7:0] z80_dout,

    output wire        [7:0] opl_dout,
    output wire              opl_irq_n,

    // save states (PLAN 7.8 M2): opl2_fpga's state port; ss_we is held for each element of chunk 3
    input  wire              ss_halt,       // halt at the next idle point (save from the park, restore from the apply)
    output wire              ss_frozen,
    input  wire        [8:0] ss_a,
    input  wire              ss_we,
    input  wire       [31:0] ss_d,
    output wire       [31:0] ss_q,
    output reg        [15:0] AUDIO_L,
    output reg        [15:0] AUDIO_R
);

reg signed [15:0] opl_sample;

// YM3014: 3-bit exponent, 10-bit mantissa; its output adds half an LSB (YM3014B data sheet; OZ-24)
function automatic signed [15:0] ym3014 ( input signed [15:0] x );
    reg       [14:0] m;
    reg        [2:0] sh;
    reg signed [15:0] q;
    begin
        m  = x[14:0] ^ { 15 { x[15] } };
        sh = m[14] ? 3'd6 : m[13] ? 3'd5 : m[12] ? 3'd4 : m[11] ? 3'd3 : m[10] ? 3'd2 : m[9] ? 3'd1 : 3'd0;
        q  = ( x >>> sh ) <<< sh;
        ym3014 = ( sh == 3'd0 ) ? q : q + ( 16'sd1 <<< ( sh - 3'd1 ) );
    end
endfunction

// one write per element: the slot's level held until its acknowledge
reg ss_we_l = 1'b0;
always @(posedge clk_sys) ss_we_l <= ss_we;

opl2_fpga opl2_fpga (
    .clk(clk_sys),
    .clk_host(clk_sys),
    .clk_dac(CLK_AUDIO),
    .ic_n(reset_n),
    .boot_rst(reset),   // core reset: sample clock held at 0 (Phase 8 boot alignment)
    .cs_n(!(z80_sound0_cs || z80_sound1_cs)),
    .rd_n(z80_rd_n),
    .wr_n(z80_wr_n),
    .address(z80_sound1_cs),
    .din(z80_dout),
    .dout(opl_dout),
    .sample_valid(),
    .sample(opl_sample),
    .led(),
    .irq_n(opl_irq_n),
    .ss_halt(ss_halt),
    .ss_frozen(ss_frozen),
    .ss_a(ss_a),
    .ss_we(ss_we && !ss_we_l),
    .ss_d(ss_d),
    .ss_q(ss_q)
);

logic [1:0] opl2_level_synced;

cdc_vector_handshake_continuous #(
    .DATA_WIDTH(2)
) opl2_level_cdc (
    .clk_in(clk_sys),
    .clk_out(CLK_AUDIO),
    .data_in(level), // opl2 audio mix
    .data_out(opl2_level_synced)
);

logic  [7:0] opl2_mult;

// board flag into CLK_AUDIO through its own 2-FF synchroniser (the level CDC above is unchanged)
reg    [1:0] dw_gain_sync = 2'b00;

always @(posedge CLK_AUDIO) dw_gain_sync <= { dw_gain_sync[0], dw_gain };

// board 8 takes DemonsWorld's table doubled for the undoubled accumulator (Arcade-DemonsWorld.sv 1002-1011)
// boards 0-7 levels 1, 2 at 75/50 % as board 8; were 0x08, 0x04 (Brendan 2026-11-25)
always_ff @(posedge CLK_AUDIO)
    unique case (opl2_level_synced)
    0: opl2_mult <= dw_gain_sync[1] ? 8'h20 : 8'h0c;    // 100%
    1: opl2_mult <= dw_gain_sync[1] ? 8'h18 : 8'h09;    // 75%
    2: opl2_mult <= dw_gain_sync[1] ? 8'h10 : 8'h06;    // 50%
    3: opl2_mult <= 8'h00;    // 0%
    endcase

logic reset_clk_audio;
logic signed [15:0] mono;

reset_sync reset_sync_clk_audio (
    .clk(CLK_AUDIO),
    .arst_n(!reset),
    .reset(reset_clk_audio)
);

// replaces jtframe_mixer; sample-identical (audio_gain, top of this file)
audio_gain u_mix_mono(
    .clk    ( CLK_AUDIO       ),
    .rst    ( reset_clk_audio ),
    .din    ( ym3014( opl_sample ) ),   // YM3812 serial out through the YM3014
    .gain   ( opl2_mult       ),   // 4.4 fixed point
    .dout   ( mono            )
);

logic pause_cpu_synced;

synchronizer pause_cpu_synchronizer (
    .clk(CLK_AUDIO),
    .in(pause_cpu),
    .out(pause_cpu_synced)
);

always @ (posedge CLK_AUDIO ) begin
    if ( pause_cpu_synced ) begin
        AUDIO_L <= 0;
        AUDIO_R <= 0;
    end else begin
        // mix audio
        AUDIO_L <= mono;
        AUDIO_R <= mono;
    end
end

endmodule
