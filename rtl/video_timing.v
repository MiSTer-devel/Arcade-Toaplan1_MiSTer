
module video_timing
(
    input clk,
    input cen,      // pixel enable on clk (Phase 4: the former clk_7M; board 8: dw_cen7)
    input reset,

    input [15:0] crtc0,
    input [15:0] crtc1,
    input [15:0] crtc2,

    input refresh_mod,
    input refresh_hold, // keep the current Refresh Rate at frame ends (a save or restore in progress)
    input boot_raster,  // board 8: default raster until the CRTC is set, and crtc_ready

    input signed [3:0] hs_offset,
    input signed [3:0] vs_offset,


    output [8:0] hc,
    output [8:0] vc,

    output reg  hbl_delay,
    output reg  hsync,
    output reg  vbl,
    output reg  vsync,
    output reg  crtc_ready, // boot_raster only: the CRTC totals are set (0 when boot_raster is 0)
    output      refresh_q,  // refresh_mod as this frame uses it (the renderer's frame start and line end)
    output [3:0] hs_offset_q,   // the sync offsets as this frame uses them (the top level's new_vmode)
    output [3:0] vs_offset_q
);

// OSD sync offsets and refresh option: taken at reset and at each frame end, so a change never cuts a sync pulse or a frame;
// the refresh option waits while refresh_hold is set (a save state's release point lies in the frame it was checked against)
reg              refresh_l = 1'b0;
reg signed [3:0] hs_offset_l = 4'sd0, vs_offset_l = 4'sd0;
assign refresh_q = refresh_l;
assign hs_offset_q = hs_offset_l;
assign vs_offset_q = vs_offset_l;

// 320x240 timings

wire [8:0] HBL_CNT = { crtc0[15:8]-1, 1'b1 };
wire [8:0] HTOTAL  = { crtc0[7:0], 1'b1 };                                                           // horz total clocks and blank start
wire [8:0] HBSTART = HTOTAL - HBL_CNT;                                                               // horz blank begin

// offsets sign-extended into 10-bit signed sums (Arcade-RallyBike_MiSTer a9a2ac8)
wire signed [9:0] hs_offset_ext = { {6{hs_offset_l[3]}}, hs_offset_l };
wire signed [9:0] vs_offset_ext = { {6{vs_offset_l[3]}}, vs_offset_l };


wire [8:0] VBL_CNT = { crtc2[15:8], 1'b1 };
wire [8:0] VTOTAL  = { crtc2[7:0], 1'b1 };
wire [8:0] VBSTART = VTOTAL - VBL_CNT;

wire signed [9:0] VSSTART_SUM = 10'sd250 + vs_offset_ext;
wire signed [9:0] VSEND_SUM   = 10'sd253 + vs_offset_ext;
wire [8:0] VSSTART = VSSTART_SUM[8:0];
wire [8:0] VSEND   = VSEND_SUM[8:0];

// boot raster 450x270 until the CRTC totals are set (DemonsWorld 98522fd7 rtl/demonwld/video_timing.v 29-61)
localparam [8:0] HTOTAL_D  = 9'd450;
localparam [8:0] HBSTART_D = 9'd320;
localparam [8:0] VTOTAL_D  = 9'd270;
localparam [8:0] VBSTART_D = 9'd240;

wire crtc_init = (crtc0[7:0] != 8'd0) && (crtc2[7:0] != 8'd0);
always @(posedge clk) begin
    if (reset)
        crtc_ready <= 1'b0;
    else if (boot_raster && cen && !crtc_ready && crtc_init)
        crtc_ready <= 1'b1;
end

wire raster_dflt = boot_raster && !crtc_ready;
wire [8:0] HTOTAL_EFF  = raster_dflt ? HTOTAL_D  : HTOTAL;
wire [8:0] HBSTART_EFF = raster_dflt ? HBSTART_D : HBSTART;
wire [8:0] VTOTAL_EFF  = raster_dflt ? VTOTAL_D  : VTOTAL;
wire [8:0] VBSTART_EFF = raster_dflt ? VBSTART_D : VBSTART;

// hsync 2 x CRTC1[15:8] before the line end, 32 px wide (TP-013B, TP-015C captures; OZ-11); 360/20 before the CRTC is set
wire       hs_crtc = !raster_dflt && crtc1[15:8] != 8'd0;
wire signed [9:0] HS_BASE = hs_crtc ? ( $signed( { 1'b0, HTOTAL } ) + 10'sd1 - $signed( { 1'b0, crtc1[15:8], 1'b0 } ) ) : 10'sd360;
wire signed [9:0] HS_W    = hs_crtc ? 10'sd32 : 10'sd20;
wire signed [9:0] HSSTART_SUM = HS_BASE + hs_offset_ext - (refresh_l ? 10'sd4 : 10'sd0);
// the originals added hs_offset twice
wire signed [9:0] HSEND_SUM   = HS_BASE + HS_W + hs_offset_ext + (refresh_l ? 10'sd4 : 10'sd0);
wire [8:0] HSSTART = HSSTART_SUM[8:0];                                                              // horz sync begin
wire [8:0] HSEND   = HSEND_SUM[8:0];                                                                // horz sync end

reg hbl;

reg [8:0] v;
reg [8:0] h;

assign hc = h;

assign vc = v;

// blank start at HBSTART/VBSTART 0: never on boards 0-7 (32-bit compare), at 511 on board 8 (9-bit), each as before
wire h_bstart = ( h == HBSTART_EFF - 9'd1 ) && ( boot_raster || HBSTART_EFF != 9'd0 );
wire v_bstart = ( v == VBSTART_EFF - 9'd1 ) && ( boot_raster || VBSTART_EFF != 9'd0 );

reg [1:0] vtotal_282_flag;
always @ (posedge clk) begin // Set horizontal lines flag for 60Hz
    if (reset)      // as board 8 (DemonsWorld 98522fd7 rtl/demonwld/video_timing.v 77-83)
        vtotal_282_flag <= 0;
    else if (cen) begin
        if (VTOTAL == 269)
            vtotal_282_flag <= 0;
        else
            vtotal_282_flag <= 1;
    end
end

// reset outside cen, as board 8 (DemonsWorld 98522fd7 rtl/demonwld/video_timing.v 85-94)
always @ (posedge clk) begin

    if (reset) begin
        h <= 0;
        v <= 0;

        hbl <= 0;
        hbl_delay <= 0;
        vbl <= 0;
        hsync <= 1;     // both syncs inactive from reset: the first pulses come at HSSTART and VSSTART (the originals held
        vsync <= 1;     // both active from reset until HSEND and VSEND, up to a frame of V-sync when the idle raster hands over)
        refresh_l <= refresh_mod; hs_offset_l <= hs_offset; vs_offset_l <= vs_offset;
    end else if (cen) begin
        // counter
        hbl_delay <= hbl;
        if (h == HTOTAL_EFF - (refresh_l ? 4'd5 : 3'd0)) begin // 450 Lines standard (445 Lines for NTSC standard 15.73kHz line freq)
            h <= 0;
            hbl <= 0;

            // v signals
            if ( v_bstart ) begin
                vbl <= 1;
            end else if ( v == VSSTART ) begin
                vsync <= 0;
            end else if ( v == VSEND ) begin
                vsync <= 1;
            end

            if (v == VTOTAL_EFF - (refresh_l ? (vtotal_282_flag ? 5'd19 : 4'd7) : 3'd0)) begin // 282 Lines standard (263 Lines for 60Hz)
                v <= 0;
                vbl <= 0;
                if ( !refresh_hold ) refresh_l <= refresh_mod;
                hs_offset_l <= hs_offset; vs_offset_l <= vs_offset;   // the next frame's settings
            end else begin
                v <= v + 1'd1;
            end
        end else begin
            h <= h + 1'd1;
        end

        // h signals
        if ( h_bstart ) begin
            hbl <= 1;
        end else if ( h == HSSTART ) begin
            hsync <= 0;
        end else if ( h == HSEND ) begin
            hsync <= 1;
        end
    end
end

endmodule
