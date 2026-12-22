//============================================================================
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//
//============================================================================

`default_nettype none

module emu
(
	`include "sys/emu_ports.vh"
);

///////// Default values for ports not used in this core /////////

assign ADC_BUS  = 'Z;
assign USER_OUT = 0;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
//assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
//assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;
assign VGA_F1 = 0;
assign VGA_SCALER = 0;
assign VGA_DISABLE = 0;
assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;
assign FB_FORCE_BLANK = 0;

assign AUDIO_MIX = 0;
assign LED_USER = ioctl_download & cpu_a[0];
assign LED_DISK = 0;
assign LED_POWER = 0;
assign BUTTONS = 0;

// Status Bit Map (bit 7 reserved, was Video Mode; bits 56-63 reserved, were the sync Width Adj options; 45-49 save states;
// 50-51 high scores):
//              Upper Case                     Lower Case
// 0         1         2         3          4         5         6
// 01234567890123456789012345678901 23456789012345678901234567890123
// 0123456789ABCDEFGHIJKLMNOPQRSTUV 0123456789ABCDEFGHIJKLMNOPQRSTUV
// X  XXXX XXX    X   XXX  XXXXXXXX X     X    XXXXXXXXX            

wire [1:0] aspect_ratio = status[9:8];
wire       orientation  = ~status[3];
wire [2:0] scan_lines   = status[6:4];
reg        refresh_mod;
reg        new_vmode = 1'b0;   // toggled when the output timing changes (at the game's video_timing below)

always @(posedge clk_sys) begin
    if (refresh_mod != status[19]) begin
        refresh_mod <= status[19];
    end
end

wire [3:0] hs_offset = status[27:24];
wire [3:0] vs_offset_osd = status[31:28];   // V-sync Pos Adj; the timing takes vs_offset (at video_timing below)


`include "build_id.v"
localparam CONF_STR = {
    "Toaplan V1;SS3E000000:400000;",   // save-state slots (TaitoF2 9438df98 Arcade-TaitoF2.sv 200)
    "-;",
    "P1,Video Settings;",
    "P1-;",
    "P1O89,Aspect Ratio,Original,Full Screen,[ARC1],[ARC2];",
    "H3P1O3,Orientation,Horz,Vert;",   // horizontal boards: 0 = as drawn
    "H4P1O3,Orientation,Vert,Horz;",   // vertical boards: 0 = rotated upright (PLAN 7.6)
    "P1-;",
    "P1O46,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
    "P1OA,Force Scandoubler,Off,On;",
    "P1-;",
    "P1OJ,Refresh Rate,Native,NTSC;",
    "P1-;",
    "P1OOR,H-sync Pos Adj,0,1,2,3,4,5,6,7,-8,-7,-6,-5,-4,-3,-2,-1;",
    "P1OSV,V-sync Pos Adj,0,1,2,3,4,5,6,7,-8,-7,-6,-5,-4,-3,-2,-1;",
    "P1-;",
    "P2,Audio Settings;",
    "P2-;",
    "P2oBC,OPL2 Volume,Default,75%,50%,0%;",
    "P2-;",
    "-;",
    "P3,Core Options;",
    "P3-;",
    "P3o6,Swap P1/P2 Joystick,Off,On;",
    "H1P3OF,68k Freq.,10Mhz,17.5MHz;",
    "P3-;",
    "H5P3o0,Scroll Debug,Off,On;",   // hidden on the sets whose MRA sets no_sdbg
    "H5P3-;",
    "DIP;",
    "-;",
    "OK,Pause OSD,Off,When Open;",
    "OL,Dim Video,Off,10s;",
    "-;",
    "O[47:46],Savestate Slot,1,2,3,4;",   // TaitoF2 9438df98 Arcade-TaitoF2.sv 220-223, bits +5
    "O[45],Autoincrement Slot,Off,On;",
    "R[48],Save state (Alt-F1);",
    "R[49],Restore state (F1);",
    "H2-;",
    "H2O[50],Autosave Scores,Off,On;",   // high scores (rtl/hiscore.sv)
    "H2T[51],Save Scores;",
    "-;",
    "R0,Reset;",
    "I,",   // info lines 2-13: TaitoF2 9438df98 Arcade-TaitoF2.sv 230-242; 1 reworded, 14-15 core-side
    "Hold L: Down save|Up load|Left/Right slot,",
    "Active Slot 1,",
    "Active Slot 2,",
    "Active Slot 3,",
    "Active Slot 4,",
    "Save to state 1,",
    "Restore state 1,",
    "Save to state 2,",
    "Restore state 2,",
    "Save to state 3,",
    "Restore state 3,",
    "Save to state 4,",
    "Restore state 4,",
    "Invalid slot,",
    "DDR rotation overflow,",
    "Save state busy,",   // 16-20: core-side (rtl/core_updates.md)
    "Save failed,",
    "Save state cancelled,",
    "Restore failed: core reset,",
    "Restore needs Native refresh;",
    "v,1;",
    "V,v",`BUILD_DATE
};

wire hps_forced_scandoubler;
wire forced_scandoubler = hps_forced_scandoubler | status[10];

wire  [1:0] buttons;
wire [127:0] status;
wire [10:0] ps2_key;
wire [31:0] joy0_full, joy1_full;
localparam  BTN_SS = 13;   // SS button, free on every board (D4; TaitoF2 9438df98 Arcade-TaitoF2.sv 251)
wire        ss_btn0 = joy0_full[BTN_SS];
wire        ss_btn1 = joy1_full[BTN_SS];
wire [15:0] joy0 = ss_btn0 ? 16'd0 : joy0_full[15:0];   // a pad's game inputs are masked while its SS button is held
wire [15:0] joy1 = ss_btn1 ? 16'd0 : joy1_full[15:0];
wire [15:0] menu_mask;
wire        hs_configured, hs_upload_req;   // high scores (rtl/hiscore.sv)

wire         ss_save, ss_load, ss_status_set, ss_ui_info_req, info_req;
wire   [1:0] ss_slot, ss_req_slot;   // selected slot (OSD), slot of a save or load request (autoincrement: the next)
wire         ss_save_ok;             // t1_ss: a save ended with the slot written
wire   [7:0] ss_ui_info, info_index;
// TaitoF2 9438df98 Arcade-TaitoF2.sv 323, bits +5, with the OSD's one-shot bits (Save 48, Restore 49, Save Scores 51) sent
// back as 0: the MiSTer writes this whole word back to the core, and a bit still set from the menu would press it again
wire [127:0] status_in = { status[127:52], 1'b0, status[50], 2'b00, ss_slot, status[45:0] };

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
    .clk_sys(clk_sys),
    .HPS_BUS(HPS_BUS),

    .buttons(buttons),
    .ps2_key(ps2_key),
    .status(status),
    .status_menumask(menu_mask),
    .status_in(status_in),
    .status_set(ss_status_set),
    .forced_scandoubler(hps_forced_scandoubler),
    .gamma_bus(gamma_bus),
    .new_vmode(new_vmode),
    .direct_video(direct_video),
    .video_rotated(video_rotated),

    .ioctl_download(ioctl_download),
    .ioctl_upload(ioctl_upload),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),
    .ioctl_din(ioctl_din),
    .ioctl_upload_req(hs_upload_req),
    .ioctl_upload_index(8'd4),
    .ioctl_index(ioctl_index),
    .ioctl_wait(ioctl_wait),

    .info_req(info_req),
    .info(info_index),

    .joystick_0(joy0_full),
    .joystick_1(joy1_full)
);

// SAVE STATES: UI (Phase 7.1 step 4); saves run in t1_ss (step 5), restores are validated (step 6) and applied (step 7) there

// keyboard filter (D3): only F1 and Alt reach savestate_ui; F2/F3 stay Test/Reset
reg  [10:0] ss_ps2_key = 11'd0;
reg         ss_ps2_old = 1'b0;
always @(posedge clk_sys) begin
    ss_ps2_old <= ps2_key[10];
    if ( ss_ps2_old != ps2_key[10] && ( ps2_key[7:0] == 8'h05 || ps2_key[7:0] == 8'h11 ) )
        ss_ps2_key <= { ~ss_ps2_key[10], ps2_key[9:0] };   // own toggle bit, one per F1/Alt event
end

// a pad's directions reach the UI as new presses made while its SS button is held, one clock each (bits 0-3: right, left,
// down, up): a direction already held when SS goes down, or through repeated SS taps, starts nothing, as TaitoF2 has it
// with one pad's raw directions (the per-pad SS mask on the levels saved when SS was pressed while holding Down, and on
// each tap; Up restored)
reg  [3:0] ss_dir0_l = 4'd0, ss_dir1_l = 4'd0;
always @(posedge clk_sys) begin ss_dir0_l <= joy0_full[3:0]; ss_dir1_l <= joy1_full[3:0]; end
wire [3:0] ss_dir = ( joy0_full[3:0] & ~ss_dir0_l & {4{ss_btn0}} ) | ( joy1_full[3:0] & ~ss_dir1_l & {4{ss_btn1}} );

savestate_ui #(.INFO_TIMEOUT_BITS(25)) savestate_ui   // TaitoF2 9438df98 Arcade-TaitoF2.sv 783-804
(
    .clk          ( clk_sys ),
    .ps2_key      ( ss_ps2_key ),
    .allow_ss     ( ~ioctl_rom_download ),   // a DIP or board-id transfer no longer refuses a save
    .busy         ( ss_busy ),               // a save or load pending or running: info 16
    .save_ok      ( ss_save_ok ),            // autoincrement: the selection moves once the slot is written
    .joySS        ( ss_btn0 | ss_btn1 ),
    .joyRight     ( ss_dir[0] ),
    .joyLeft      ( ss_dir[1] ),
    .joyDown      ( ss_dir[2] ),
    .joyUp        ( ss_dir[3] ),
    .joyStart     ( 1'b0 ),
    .joyRewind    ( 1'b0 ),
    .rewindEnable ( 1'b0 ),
    .status_slot  ( status[47:46] ),
    .autoincslot  ( status[45] ),
    .OSD_saveload ( status[49:48] ),
    .ss_save      ( ss_save ),
    .ss_load      ( ss_load ),
    .ss_info_req  ( ss_ui_info_req ),
    .ss_info      ( ss_ui_info ),
    .statusUpdate ( ss_status_set ),
    .selected_slot( ss_slot ),
    .request_slot ( ss_req_slot )
);

// request log for the testbench (step 4's stub): records each request, done the next clock, drives nothing
reg       ss_stub_save = 1'b0;   // last request: 1 save, 0 restore
reg [1:0] ss_stub_slot = 2'd0;   // its slot
reg [7:0] ss_stub_reqs = 8'd0;   // requests seen
reg       ss_stub_done = 1'b0;   // done pulse
always @(posedge clk_sys) begin
    ss_stub_done <= ss_save | ss_load;
    if ( ss_save | ss_load ) begin
        ss_stub_save <= ss_save;
        ss_stub_slot <= ss_req_slot;
        ss_stub_reqs <= ss_stub_reqs + 1'd1;
    end
end
wire ss_invalid;          // invalid-slot pulse from t1_ss (step 6)
wire ss_busy, ss_save_fail, ss_cancel, ss_rate_bad, ss_apply_fail;   // t1_ss: refusal, outcome messages, reset request

// save path (rtl/t1_ss.sv): holds, IRQ-7 injection, served words, RAM port A takeover, DDRAM stream
wire         ss_hold68;            // 68000 held: clk10_count at 0 (boards 0-7), fx68_cpu_enable (board 8)
wire         ss_zhold;             // Z80 held: its enable counter stops at 2
wire         ss_ipl7;              // level 7 at the 68000 IPL inputs
wire         ss_irq_frz;           // interrupt logic frozen
wire         ss_serve;             // vector or handler word on the 68000 data bus
wire  [15:0] ss_serve_data;
wire         ss_own;               // the stream owns port A of each saved RAM
wire  [15:0] ss_ram_a;
wire         ss_ddr_rd, ss_ddr_we, ss_ddr_busy, ss_ddr_dout_ready;
wire  [28:0] ss_ddr_addr;
wire  [63:0] ss_ddr_din;
wire   [7:0] ss_ddr_be, ss_ddr_burstcnt;
wire   [3:0] ss_st;
wire   [2:0] ss_res;
wire   [7:0] ss_nsave;
wire         ss_wb_snoop, ss_wb_we;  // stack write-back: work RAM port B snoop (board 8: port A), port A write
wire  [15:0] ss_wb_d;
wire         ss_z_park_en = 1'b1;  // the testbench forces 0 for the park timeout
// restore apply (step 7): 68000 reset and AS mask, E-counter wait states, cache flush, chunk writes, chip resets
wire         ss_rst68, ss_as_mask, ss_phi_flip, ss_dwait, ss_sdsync;
wire         ss_rg_we;             // chunk 1 word ss_rg_a = ss_rg_d
wire   [4:0] ss_rg_a;
wire  [15:0] ss_rg_d;
wire  [10:3] ss_ram_we;            // chunk writes: 3 OPL2 state, 5-10 RAMs
wire  [63:0] ss_ram_d;
wire         ss_zrst, ss_dirset;
wire [211:0] ss_zdir;
wire         ss_dsp_frz;           // DSP frozen with the interrupt logic, its state port live (PLAN 7.8 M3)
wire         ss_dsp_en, ss_dsp_we;
wire   [8:0] ss_dsp_a;
wire  [15:0] ss_dsp_d;
wire         ss_opl_halt, ss_opl_frozen;   // OPL2 halt for its state port (PLAN 7.8 M2)

// info lines: savestate_ui 1-13 and 16 (busy), t1_ss 14 and 17-20, DDRAM arbiter overflow 15 (once per rise of the flag)
// t1_ss's lines wait, lowest first, for a clock with no UI line and info_req low before it (hps_io takes rising edges)
reg        ss_ovf_l = 1'b0, ss_info_l = 1'b0;
reg  [4:0] ss_msg_p = 5'd0;   // pending: invalid slot 14, save failed 17, cancelled 18, restore failed 19, Native refresh 20
wire [4:0] ss_msg_sel = ss_msg_p & ~( ss_msg_p - 5'd1 );   // the lowest pending
wire       ss_msg_go  = ( ss_msg_p != 5'd0 ) & ~ss_info_l & ~ss_ui_info_req;
wire [7:0] ss_msg_idx = ss_msg_sel[0] ? 8'd14 : ss_msg_sel[1] ? 8'd17 : ss_msg_sel[2] ? 8'd18 : ss_msg_sel[3] ? 8'd19 : 8'd20;
always @(posedge clk_sys) begin
    ss_ovf_l  <= ddr_arb_overflow;
    ss_info_l <= info_req;
    ss_msg_p  <= ( ss_msg_p & ~( ss_msg_go ? ss_msg_sel : 5'd0 ) ) |
                 { ss_rate_bad, ss_apply_fail, ss_cancel, ss_save_fail, ss_invalid };
end
assign info_req   = ss_ui_info_req | ss_msg_go | ( ddr_arb_overflow & ~ss_ovf_l );
assign info_index = ss_ui_info_req ? ss_ui_info : ss_msg_go ? ss_msg_idx : 8'd15;

// a restore that failed after writing the machine (t1_ss holds it) resets the core for 15 ms
reg [19:0] ss_frst = 20'd0;
always @(posedge clk_sys) ss_frst <= ss_apply_fail ? 20'hFFFFF : ss_frst - { 19'd0, ss_frst != 20'd0 };

// INPUT

// 8 dip switches of 8 bits: index 254 fills sw_osd at any time; the board reads sw, loaded while reset is high (PLAN 7.4)
reg [7:0] sw_osd[8];
reg [7:0] sw[8];
integer   sw_i;
always @(posedge clk_sys) begin
    if (ioctl_wr && (ioctl_index==254) && !ioctl_addr[24:3]) begin
        sw_osd[ioctl_addr[2:0]] <= ioctl_dout[7:0];
    end
    if (reset) begin
        for (sw_i = 0; sw_i < 8; sw_i = sw_i + 1) sw[sw_i] <= sw_osd[sw_i];
    end
end

reg no_sdbg = 1'b0;   // MRA board-id byte bit 4: this set has no scroll debug (Scroll Debug hidden and ignored)
always @(posedge clk_sys) begin
    if (ioctl_wr && ioctl_index==1) begin
        pcb <= ioctl_dout[3:0];
        no_sdbg <= ioctl_dout[4];
    end
end
// Hellfire (1P and 2P Set, Older): SW2:7 is the DIP display; Truxton: SW1:3 is Service Mode (MAME 0.288 toaplan1.cpp notes)
wire sdbg = status[32] & ~no_sdbg;

wire        direct_video;

wire        ioctl_download;
wire        ioctl_upload;
wire        ioctl_wait;     // the SCU loader and the board-8 ROM assembler (below)
wire        ioctl_wr;
wire [15:0] ioctl_index;
wire [26:0] ioctl_addr;
wire  [7:0] ioctl_dout;
wire  [7:0] ioctl_din;      // high-score buffer upload (rtl/hiscore.sv)
wire        ioctl_rom_download = ioctl_download && (ioctl_index == 16'd0);   // DemonsWorld 98522fd7 Arcade-DemonsWorld.sv 345

wire        scu_ioctl_wait;      // the Rally Bike SCU loader (rtl/scu.sv); 0 on other boards
wire        rom_download_wait;   // the board-8 ROM download assembler (rtl/mem/rom_controller.v dw_mode)

reg   [3:0] pcb;
wire [15:0] scroll_y_offset;

localparam pcb_zero_wing     = 0;
localparam pcb_out_zone_conv = 1;
localparam pcb_out_zone      = 2;
localparam pcb_hellfire      = 3;
localparam pcb_truxton       = 4;
localparam pcb_vimana        = 5;   // Vimana core id 0
localparam pcb_fireshark     = 6;   // Vimana core id 1
localparam pcb_rally_bike    = 7;   // RallyBike c590890 (no id there)
localparam pcb_demons_world  = 8;   // DemonsWorld 98522fd7 (no id there)

wire dw8 = ( pcb == pcb_demons_world );   // board 8 selects (PHASE5_FOLDMAP 1.5)

// OSD menu mask: bit 0 direct_video (no directive uses it), bit 1 board 8 (hides 68k Freq.), bit 2 no high-score config
wire vert_brd  = ( pcb == pcb_out_zone_conv || pcb == pcb_out_zone || pcb == pcb_truxton || pcb == pcb_vimana || pcb == pcb_fireshark || pcb == pcb_rally_bike );
assign menu_mask = { 10'd0, no_sdbg, ~vert_brd, vert_brd, ~hs_configured, dw8, direct_video };   // bits 3, 4: which Orientation entry; 5: no Scroll Debug

// board 8 adds the ROM assembler's back-pressure (DemonsWorld 98522fd7 Arcade-DemonsWorld.sv 339)
assign ioctl_wait = scu_ioctl_wait | ( dw8 & rom_download_wait );

wire [21:0] gamma_bus;

//<buttons names="Fire,Jump,Start,Coin,Pause" default="A,B,R,L,Start" />
// Inputs tied to z80_din
reg [7:0] p1;
reg [7:0] p2;
reg [7:0] z80_dswa;
reg [7:0] z80_dswb;
reg [7:0] z80_tjump;
reg [7:0] system;

always @ ( posedge clk_sys ) begin
    p1        <= { 1'b0, p1_buttons[2:0], p1_right, p1_left, p1_down, p1_up };
    p2        <= { 1'b0, p2_buttons[2:0], p2_right, p2_left, p2_down, p2_up };
    z80_tjump <= sw[2];

    // boards 0-3 with status[32] as intended; Arcade-ZeroWing.sv 211 bound 0-2 without it (Brendan 2026-11-25)
    if ( ( pcb == 0 || pcb == 1 || pcb == 2 || pcb == 3 || pcb == pcb_vimana || pcb == pcb_fireshark ) && sdbg ) begin
        // boards 0-3, vimana, fire shark debug options (Vimana 58ece46 Arcade-Vimana.sv 208-213)
        z80_dswa  <= sw[0];
        z80_dswb  <= { sw[1][7], sw[1][6] | sdbg, sw[1][5:0] };
        system    <= { sys7, start2 | p1_buttons[3], start1 | p1_buttons[3], coin_b, coin_a, service, key_tilt, key_service };
    end else if ( pcb == 4 && sdbg ) begin
        // truxton debug options (the Truxton MRA hides the option: no_sdbg)
        z80_dswa  <= { sw[0][7:3], sw[0][2] | sdbg, sw[0][1:0] };
        z80_dswb  <= sw[1];
        system    <= { sys7, start2, start1, coin_b, coin_a, service, key_tilt, key_service };
    end else if ( ( pcb == pcb_rally_bike || pcb == pcb_demons_world ) && sdbg ) begin
        // rally bike debug option (RallyBike c590890 Arcade-RallyBike.sv 192-205); demon's world the same (DemonsWorld Arcade-DemonsWorld.sv 368-372)
        z80_dswa  <= sw[0];
        z80_dswb  <= sw[1];
        system    <= { sys7, start2 | p1_buttons[3], start1 | p1_buttons[3], coin_b, coin_a, service | sdbg, key_tilt, key_service };
    end else begin
        // default
        z80_dswa  <= sw[0];
        z80_dswb  <= sw[1];
        system    <= { sys7, start2, start1, coin_b, coin_a, service, key_tilt, key_service };
    end
end

reg        p1_right;
reg        p1_left;
reg        p1_down;
reg        p1_up;
reg [3:0]  p1_buttons;

reg        p2_right;
reg        p2_left;
reg        p2_down;
reg        p2_up;
reg [3:0]  p2_buttons;

reg start1;
reg start2;
reg coin_a;
reg coin_b;
reg b_pause;
reg service;

// pad buttons as the MRAs order them: Slow Scroll (button 4) after Pause on bit 11, Vimana's Fast Scroll (button 3) on bit 12
wire [3:0] pad0_btn = { joy0[11], ( pcb == pcb_vimana ) ? joy0[12] : joy0[6], joy0[5:4] };
wire [3:0] pad1_btn = { joy1[11], ( pcb == pcb_vimana ) ? joy1[12] : joy1[6], joy1[5:4] };

always @ * begin
        if ( status[38] == 0 ) begin   // every board, rally bike too (Brendan 2026-11-25)
        p1_right   <= joy0[0]   | key_p1_right;
        p1_left    <= joy0[1]   | key_p1_left;
        p1_down    <= joy0[2]   | key_p1_down;
        p1_up      <= joy0[3]   | key_p1_up;
        p1_buttons <= pad0_btn  | {key_p1_c, key_p1_b, key_p1_a};

        p2_right   <= joy1[0]   | key_p2_right;
        p2_left    <= joy1[1]   | key_p2_left;
        p2_down    <= joy1[2]   | key_p2_down;
        p2_up      <= joy1[3]   | key_p2_up;
        p2_buttons <= pad1_btn  | {key_p2_c, key_p2_b, key_p2_a};
    end else begin
        p2_right   <= joy0[0]   | key_p1_right;
        p2_left    <= joy0[1]   | key_p1_left;
        p2_down    <= joy0[2]   | key_p1_down;
        p2_up      <= joy0[3]   | key_p1_up;
        p2_buttons <= pad0_btn  | {key_p1_c, key_p1_b, key_p1_a};

        p1_right   <= joy1[0]   | key_p2_right;
        p1_left    <= joy1[1]   | key_p2_left;
        p1_down    <= joy1[2]   | key_p2_down;
        p1_up      <= joy1[3]   | key_p2_up;
        p1_buttons <= pad1_btn  | {key_p2_c, key_p2_b, key_p2_a};
    end
end

always @ * begin
    // every board: Start and Coin per controller, swapped with the players; Pause from either pad (PLAN 7.3)
    if ( status[38] == 0 ) begin
        start1    <= joy0[8] | key_start_1p;
        start2    <= joy1[8] | key_start_2p;
        coin_a    <= joy0[9] | key_coin_a;
        coin_b    <= joy1[9] | key_coin_b;
    end else begin
        start1    <= joy1[8] | key_start_2p;
        start2    <= joy0[8] | key_start_1p;
        coin_a    <= joy1[9] | key_coin_b;
        coin_b    <= joy0[9] | key_coin_a;
    end
    b_pause   <= joy0[10] | joy1[10] | key_pause;
    service   <= key_test;
end

// Keyboard handler

reg key_start_1p, key_start_2p, key_coin_a, key_coin_b;
reg key_tilt, key_test, key_reset, key_service, key_pause;

reg key_p1_up, key_p1_left, key_p1_down, key_p1_right, key_p1_a, key_p1_b, key_p1_c;
reg key_p2_up, key_p2_left, key_p2_down, key_p2_right, key_p2_a, key_p2_b, key_p2_c;

wire pressed = ps2_key[9];

always @(posedge clk_sys) begin
    reg old_state;
    old_state <= ps2_key[10];
    if ( old_state ^ ps2_key[10] ) begin
        casex ( ps2_key[8:0] )
            'h016 :  key_start_1p   <= pressed;            // 1
            'h01E :  key_start_2p   <= pressed;            // 2
            'h02E :  key_coin_a     <= pressed;            // 5
            'h036 :  key_coin_b     <= pressed;            // 6
            'h006 :  key_test       <= key_test ^ pressed; // f2
            'h004 :  key_reset      <= pressed;            // f3
            'h046 :  key_service    <= pressed;            // 9
            'h02C :  key_tilt       <= pressed;            // t
            'h04D :  key_pause      <= pressed;            // p

            'h175 :  key_p1_up      <= pressed;            // up
            'h172 :  key_p1_down    <= pressed;            // down
            'h16B :  key_p1_left    <= pressed;            // left
            'h174 :  key_p1_right   <= pressed;            // right
            'h014 :  key_p1_a       <= pressed;            // lctrl
            'h011 :  key_p1_b       <= pressed;            // lalt
            'h029 :  key_p1_c       <= pressed;            // spacebar

            'h02D :  key_p2_up      <= pressed;            // r
            'h02B :  key_p2_down    <= pressed;            // f
            'h023 :  key_p2_left    <= pressed;            // d
            'h034 :  key_p2_right   <= pressed;            // g
            'h01C :  key_p2_a       <= pressed;            // a
            'h01B :  key_p2_b       <= pressed;            // s
            'h015 :  key_p2_c       <= pressed;            // q
        endcase
    end
end

wire pll_locked;

wire clk_sys;
wire turbo_68k = status[15];
reg  clk_3_5M, clk_7M, clk_10M;

wire  clk_70M;

pll pll
(
    .refclk(CLK_50M),
    .rst(0),
    .outclk_0(clk_sys),
    .outclk_1(clk_70M),
    .locked(pll_locked)
);

assign    SDRAM_CLK = clk_70M;

reg [5:0] clk10_count;
reg [5:0] clk7_count;
reg [5:0] clk_3_5_count;

always @ (posedge clk_sys ) begin
    clk_10M <= 0;
    if ( turbo_68k == 0 ) begin
        // standard speed 20MHz = 10MHz 68k
        case (clk10_count)
            1: clk_10M <= 1;
            3: clk_10M <= 1;
        endcase
        if ( clk10_count == 6 ) begin
            clk10_count <= 0;
        end else if ( pause_cpu == 0 && !( ss_hold68 && !dw8 && clk10_count == 0 ) ) begin   // save hold at 0
            clk10_count <= clk10_count + 1;
        end
    end else begin
        // standard speed 35MHz = 17.5MHz 68k
        case (clk10_count)
            1: clk_10M <= 1;
        endcase
        if ( clk10_count == 1 ) begin
            clk10_count <= 0;
        end else if ( pause_cpu == 0 && !( ss_hold68 && !dw8 && clk10_count == 0 ) ) begin
            clk10_count <= clk10_count + 1;
        end
    end
    clk_7M <= ( clk7_count == 0);
    if ( clk7_count == 9 ) begin
        clk7_count <= 0;
    end else begin
        clk7_count <= clk7_count + 1;
    end
    clk_3_5M <= ( clk_3_5_count == 0);
    if ( clk_3_5_count == ( ( pcb == pcb_vimana || pcb == pcb_fireshark ) ? 6'd13 : 6'd19 ) ) begin   // HD647180 phi = 10 MHz / 2 (D3)
        clk_3_5_count <= 0;
    end else if ( pause_cpu == 0 && !( ss_zhold && !dw8 && clk_3_5_count == 2 ) ) begin   // save hold at 2
        clk_3_5_count <= clk_3_5_count + 1;
    end
    if ( reset ) begin   // boot alignment (Phase 8): each held one clock before its first enable
        clk10_count <= 6'd0;
        clk7_count <= 6'd9;
        clk_3_5_count <= ( pcb == pcb_vimana || pcb == pcb_fireshark ) ? 6'd13 : 6'd19;
    end
end

// clock enables for the former fabric clocks: high in the clk_sys cycle before each rise, so every converted register
// updates on the clk_sys edge where its derived clock rose (PHASE4_CLOCKMAP.md); the clk_* registers stay as data
wire clk_10M_nx = ( turbo_68k == 0 ) ? ( clk10_count == 1 || clk10_count == 3 ) : ( clk10_count == 1 );  // D of clk_10M
wire ce_68k     = clk_10M_nx & ~clk_10M;                      // 0 while a pause holds clk_10M high
wire ce_vid     = ( clk7_count == 0 );                         // D of clk_7M (held only in reset)
wire ce_z80     = ( clk_3_5_count == 0 ) & ~clk_3_5M;         // 0 while a pause holds clk_3_5M high

wire reset;
wire reset_src = RESET | status[0] | (ioctl_download & !ioctl_index) | buttons[1] | key_reset | ( ss_frst != 20'd0 );
// boot alignment (Phase 8): reset ends 32 clk after its sources, the SDRAM refresh synced meanwhile
reg  [4:0] rst_tail = 5'd0;
reg        rst_hold = 1'b0;   // the 32-clk tail, from a register
always @(posedge clk_sys) begin
    rst_tail <= reset_src ? 5'd31 : rst_tail - { 4'd0, rst_tail != 5'd0 };
    rst_hold <= reset_src || rst_tail != 5'd0;
end
assign reset = reset_src | rst_hold;
wire boot_sdsync = !reset_src && rst_hold;   // the tail: refresh counter held at 0, controller idle

// board 8 enable island: Demon's World's own counters, cleared by reset (DemonsWorld 98522fd7 Arcade-DemonsWorld.sv 502-554)
reg  dw_clk_10M, dw_clk_14M, dw_clk_14M_N, dw_clk_3_5M;
reg [5:0] dw_clk14_count = 6'd0;
reg [5:0] dw_clk7_count = 6'd0;
reg [5:0] dw_clk_3_5_count = 6'd0;
reg [2:0] dw_cpu_cen_acc = 3'd0;

// 2/7 accumulator: 68000 phase enables 3 and 4 clk_sys apart (Arcade-DemonsWorld.sv 507-510)
wire [3:0] dw_cpu_cen_sum = {1'b0, dw_cpu_cen_acc} + 4'd2;

wire dw_cen7 = (dw_clk7_count == 0);

always @ (posedge clk_sys ) begin
    if (reset) begin
        dw_clk_10M <= 1'b0;
        dw_clk_14M <= 1'b0;
        dw_clk_14M_N <= 1'b0;
        dw_clk_3_5M <= 1'b0;
        dw_clk14_count <= 6'd0;
        dw_clk7_count <= 6'd0;
        dw_clk_3_5_count <= 6'd0;
        dw_cpu_cen_acc <= 3'd0;
    end else begin
    dw_clk_10M <= 1'b0;
    if (pause_cpu == 1'b0) begin
        if (dw_cpu_cen_sum >= 4'd7) begin
            dw_cpu_cen_acc <= dw_cpu_cen_sum - 4'd7;
            dw_clk_10M <= 1'b1;
        end else begin
            dw_cpu_cen_acc <= dw_cpu_cen_sum[2:0];
        end
    end
    if ( dw_clk7_count == 9 ) begin
        dw_clk7_count <= 0;
    end else begin
        dw_clk7_count <= dw_clk7_count + 1;
    end
    dw_clk_14M <= ( dw_clk14_count == 0);
    dw_clk_14M_N <= ( dw_clk14_count == 2);
    if ( dw_clk14_count == 4 ) begin
        dw_clk14_count <= 0;
    end else begin
        dw_clk14_count <= dw_clk14_count + 1;
    end
    dw_clk_3_5M <= ( dw_clk_3_5_count == 0);
    if ( dw_clk_3_5_count == 19 ) begin
        dw_clk_3_5_count <= 0;
    end else if ( pause_cpu == 0 && !( ss_zhold && dw8 && dw_clk_3_5_count == 2 ) ) begin
        dw_clk_3_5_count <= dw_clk_3_5_count + 1;
    end
    end
end

//////////////////////////////////////////////////////////////////
wire rotate_ccw = 1;
// vertical boards rotate by default (PLAN 7.6); every board can swap it; board 8 swapped the aspect only (Arcade-DemonsWorld.sv 560)
wire show_horz = vert_brd ? status[3] : orientation;   // picture shown as drawn: landscape
wire no_rotate = show_horz | direct_video;
assign VIDEO_ARX = (!aspect_ratio) ? (no_rotate ? 8'd4 : 8'd3) : (aspect_ratio - 1'd1);   // aspect of the picture sent: DV is never rotated
assign VIDEO_ARY = (!aspect_ratio) ? (no_rotate ? 8'd3 : 8'd4) : 12'd0;
wire video_rotated;

reg [23:0] rgb;

wire hbl;
wire vbl;
wire       sys7 = ( pcb == pcb_out_zone ) ? 1'b1 : vbl;   // out zone: 12M 2A4 tied to GND, reads 1 (OZ-9)

wire [8:0] hc;
wire [8:0] vc;

wire hsync;
wire vsync;

// CRTC as video_timing would see it after this edge (a write on a ce_vid edge applies at that edge, as with clk_7M)
wire [15:0] crtc_nx0, crtc_nx1, crtc_nx2;

wire crtc_ready;
wire vt_refresh;   // Refresh Rate as the current frame uses it (taken at each frame end)
wire [3:0] vt_hs_offset, vt_vs_offset;   // the sync offsets as the current frame uses them

// V-sync Pos Adj +7 acts as +6 with Direct Video, NTSC and no line doubling (Force Scandoubler off, Scandoubler Fx None:
// sys/arcade_video.v doubles lines for either): the MiSTer's Direct Video picture window (sys/sys_top.v) starts on the
// third line after the V-sync pulse, so at +7 a 263-line frame would lose its top row
wire       refresh_nx = ss_busy ? vt_refresh : refresh_mod;   // the Refresh Rate the next frame takes (video_timing)
wire       dv_15k     = direct_video && !forced_scandoubler && scan_lines == 3'd0;
wire [3:0] vs_offset  = ( vs_offset_osd == 4'd7 && refresh_nx && dv_15k ) ? 4'd6 : vs_offset_osd;

// one video_timing; board 8 on its own enable, its CRTC registers and boot raster (Arcade-DemonsWorld.sv 574-594)
video_timing video_timing (
    .clk(clk_sys),
    .cen( dw8 ? dw_cen7 : ce_vid ),
    .reset(reset),
    .crtc0( dw8 ? crtc[0] : crtc_nx0 ),
    .crtc1( dw8 ? crtc[1] : crtc_nx1 ),
    .crtc2( dw8 ? crtc[2] : crtc_nx2 ),
    .boot_raster(dw8),
    .hs_offset(hs_offset),
    .vs_offset(vs_offset),
    .refresh_mod(refresh_mod),
    .refresh_hold(ss_busy),   // a save or restore in progress keeps this frame's rate (rtl/t1_ss.sv checks against it)
    .hc(hc),
    .vc(vc),
    .hbl_delay(hbl),
    .vbl(vbl),
    .hsync(hsync),
    .vsync(vsync),
    .crtc_ready(crtc_ready),
    .refresh_q(vt_refresh),
    .hs_offset_q(vt_hs_offset),
    .vs_offset_q(vt_vs_offset)
);

// new_vmode (hps_io): the MiSTer re-reads the video timing 15 frames after a toggle (sys/hps_io.sv 1004-1018) and from it sets
// the S-Video/composite colour clock and, with Direct Video, the picture position it sends to the scaler (Main_MiSTer 75bce761
// video.cpp set_yc_mode, spd_config_update). It toggles when the output changes: the Refresh Rate as the game's timing takes it
// at a frame end and, with Direct Video, the sync offsets it takes there. The originals toggled on the OSD bit, before the
// change (a frame or more while a save state holds it, and the frame hps_io counts is then part of each rate), and not for
// the offsets.
reg [8:0] vmode_l = 9'd0;
wire [8:0] vmode = { vt_refresh, vt_hs_offset & {4{direct_video}}, vt_vs_offset & {4{direct_video}} };
always @(posedge clk_sys) begin
    vmode_l <= vmode;
    if ( vmode != vmode_l ) new_vmode <= ~new_vmode;
end

// idle raster (ToaplanV25 model): the board's own timing on a free-running enable, shown black from start-up through ROM
// loads until the game has set its CRTC, so the OSD and the MiSTer see a raster; the game's timing is untouched
wire       idle_282 = ( pcb == pcb_out_zone_conv || pcb == pcb_out_zone || pcb == pcb_rally_bike || dw8 );
reg  [3:0] idle_div = 4'd0;
reg        idle_ce_pix = 1'b0;   // one clk after idle_cen, as clk_7M after ce_vid
wire       idle_cen = ( idle_div == 4'd0 );
always @(posedge clk_sys) begin
    idle_div <= ( idle_div == 4'd9 ) ? 4'd0 : idle_div + 4'd1;
    idle_ce_pix <= idle_cen;
end

wire idle_hbl, idle_vbl, idle_hs, idle_vs;
video_timing idle_timing (
    .clk(clk_sys),
    .cen(idle_cen),
    .reset(RESET),
    .crtc0( 16'h41E0 ),                               // the games' CRTC words (DEV_NOTES A7)
    .crtc1( idle_282 ? 16'h2E1E : 16'h2717 ),
    .crtc2( idle_282 ? 16'h148C : 16'h0E86 ),
    .boot_raster(1'b0),
    .hs_offset(hs_offset),
    .vs_offset(vs_offset),
    .refresh_mod(refresh_mod),
    .refresh_hold(1'b0),
    .hc(),
    .vc(),
    .hbl_delay(idle_hbl),
    .vbl(idle_vbl),
    .hsync(idle_hs),
    .vsync(idle_vs),
    .crtc_ready(),
    .refresh_q(),
    .hs_offset_q(),
    .vs_offset_q()
);

reg idle_show = 1'b1;   // set by reset; cleared at the game's first frame start with its CRTC totals set (below the CRTC)

// PAUSE SYSTEM
wire    pause_req;   // the pause module's request (button, OSD)
reg     pause_req_q = 1'b0;
always @(posedge clk_sys) pause_req_q <= pause_req;
// the machine stops once the OPL2 has halted (at its idle point, within one sample) and resumes one clock after it, so the
// CPUs, the DSP and the OPL2 each lose the same clocks and a pause leaves their relative timing as it was
wire    pause_cpu = ( pause_req | pause_req_q ) & ss_opl_frozen;
wire    hs_pause = 1'b0;   // high scores never pause (rtl/hiscore.sv uses work RAM port B)

// 8 bits per colour, 70MHz sys clk
pause #(8,8,8,70) pause
(
    .clk_sys(clk_sys),
    .reset(reset),
    .user_button(b_pause),
    .pause_request(hs_pause),
    .options(status[21:20]),
    .pause_cpu(pause_req),
    .OSD_STATUS(OSD_STATUS),
    .r(rgb[23:16]),
    .g(rgb[15:8]),
    .b(rgb[7:0]),
    .rgb_out(rgb_pause_out)
);

wire [23:0] rgb_pause_out;

arcade_video #(320,24) arcade_video
(
        .*,

        .clk_video(clk_sys),
        .ce_pix( idle_show ? idle_ce_pix : dw8 ? dw_cen7 : clk_7M ),   // board 8: Arcade-DemonsWorld.sv 630

        .RGB_in( ( idle_show || ioctl_rom_download ) ? 24'd0 : rgb_pause_out ),   // black while a ROM downloads, as the originals (PLAN 7.6); every board dims

        .HBlank( idle_show ? idle_hbl : hbl ),
        .VBlank( idle_show ? idle_vbl : vbl ),
        .HSync( idle_show ? idle_hs : hsync ),
        .VSync( idle_show ? idle_vs : vsync ),

        .fx(scan_lines)
);

wire        sr_ddram_we;
wire  [7:0] sr_ddram_be;
wire [28:0] sr_ddram_addr;
wire [63:0] sr_ddram_din;

// BUSY tied 0: screen_rotate never looks at it (sys/arcade_video.v); its writes wait in ddram_arb
screen_rotate screen_rotate (.*, .DDRAM_CLK(), .DDRAM_BUSY(1'b0), .DDRAM_BURSTCNT(),
    .DDRAM_ADDR(sr_ddram_addr), .DDRAM_DIN(sr_ddram_din), .DDRAM_BE(sr_ddram_be), .DDRAM_WE(sr_ddram_we), .DDRAM_RD());

// DDRAM shared by screen_rotate, the SCU sprite ROM and the save stream (rtl/t1_ss.sv)
wire        scu_m_rd, scu_m_we, scu_m_busy, scu_m_dout_ready;
wire  [7:0] scu_m_burstcnt, scu_m_be;
wire [28:0] scu_m_addr;
wire [63:0] scu_m_din;
wire        ddr_arb_overflow;   // sticky; OSD info line 15

assign DDRAM_CLK = clk_sys;

ddram_arb ddram_arb
(
    .clk( clk_sys ),
    .reset( RESET ),

    .rot_we( sr_ddram_we ),
    .rot_addr( sr_ddram_addr ),
    .rot_din( sr_ddram_din ),
    .rot_be( sr_ddram_be ),

    .scu_rd( scu_m_rd ),
    .scu_we( scu_m_we ),
    .scu_addr( scu_m_addr ),
    .scu_din( scu_m_din ),
    .scu_be( scu_m_be ),
    .scu_burstcnt( scu_m_burstcnt ),
    .scu_busy( scu_m_busy ),
    .scu_dout_ready( scu_m_dout_ready ),

    .ss_rd( ss_ddr_rd ),
    .ss_we( ss_ddr_we ),
    .ss_addr( ss_ddr_addr ),
    .ss_din( ss_ddr_din ),
    .ss_be( ss_ddr_be ),
    .ss_burstcnt( ss_ddr_burstcnt ),
    .ss_busy( ss_ddr_busy ),
    .ss_dout_ready( ss_ddr_dout_ready ),

    .ddr_busy( DDRAM_BUSY ),
    .ddr_dout_ready( DDRAM_DOUT_READY ),
    .ddr_burstcnt( DDRAM_BURSTCNT ),
    .ddr_addr( DDRAM_ADDR ),
    .ddr_din( DDRAM_DIN ),
    .ddr_be( DDRAM_BE ),
    .ddr_we( DDRAM_WE ),
    .ddr_rd( DDRAM_RD ),

    .overflow( ddr_arb_overflow )
);

wire bcu_flip_cs;
wire fcu_flip_cs;

// rally bike SCU (rtl/scu.sv): sprite RAM select and read data, sprite line buffer port A
wire        scu_ram_cs;
wire [15:0] scu_ram_dout;
wire        scu_fb_w;
wire  [9:0] scu_fb_addr_w;
wire [15:0] scu_fb_din;

// flip is done in the rendering so leave screen_rotate flip off
wire flip = 0;

reg tile_flip;
reg sprite_flip;

//assign vc = vcx - vs_offset;

// ===============================================================
// 68000 CPU
// ===============================================================

// clock generation
reg  fx68_phi1 = 0;
wire fx68_phi2 = !fx68_phi1;

// phases for 68k clock: one toggle per enable, so a pause holding clk_10M high cannot repeat a phase
always @(posedge clk_sys) begin
    if ( reset ) begin   // boot alignment (Phase 8): phi2 first after the release
        fx68_phi1 <= 1'b0;
    end else if ( ce_68k == 1 ) begin
        fx68_phi1 <= ~fx68_phi1;
    end else if ( ss_phi_flip ) begin   // restore, in reset: the saved phase (Phase 7.1)
        fx68_phi1 <= ~fx68_phi1;
    end
end

// board 8 phases: late enables on dw_clk_10M, withheld while the DSP holds the bus (Arcade-DemonsWorld.sv 683-699)
reg fx68_phase = 1'b0;
reg cpu_halt_by_dsp;
wire fx68_cpu_enable = !cpu_halt_by_dsp && !ss_hold68;   // and the save hold

always @(posedge clk_sys) begin
    if (reset) begin
        fx68_phase <= 1'b0;
    end else if (dw_clk_10M == 1'b1 && fx68_cpu_enable) begin
        fx68_phase <= ~fx68_phase;
    end
end

wire dw_phi1 = dw_clk_10M & ~fx68_phase & fx68_cpu_enable;
wire dw_phi2 = dw_clk_10M &  fx68_phase & fx68_cpu_enable;
wire fx68_en2 = dw8 ? dw_phi2 : ( ce_68k & fx68_phi2 );   // enPhi2 (save states: E-counter mirror)

// CPU outputs
wire cpu_rw;        // Read = 1, Write = 0
wire cpu_as_n;      // Address strobe
wire cpu_lds_n;     // Lower byte strobe
wire cpu_uds_n;     // Upper byte strobe
wire [2:0]cpu_fc;   // Processor state
wire cpu_reset_n_o; // Reset output signal
wire cpu_as_n_b = cpu_as_n | ss_as_mask;   // AS as the board sees it: masked through a restore (Phase 7.1)

// CPU busses
wire [15:0] cpu_dout;
wire [23:0] cpu_a /* synthesis keep */;
reg  [15:0] cpu_din;

// CPU inputs
reg  dtack_n;    // Data transfer ack (always ready)
reg  ipl1_n = 1'b1;   // Fire Shark only (Vimana 58ece46); 1 on every other board
reg  ipl2_n;
reg  ipl1_n_nx, ipl2_n_nx;   // IPL as the 68000 would see it after this edge (it changes on any clk_sys edge)

// board 8 writes: a real bus cycle on its own enable, not during a DSP hold (Arcade-DemonsWorld.sv 721-723)
wire cpu_bus_write_safe = !cpu_rw && !cpu_as_n_b && (!cpu_uds_n || !cpu_lds_n);
wire cpu_write_strobe = dw_clk_10M && cpu_bus_write_safe && fx68_cpu_enable;

wire reset_n;
reg  reset_z80_n;
wire sound_reset_n = ~reset & reset_n & reset_z80_n;   // board 8 Z80 and OPL2 reset (Arcade-DemonsWorld.sv 727)
wire vpa_n = ~ ( cpu_lds_n == 0 && cpu_fc == 3'b111 );    // from outzone schematic

assign cpu_a[0] = reset;    // debug hack odd memory address should cause cpu exception

cc_shifter cc_reset (
    .clk_out(clk_sys),
    .cen( dw8 ? 1'b1 : ( ce_68k | reset ) ),   // board 8: raw clk_sys (Arcade-DemonsWorld.sv 734-738); every clock in reset (Phase 8)
    .i( reset_z80_n ),
    .o(reset_n)
);

fx68k fx68k (
    // input
    .clk( clk_sys ),
    .HALTn(1'b1),
    .enPhi1( dw8 ? dw_phi1 : ( ce_68k & fx68_phi1 ) ),   // board 8: Arcade-DemonsWorld.sv 744-745
    .enPhi2( dw8 ? dw_phi2 : ( ce_68k & fx68_phi2 ) ),
    .extReset(reset | ss_rst68),   // restore: reset with served vectors (Phase 7.1)
    .pwrUp(reset | ss_rst68),

    // output
    .eRWn(cpu_rw),
    .ASn( cpu_as_n),
    .LDSn(cpu_lds_n),
    .UDSn(cpu_uds_n),
//    .E(cpu_E),
//    .VMAn(),
    .FC0(cpu_fc[0]),
    .FC1(cpu_fc[1]),
    .FC2(cpu_fc[2]),
//    .BGn(),
    .oRESETn(cpu_reset_n_o),
    .oHALTEDn(),

    // input
    .VPAn( vpa_n ),
    .DTACKn(dtack_n | ss_dwait ),   // restore and save: E-counter wait states (Phase 7.1)
    .BERRn(1'b1),
    .BRn(1'b1),
    .BGACKn(1'b1),

    .IPL0n( ~ss_ipl7 ),   // save: level 7 (Phase 7.1)
    .IPL1n( ipl1_n_nx & ~ss_ipl7 ),
    .IPL2n( ( dw8 ? ipl2_n : ipl2_n_nx ) & ~ss_ipl7 ),   // board 8 takes the register (Arcade-DemonsWorld.sv 772)

    // busses
    .iEdb(cpu_din),
    .oEdb(cpu_dout),
    .eab(cpu_a[23:1])
);

always @ (posedge clk_sys) begin
    if ( pcb == pcb_rally_bike ) begin
        // rally bike (RallyBike c590890 Arcade-RallyBike.sv 542-559); shared RAM upper byte 0 (rb:564)
        if ( clk_10M == 1 ) begin
            dtack_n <= ( prog_rom_cs & ~ss_serve ) ? ( !prog_rom_data_valid | rb_w34 ) : z80_bus_wait;
            cpu_din <= ss_serve ? ss_serve_data :   // save: vector and handler (Phase 7.1)
                prog_rom_cs ? prog_rom_data :
                ram_cs ? ram_dout :
                tile_palette_cs ?  tile_palette_cpu_dout :
                sprite_palette_cs ?  sprite_palette_cpu_dout :
                scu_ram_cs ? scu_ram_dout :
                tile_ofs_cs ? curr_tile_ofs :
                sprite_ofs_cs ? curr_sprite_ofs :
                shared_ram_cs ? { 8'h00, cpu_shared_dout[7:0] } :
                tile_attr_cs ? ( cpu_tile_dout_attr | { 4'b0, cpu_tile_dout_attr[15:12], cpu_tile_dout_attr[5:4], 6'b0 } ) :
                tile_num_cs ? cpu_tile_dout_num :
                vblank_cs ? { 15'b0, vbl } :
                int_en_cs ? { 15'b0, int_en } :
                16'hffff;
        end
    end else if ( dw8 ) begin
        // demon's world: reset, then its own enable; keeps sampling during a DSP hold (Arcade-DemonsWorld.sv 780-809)
        if (reset) begin
            dtack_n <= 1'b1;
            cpu_din <= 16'd0;
        end else if (dw_clk_10M == 1'b1) begin
            // tell 68k to wait for valid data. 0=ready 1=wait
            // always ack when it's not program rom
            dtack_n <= ( prog_rom_cs & ~ss_serve ) ? !prog_rom_data_valid : 1'b0;

            // select cpu data input based on what is active
            cpu_din <= ss_serve ? ss_serve_data :
                prog_rom_cs ? prog_rom_data :
                ram_cs ? ram_dout :
                tile_palette_cs ?  tile_palette_cpu_dout :
                sprite_palette_cs ?  sprite_palette_cpu_dout :
                shared_ram_cs ? cpu_shared_dout :
                tile_ofs_cs ? curr_tile_ofs :
                sprite_ofs_cs ? curr_sprite_ofs :
                tile_attr_cs ? cpu_tile_dout_attr :
                tile_num_cs ? cpu_tile_dout_num :
                sprite_0_cs ? sprite_0_dout :
                sprite_1_cs ? sprite_1_dout :
                sprite_2_cs ? sprite_2_dout :
                sprite_3_cs ? sprite_3_dout :
                sprite_size_cs ? sprite_size_cpu_dout :
                frame_done_cs ? { 16 { vbl } } : // get vblank state
                vblank_cs ? { 15'b0, vbl } :
                int_en_cs ? 16'hffff :
                16'd0;
        end
    end else if ( clk_10M == 1 && !( reset && ( pcb == pcb_vimana || pcb == pcb_fireshark ) ) ) begin
        // boards 0-6; vimana, fire shark held in reset (Vimana 58ece46 Arcade-Vimana.sv 596-662)
        // tell 68k to wait for valid data. 0=ready 1=wait
        // always ack when it's not program rom
        dtack_n <= ( prog_rom_cs & ~ss_serve ) ? !prog_rom_data_valid : z80_bus_wait;
        // add dsp_ctrl_cs to cpu_din
        // select cpu data input based on what is active
        cpu_din <= ss_serve ? ss_serve_data :
            prog_rom_cs ? prog_rom_data :
            ram_cs ? ram_dout :
            tile_palette_cs ?  tile_palette_cpu_dout :
            sprite_palette_cs ?  sprite_palette_cpu_dout :
            shared_ram_cs ? cpu_shared_dout :
            tile_ofs_cs ? curr_tile_ofs :
            sprite_ofs_cs ? curr_sprite_ofs :
            tile_attr_cs ? cpu_tile_dout_attr :
            tile_num_cs ? cpu_tile_dout_num :
            sprite_0_cs ? sprite_0_dout :
            sprite_1_cs ? sprite_1_dout :
            sprite_2_cs ? sprite_2_dout :
            sprite_3_cs ? sprite_3_dout :
            sprite_size_cs ? sprite_size_cpu_dout :
            // fire shark inputs on the 68000; the m68_* selects are 0 on other boards (rtl/chip_select.v)
            m68_p1_cs ? { 8'h00, p1[7:0] } :
            m68_p2_cs ? { 8'h00, p2[7:0] } :
            m68_dswa_cs ? { 8'h00, z80_dswa[7:0] } :
            m68_dswb_cs ? { 8'h00, z80_dswb[7:0] } :
            m68_system_cs ? { 8'h00, system[7:0] } :
            m68_tjump_cs ? { 8'h00, 1'b1, z80_tjump[6:0] } :
            frame_done_cs ? { ( pcb == pcb_fireshark ) ? 15'b0 : { 15 { vbl } }, vbl } : // get vblank state; fire shark upper bits 0
            vblank_cs ? { 15'b0, vbl } :
            int_en_cs ? 16'hffff :
            16'd0;
    end
end

// ===============================================================
// Demon's World TMS32010 protection DSP (board 8): IKA32010 and its host bridge
// ===============================================================

reg         tms_reset;
reg   [7:0] tms_reset_count;
reg         dsp_rom_loaded;
reg         dsp_active;

// IKA32010 reset on clk_sys, held 50 clocks after reset (Arcade-DemonsWorld.sv 820-831)
always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        tms_reset_count <= 0;
        tms_reset <= 1 ;
    end else begin
        if ( tms_reset_count < 50 ) begin
            tms_reset_count <= tms_reset_count + 1;
        end else begin
            tms_reset <= 0 ;
        end
        if ( ss_rg_we && ss_rg_a == 5'd18 ) tms_reset <= ss_rg_d[13];   // restore (Phase 7.1)
        if ( ss_rg_we && ss_rg_a == 5'd22 ) tms_reset_count <= ss_rg_d[15:8];
    end
end

wire [11:0] tms_addr ;
reg  [15:0] tms_din ;
wire [15:0] tms_dout ;
wire        tms_we_n;
wire        tms_den_n;
wire        tms_men_n;
reg         tms_bio;        // active-low BIO_N value driven by DSP port 3
reg         tms_int_n;
wire [11:0] tms_rom_addr ;
wire [15:0] tms_rom_dout ;

// rtl/dw/demonwld_ika32010_dsp.sv; CLKIN at the board's 14 MHz (the standalone ran it 4x) (Arcade-DemonsWorld.sv 833-860)
wire        dsp_en = dsp_rom_loaded && dsp_active && !ss_dsp_frz && !pause_cpu;   // a save, restore or pause freezes it (PLAN 7.8 M3)
wire [15:0] dsp_ss_q;
demonwld_ika32010_dsp dsp
(
    .CLK(clk_sys),
    .RST_N(~reset),
    .EN(dsp_en),

    .CE_F(dw_clk_14M),         // Phased clocks for chip enable

    .RS_N(~tms_reset),  // (RS) Reset for initializing the device
    .INT_N(tms_int_n),  // (INT) External interrupt input
    .BIO_N(tms_bio),  // (BIO_N) active-low external polling input

    .A(tms_addr),
    .DI(tms_din),
    .DO(tms_dout),

    .PC(tms_rom_addr),
    .ROM_Q(tms_rom_dout),

    .WE_N(tms_we_n),        // (WE) output data valid for OUT instruction
    .DEN_N(tms_den_n),      // (DEN) data enable for IN instruction
    .MEN_N(tms_men_n),      // (MEN) program/data memory read

    .SS_FRZ(ss_dsp_frz),    // state port (chunk 12)
    .SS_EN(ss_dsp_en),
    .SS_WE(ss_dsp_we),
    .SS_A(ss_dsp_a),
    .SS_D(ss_dsp_d),
    .SS_Q(dsp_ss_q)
);

// host bridge: port 0 segment/address, port 1 data, port 3 BIO and release (Arcade-DemonsWorld.sv 870-916)
reg  [2:0]  dsp_host_seg;
reg         dsp_execute;
reg         dsp_halt_released;
reg  [2:0]  dsp_int_delay;
wire [15:0] shared_dsp_ram_dout;
reg  [15:0] shared_dsp_ram_din;
reg  [13:0] shared_dsp_ram_addr;
reg         shared_dsp_ram_w;
reg         shared_dsp_sprite_w;
reg         shared_dsp_palette_w;

wire        dsp_host_main_selected    = (dsp_host_seg == 3'h3);
wire        dsp_host_sprite_selected  = (dsp_host_seg == 3'h4);
wire        dsp_host_palette_selected = (dsp_host_seg == 3'h5);
wire [7:0]  shared_dsp_sprite_slot    = shared_dsp_ram_addr[9:2];
wire [1:0]  shared_dsp_sprite_word    = shared_dsp_ram_addr[1:0];
wire [9:0]  shared_dsp_palette_addr   = shared_dsp_ram_addr[9:0];
wire        shared_dsp_palette_tile   = shared_dsp_ram_addr[10];
wire [15:0] shared_dsp_sprite_dout =
    (shared_dsp_sprite_word == 2'd0) ? sprite_0_dout :
    (shared_dsp_sprite_word == 2'd1) ? sprite_1_dout :
    (shared_dsp_sprite_word == 2'd2) ? sprite_2_dout :
                                       sprite_3_dout;
wire [15:0] shared_dsp_palette_dout =
    shared_dsp_palette_tile ? tile_palette_cpu_dout : sprite_palette_cpu_dout;
wire [15:0] demon_dsp_port1_din_mux =
    dsp_host_main_selected    ? shared_dsp_ram_dout :
    dsp_host_sprite_selected  ? shared_dsp_sprite_dout :
    dsp_host_palette_selected ? shared_dsp_palette_dout :
                                16'd0;
wire        demon_tms_we_raw       = (tms_we_n == 1'b0);
wire        demon_tms_den_raw      = (tms_den_n == 1'b0);
wire [2:0]  demon_tms_port         = tms_addr[2:0];
wire        demon_tms_port_wr      = demon_tms_we_raw;
wire        demon_tms_port_rd      = demon_tms_den_raw;
wire        demon_tms_port1_wr     = demon_tms_port_wr && (demon_tms_port == 3'h1);
wire        demon_tms_port1_rd     = demon_tms_port_rd && (demon_tms_port == 3'h1);
wire        demon_tms_port3_wr     = demon_tms_port_wr && (demon_tms_port == 3'h3);
wire        dsp_host_sprite_access =
    (dsp_active && dsp_host_sprite_selected && demon_tms_port1_rd) | shared_dsp_sprite_w;
wire        dsp_host_palette_access =
    (dsp_active && dsp_host_palette_selected && demon_tms_port1_rd) | shared_dsp_palette_w;
wire        demon_dsp_execute_set  =
    demon_tms_port1_wr && dsp_host_main_selected &&
    (shared_dsp_ram_addr[12:0] <= 13'd1) && (tms_dout == 16'd0);
wire        demon_tms_bio_release = demon_tms_port3_wr && (tms_dout == 16'd0);
wire        demon_dsp_release_now = demon_tms_bio_release && dsp_execute;
// DSP writes to sprite RAM words 0-3 (Arcade-DemonsWorld.sv 1392-1395)
wire        shared_dsp_sprite_word0_w = shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd0);
wire        shared_dsp_sprite_word1_w = shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd1);
wire        shared_dsp_sprite_word2_w = shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd2);
wire        shared_dsp_sprite_word3_w = shared_dsp_sprite_w && (shared_dsp_sprite_word == 2'd3);

wire [15:0] cpu_shared_dout;
wire  [7:0] z80_shared_dout;

wire [15:0] z80_addr;
reg   [7:0] z80_din;
wire  [7:0] z80_dout;

wire z80_wr_n;
wire z80_rd_n;
reg  z80_wait_n;

wire IORQ_n;
wire MREQ_n;

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        z80_wait_n <= 0;
    end else if ( ( dw8 ? dw_clk_3_5M : clk_3_5M ) == 1 ) begin   // board 8: Arcade-DemonsWorld.sv 939-941
        z80_wait_n <= 1;
        if ( ioctl_rom_download ) begin
            // wait while ROM data downloads (index 0 only, PLAN 7.4)
            z80_wait_n <= 0;
        end
        if ( z80_rd_n == 0 ) begin
            // one chain, every board; latch and status as vimana, fire shark (Vimana 58ece46 Arcade-Vimana.sv 721-756)
            if ( sound_rom_1_cs ) begin
                z80_din <= sound_rom_1_data;   // block RAM, always valid
            end else if ( sound_ram_1_cs ) begin
                z80_din <= z80_shared_dout;
            end else if ( z80_p1_cs ) begin
                z80_din <= p1;
            end else if ( z80_p2_cs ) begin
                z80_din <= p2;
            end else if ( z80_dswa_cs ) begin
                z80_din <= z80_dswa;
            end else if ( z80_dswb_cs ) begin
                z80_din <= ( pcb == pcb_vimana ) ? ~z80_dswb : z80_dswb;   // vimana: port a inverted
            end else if ( z80_tjump_cs ) begin
                z80_din <= ( pcb == pcb_vimana ) ? ( 8'hc0 | ~z80_tjump ) : z80_tjump;   // vimana: port g
            end else if ( z80_system_cs ) begin
                z80_din <= system;
            end else if ( z80_sound0_cs ) begin
                z80_din <= opl_dout;
            end else if ( sound_latch_r_cs ) begin
                z80_din <= sound_latch ;
            end else if ( sound_status_cs ) begin
                z80_din <= sound_latch_set ? 8'hff : 8'h00 ;
            end else begin
                z80_din <= 8'h00;
            end
        end
    end
end

// vimana, fire shark sound latch: one block, the Z80 done write last as in Vimana 58ece46 (Arcade-Vimana.sv 708-711, 763-766)
reg sound_latch_set;
reg [7:0] sound_latch ;

always @ (posedge clk_sys) begin
    if ( reset == 0 ) begin
        if ( clk_10M == 1 && cpu_rw == 0 && sound_latch_w_cs ) begin
            sound_latch <= cpu_dout[7:0];
            sound_latch_set <= 1;
        end
        if ( clk_3_5M == 1 && z80_wr_n == 0 && !( z80_sound0_cs | z80_sound1_cs ) && sound_done_cs ) begin
            sound_latch <= z80_dout ;
            sound_latch_set <= 0;
        end
        if ( ss_rg_we && ss_rg_a == 5'd16 ) sound_latch_set <= ss_rg_d[10];   // restore (Phase 7.1)
        if ( ss_rg_we && ss_rg_a == 5'd17 ) sound_latch <= ss_rg_d[7:0];
    end
end

wire [7:0] opl_dout;
wire opl_irq_n;
wire [31:0] opl_ss_q;   // save states: opl2_fpga state port read data (chunk 3)

assign AUDIO_S = 1'b1;

// YM3812 and audio chain (rtl/t1_opl.sv)
t1_opl t1_opl (
    .clk_sys        ( clk_sys        ),
    .CLK_AUDIO      ( CLK_AUDIO      ),
    .reset          ( reset          ),
    .reset_n        ( dw8 ? sound_reset_n : reset_n ),   // board 8 ic_n (Arcade-DemonsWorld.sv 984)
    .dw_gain        ( dw8            ),
    .level          ( status[44:43]  ),
    .pause_cpu      ( pause_req      ),   // output muted at once
    .z80_sound0_cs  ( z80_sound0_cs  ),
    .z80_sound1_cs  ( z80_sound1_cs  ),
    .z80_rd_n       ( z80_rd_n       ),
    .z80_wr_n       ( z80_wr_n       ),
    .z80_dout       ( z80_dout       ),
    .opl_dout       ( opl_dout       ),
    .opl_irq_n      ( opl_irq_n      ),
    .ss_halt        ( ss_opl_halt | pause_req ),   // a pause halts it too
    .ss_frozen      ( ss_opl_frozen  ),
    .ss_a           ( ss_ram_a[8:0]  ),
    .ss_we          ( ss_ram_we[3]   ),
    .ss_d           ( ss_ram_d[31:0] ),
    .ss_q           ( opl_ss_q       ),
    .AUDIO_L        ( AUDIO_L        ),
    .AUDIO_R        ( AUDIO_R        )
);

wire         z80_rst_n = ~ss_zrst & ( dw8 ? sound_reset_n :   // demon's world: Arcade-DemonsWorld.sv 1062; restore reset
                  ( pcb == pcb_vimana || pcb == pcb_fireshark ) ? ( reset_n & reset_z80_n ) : reset_n );   // vimana, fire shark: Arcade-Vimana.sv 851
wire         z80_m1_n, z80_halt_n;   // save-state park point (Phase 7.1)
wire         z80_busrq_n, z80_busak_n, z80_bus_wait;   // out zone, rally bike: 68000 access to Z80 RAM by bus request
wire [211:0] z80_reg;
wire         z80_z180 = ( pcb == pcb_vimana || pcb == pcb_fireshark );   // HD647180X: T80 in HD64180 states (PHASE7_HD64180_TIMING.md)
wire         z18_cen, z18_wait_n, z18_mce, ss_zhd_we;   // HD647180X waits and refresh (rtl/hd647180_bus.sv)
wire  [15:0] z18_st, ss_zhd;

hd647180_bus z18 (
    .clk        ( clk_sys ),
    .en         ( z80_z180 ),
    .rst        ( ~( reset_n & reset_z80_n ) ),   // the MCU reset, not the save state hold
    .cen_p      ( clk_3_5M ),
    .m1_n       ( z80_m1_n ),
    .mreq_n     ( MREQ_n ),
    .iorq_n     ( IORQ_n ),
    .wr_n       ( z80_wr_n ),
    .a          ( z80_addr ),
    .dout       ( z80_dout ),
    .mce        ( z18_mce ),
    .cen_t80    ( z18_cen ),
    .wait_n     ( z18_wait_n ),
    .st         ( z18_st ),
    .st_we      ( ss_zhd_we ),
    .st_d       ( ss_zhd )
);

T80pa u_cpu(
    .RESET_n    ( z80_rst_n ),
    .CLK        ( clk_sys ),
    .CEN_p      ( dw8 ? dw_clk_3_5M : z18_cen ),      // board 8: Arcade-DemonsWorld.sv 1064-1065; boards 5/6: refresh holds
    .CEN_n      ( dw8 ? ~dw_clk_3_5M : ~clk_3_5M ),

    .WAIT_n     ( z80_wait_n & z18_wait_n ), // don't wait if data is valid or rom access isn't selected; boards 5/6: HD647180X waits
    .INT_n      ( opl_irq_n ),  // opl timer
    .NMI_n      ( 1'b1 ),
    .BUSRQ_n    ( z80_busrq_n ),
    .RD_n       ( z80_rd_n ),
    .WR_n       ( z80_wr_n ),
    .A          ( z80_addr ),
    .DI         ( z80_din  ),
    .DO         ( z80_dout ),
    // unused
    .R800_mode  ( 1'b0     ),
    .DIRSet     ( ss_dirset ),   // restore: the saved REG (Phase 7.1)
    .DIR        ( ss_zdir   ),
    .OUT0       ( 1'b0     ),
    .RFSH_n     (),
    .IORQ_n     ( IORQ_n ),
    .M1_n       ( z80_m1_n ),
    .BUSAK_n    ( z80_busak_n ),
    .HALT_n     ( z80_halt_n ),
    .MREQ_n     ( MREQ_n ),
    .REG        ( z80_reg ),
    .Z180       ( z80_z180 ),
    .Z_MCE      ( z18_mce )
);

// Chip select mux
wire prog_rom_cs;
wire scroll_ofs_x_cs;
wire scroll_ofs_y_cs;
wire ram_cs;
wire vblank_cs;
wire int_en_cs;
wire crtc_cs;
wire tile_ofs_cs;
wire tile_attr_cs;
wire tile_num_cs;
wire scroll_cs;
wire shared_ram_cs;
wire frame_done_cs; // word
wire tile_palette_cs;
wire sprite_palette_cs;
wire sprite_ofs_cs;
wire sprite_cs; // *** offset needs to be auto-incremented
wire sprite_size_cs; // *** offset needs to be auto-incremented

wire z80_p1_cs;
wire z80_p2_cs;
wire z80_dswa_cs;
wire z80_dswb_cs;
wire z80_system_cs;
wire z80_tjump_cs;
wire z80_sound0_cs;
wire z80_sound1_cs;

// Vimana / Fire Shark selects
wire sound_latch_w_cs;
wire sound_latch_r_cs;
wire sound_status_cs;
wire sound_done_cs;
wire m68_p1_cs;
wire m68_p2_cs;
wire m68_dswa_cs;
wire m68_dswb_cs;
wire m68_system_cs;
wire m68_tjump_cs;

// Demon's World DSP control register, write only (rtl/chip_select.v)
wire dsp_ctrl_cs;

chip_select cs (.*, .cpu_as_n( cpu_as_n_b ));   // AS masked through a restore (Phase 7.1)

// out zone, rally bike: Z80 RAM select = BUSRQ/; DTACK after BUSAK/ and two Z80 clock edges (OZ-3 p3, RB-8 p2)
wire       zbr_brd = ( pcb == pcb_out_zone || pcb == pcb_rally_bike );
reg  [1:0] zbak_sr = 2'b00;
always @(posedge clk_sys) begin
    if ( z80_busak_n ) zbak_sr <= 2'b00;
    else if ( ce_z80 ) zbak_sr <= { zbak_sr[0], 1'b1 };
end
assign z80_busrq_n  = ~( zbr_brd && shared_ram_cs && !ss_serve );

// rally bike: ROM 3/4 (040000-07FFFF) DTACK through L17A/L17B on MCLK, one 68000 clock later (RB-7)
reg  [1:0] w34_n = 2'd0;
always @(posedge clk_sys) begin
    if ( !prog_rom_cs ) w34_n <= 2'd0;
    else if ( clk_10M && w34_n != 2'd3 ) w34_n <= w34_n + 2'd1;
end
wire       rb_w34 = ( pcb == pcb_rally_bike ) && prog_rom_cs && cpu_a[18] && w34_n < 2'd3;   // 3 ticks = one 68000 clock (19 -> 26 clk_sys AS low)
assign z80_bus_wait = zbr_brd && shared_ram_cs && !ss_serve && !zbak_sr[1];

wire sprite_0_cs      = ( curr_sprite_ofs[1:0] == 2'b00 ) & sprite_cs;
wire sprite_1_cs      = ( curr_sprite_ofs[1:0] == 2'b01 ) & sprite_cs;
wire sprite_2_cs      = ( curr_sprite_ofs[1:0] == 2'b10 ) & sprite_cs;
wire sprite_3_cs      = ( curr_sprite_ofs[1:0] == 2'b11 ) & sprite_cs;

wire reset_z80_cs;
wire sound_rom_1_cs   = ( MREQ_n == 0 && z80_addr <= 16'h7fff );
// vimana, fire shark: Z80 RAM 8000-FFFF (Arcade-Vimana.sv 924)
wire sound_ram_1_cs   = ( pcb == pcb_vimana || pcb == pcb_fireshark ) ? ( MREQ_n == 0 && z80_addr >= 16'h8000 && z80_addr <= 16'hffff ) :
                                                 ( MREQ_n == 0 && z80_addr >= 16'h8000 && z80_addr <= 16'h87ff );

reg int_en;
reg int_ack;

reg [1:0] vbl_sr;

// vblank interrupt on rising vbl; next state as a combinational copy, so the 68000 (on ce_68k) sees what it saw on clk_10M
always @ (*) begin
    ipl2_n_nx = ipl2_n;
    ipl1_n_nx = ipl1_n;
    if ( reset == 1 ) begin
        ipl2_n_nx = 1;
        ipl1_n_nx = 1;
    end else if ( pcb == pcb_vimana || pcb == pcb_fireshark ) begin
        // vimana, fire shark (Arcade-Vimana.sv 945-955): IPL1 at vblank end on fire shark, IACK releases both
        if ( vbl_sr == 2'b01 ) begin// rising edge
            ipl2_n_nx = ~int_en;
        end else if ( vbl_sr == 2'b10 ) begin
            if ( pcb == pcb_fireshark ) begin
                ipl1_n_nx = 0;
            end
        end else if ( int_ack == 1 ) begin
            ipl2_n_nx = 1;
            ipl1_n_nx = 1;
        end
    end else if ( dw8 ) begin
        // demon's world: held until software clears int_en; no IACK or vblank-end release (Arcade-DemonsWorld.sv 1150-1154)
        if (!int_en) ipl2_n_nx = 1'b1;
        else if (vbl_sr == 2'b01) ipl2_n_nx = 1'b0;
    end else begin
        if ( vbl_sr == 2'b01 ) begin// rising edge
            ipl2_n_nx = ~int_en;
        end else if ( int_ack == 1 || vbl_sr == 2'b10 ) begin
            ipl2_n_nx = 1;
        end
    end
end

always @ (posedge clk_sys ) begin
    if ( !ss_irq_frz ) begin   // frozen through a save (Phase 7.1)
        ipl2_n <= ipl2_n_nx;
        ipl1_n <= ipl1_n_nx;
    end
    if ( reset == 1 ) begin
        int_ack <= 0;
        vbl_sr <= 2'b00;   // every board, as board 8 (Arcade-DemonsWorld.sv 1147)
    end else if ( !ss_irq_frz ) begin
        vbl_sr <= { vbl_sr[0], vbl };
        if ( clk_10M == 1 ) begin
            int_ack <= ( cpu_as_n_b == 0 ) && ( cpu_fc == 3'b111 ); // cpu acknowledged the interrupt
        end
    end
    if ( !reset && ss_rg_we && ss_rg_a == 5'd16 ) begin   // restore (Phase 7.1), frozen until the release
        ipl1_n <= ss_rg_d[8]; ipl2_n <= ss_rg_d[7]; vbl_sr <= ss_rg_d[6:5]; int_ack <= ss_rg_d[4];
    end
end

reg [15:0] scroll_x [3:0];
reg [15:0] scroll_y [3:0];

reg [15:0] scroll_x_latch [3:0];
reg [15:0] scroll_y_latch [3:0];

reg inc_sprite_ofs;

reg [15:0] crtc[4];

// DSP start command: one event per 68000 write transaction (Arcade-DemonsWorld.sv 1168-1179)
wire demon_dsp_ctrl_write_active = cpu_bus_write_safe && dsp_ctrl_cs;
reg  demon_dsp_ctrl_write_active_d;
always @(posedge clk_sys) begin
    if (reset) demon_dsp_ctrl_write_active_d <= 1'b0;
    else if (ss_rg_we && ss_rg_a == 5'd18) demon_dsp_ctrl_write_active_d <= ss_rg_d[12];   // restore (Phase 7.1)
    else       demon_dsp_ctrl_write_active_d <= demon_dsp_ctrl_write_active;
end
wire demon_dsp_ctrl_write  = demon_dsp_ctrl_write_active && !demon_dsp_ctrl_write_active_d;
wire demon_dsp_start_cmd   = demon_dsp_ctrl_write && !cpu_dout[0];
wire demon_dsp_inhibit_cmd = demon_dsp_ctrl_write &&  cpu_dout[0];

// DSP bridge registers, reset on every board (boards 0-7 never read them) (Arcade-DemonsWorld.sv 1185-1198, 1222-1299)
always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        tms_int_n <= 1;
        tms_bio <= 1 ;
        tms_din <= 16'd0;
        cpu_halt_by_dsp <= 1'b0;
        dsp_active <= 1'b0;
        dsp_host_seg <= 3'd0;
        dsp_execute <= 1'b0;
        dsp_halt_released <= 1'b0;
        dsp_int_delay <= 3'd0;
        shared_dsp_ram_din <= 16'd0;
        shared_dsp_ram_addr <= 14'd0;
        shared_dsp_ram_w <= 1'b0;
        shared_dsp_sprite_w <= 1'b0;
        shared_dsp_palette_w <= 1'b0;
    end else begin
        if (dw_clk_14M_N && (dsp_int_delay != 3'd0)) begin
            dsp_int_delay <= dsp_int_delay - 3'd1;
        end
        shared_dsp_ram_w <= 1'b0;
        shared_dsp_sprite_w <= 1'b0;
        shared_dsp_palette_w <= 1'b0;

        if (demon_tms_port_rd) begin
            case (demon_tms_port)
                3'h1: tms_din <= demon_dsp_port1_din_mux;
                default: tms_din <= 16'd0;
            endcase
        end

        if (demon_tms_port_wr) begin
            case (demon_tms_port)
                3'h0: begin
                    dsp_host_seg <= tms_dout[15:13];
                    shared_dsp_ram_addr <= {1'b0, tms_dout[12:0]};
                end

                3'h1: begin
                    shared_dsp_ram_din <= tms_dout;
                    dsp_execute <= demon_dsp_execute_set;
                    case (dsp_host_seg)
                        3'h3: shared_dsp_ram_w <= 1'b1;
                        3'h4: shared_dsp_sprite_w <= 1'b1;
                        3'h5: shared_dsp_palette_w <= 1'b1;
                        default: begin
                        end
                    endcase
                end

                3'h3: begin
                    if (tms_dout[15]) begin
                        tms_bio <= 1'b1;
                    end else if (tms_dout == 16'd0) begin
                        tms_bio <= 1'b0;
                        if (dsp_execute) begin
                            cpu_halt_by_dsp <= 1'b0;
                            dsp_execute <= 1'b0;
                            dsp_halt_released <= 1'b1;
                        end
                    end
                end
            endcase
        end

        // DSP enable asserts INT after the board-clock settling interval and
        // holds the 68K until the port-3 BIO handshake completes.
        if (dsp_rom_loaded) begin
            if (demon_dsp_inhibit_cmd) begin
                tms_int_n <= 1'b1;
                dsp_active <= 1'b0;
                dsp_int_delay <= 3'd0;
            end else if (demon_dsp_start_cmd && !demon_dsp_release_now) begin
                dsp_active <= 1'b1;
                tms_int_n <= 1'b1;
                dsp_int_delay <= ( dsp_active || dsp_halt_released ) ? 3'd7 : 3'd3;   // after a call: INT high over one INT sample (4 CLKIN)
                cpu_halt_by_dsp <= 1'b1;
                dsp_halt_released <= 1'b0;
            end else if (dsp_active) begin
                tms_int_n <= (dsp_int_delay != 3'd0);
            end else begin
                tms_int_n <= 1'b1;
                dsp_int_delay <= 3'd0;
            end
        end else begin
            tms_int_n <= 1'b1;
            dsp_active <= 1'b0;
            dsp_int_delay <= 3'd0;
            cpu_halt_by_dsp <= 1'b0;
            dsp_halt_released <= 1'b0;
        end

        // release on the port-3 handshake only, so every start command holds the 68000 (was: the first after reset)
        if (demon_dsp_release_now) begin
            cpu_halt_by_dsp <= 1'b0;
        end

        if (ss_rg_we) begin   // restore (Phase 7.1): chunk 1 words 18-21, 23
            case (ss_rg_a)
                5'd18: { dsp_host_seg, dsp_int_delay, tms_int_n, tms_bio, cpu_halt_by_dsp, dsp_execute,
                         dsp_halt_released, dsp_active } <= ss_rg_d[11:0];
                5'd19: shared_dsp_ram_addr <= ss_rg_d[13:0];
                5'd20: shared_dsp_ram_din <= ss_rg_d;
                5'd21: tms_din <= ss_rg_d;
                5'd23: { shared_dsp_palette_w, shared_dsp_sprite_w, shared_dsp_ram_w } <= ss_rg_d[2:0];
                default: ;
            endcase
        end
    end
end

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        if ( pcb == pcb_vimana || pcb == pcb_fireshark ) begin
            // vimana, fire shark reset values (Arcade-Vimana.sv 600-601)
            int_en <= 1;
            reset_z80_n <= 1;
        end else if ( pcb == pcb_rally_bike ) begin
            // rally bike: SRST latch cleared by power-on reset (RB-9)
            int_en <= 0;
            reset_z80_n <= 0;
        end else if ( dw8 ) begin
            // demon's world reset values (Arcade-DemonsWorld.sv 1183-1184, 1199-1217)
            int_en <= 0;
            reset_z80_n <= 1;
            inc_sprite_ofs <= 1'b0;
            curr_tile_ofs <= 16'd0;
            curr_sprite_ofs <= 16'd0;
            scroll_ofs_x <= 16'd0;
            scroll_ofs_y <= 16'd0;
            scroll_x[0] <= 16'd0;
            scroll_x[1] <= 16'd0;
            scroll_x[2] <= 16'd0;
            scroll_x[3] <= 16'd0;
            scroll_y[0] <= 16'd0;
            scroll_y[1] <= 16'd0;
            scroll_y[2] <= 16'd0;
            scroll_y[3] <= 16'd0;
            crtc[0] <= 16'd0;
            crtc[1] <= 16'd0;
            crtc[2] <= 16'd0;
            crtc[3] <= 16'd0;
            tile_flip <= 1'b0;
            sprite_flip <= 1'b0;
        end else begin
            int_en <= 0;
            reset_z80_n <= 0;
        end
    end else if ( dw8 ) begin
        // demon's world: writes on its own strobe, the Z80 reset latch does not follow the 68000 reset pin (Arcade-DemonsWorld.sv 1219-1220, 1303-1363)
        if ( cpu_write_strobe ) begin
            if ( tile_ofs_cs ) begin
                curr_tile_ofs <= cpu_dout;
            end

            if ( int_en_cs ) begin
                int_en <= cpu_dout[0];
            end

            if ( crtc_cs ) begin
                crtc[ cpu_a[2:1] ] <= cpu_dout;
            end

            if ( bcu_flip_cs ) begin
                tile_flip <= cpu_dout[0];
            end

            if ( fcu_flip_cs ) begin
                sprite_flip <= cpu_dout[15];
            end

            if ( sprite_ofs_cs ) begin
                // mask out valid range
                curr_sprite_ofs <= { 6'b0, cpu_dout[9:0] };
            end

            if ( scroll_ofs_x_cs ) begin
                scroll_ofs_x <= cpu_dout;
            end

            if ( scroll_ofs_y_cs ) begin
                scroll_ofs_y <= cpu_dout;
            end

            // x layer values are even addresses
            if ( scroll_cs ) begin
                if ( cpu_a[1] == 0 ) begin
                    scroll_x[ cpu_a[3:2] ] <= cpu_dout[15:7];
                end else begin
                    scroll_y[ cpu_a[3:2] ] <= cpu_dout[15:7];
                end
            end

            // offset needs to be auto-incremented
            if ( sprite_cs | sprite_size_cs ) begin
                inc_sprite_ofs <= 1;
            end

            if ( reset_z80_cs ) begin
                // keep the Z80 reset line under 68K control so boot-time sound handshakes match
                reset_z80_n <= cpu_dout[0];
            end
        end

        // write lasts multiple cpu clocks so limit to one increment per write signal
        if ( inc_sprite_ofs == 1 && cpu_rw == 1 ) begin
            curr_sprite_ofs <= curr_sprite_ofs + 1;
            inc_sprite_ofs <= 0;
        end
    end else begin
        if ( pcb != 3 && pcb != 4 && pcb != pcb_rally_bike ) begin
            // if the pcb uses the 68k reset pin to drive the reset line
            reset_z80_n <= cpu_reset_n_o;
        end
        // write asserted and rising cpu clock
        if (  clk_10M == 1 && cpu_rw == 0 ) begin
            if ( tile_ofs_cs ) begin
                curr_tile_ofs <= cpu_dout;
            end
            if ( int_en_cs ) begin
                int_en <= cpu_dout[0];
            end
            if ( crtc_cs ) begin
                crtc[ cpu_a[2:1] ] <= cpu_dout;
            end
            if ( bcu_flip_cs ) begin
                tile_flip <= cpu_dout[0];
            end
            if ( fcu_flip_cs ) begin
                sprite_flip <= cpu_dout[15];
            end
            if ( sprite_ofs_cs ) begin
                // mask out valid range
                curr_sprite_ofs <= { 6'b0, cpu_dout[9:0] };
            end
            if ( scroll_ofs_x_cs ) begin
                scroll_ofs_x <= cpu_dout;
            end
            if ( scroll_ofs_y_cs ) begin
                scroll_ofs_y <= cpu_dout;
            end
            // x layer values are even addresses
            if ( scroll_cs ) begin
                if ( cpu_a[1] == 0 ) begin
                    scroll_x[ cpu_a[3:2] ] <= cpu_dout[15:7];
                end else begin
                    scroll_y[ cpu_a[3:2] ] <= cpu_dout[15:7];
                end
            end
            // offset needs to be auto-incremented
            if ( sprite_cs | sprite_size_cs ) begin
                inc_sprite_ofs <= 1;
            end
            if ( reset_z80_cs ) begin
                // the pcb writes to a latch to control the reset (rally bike K18A: D = DB0, RB-9)
                reset_z80_n <= cpu_dout[0];
            end
        end
        // write lasts multiple cpu clocks so limit to one increment per write signal
        if ( inc_sprite_ofs == 1 && cpu_rw == 1 ) begin
            curr_sprite_ofs <= curr_sprite_ofs + 1;
            inc_sprite_ofs <= 0;
        end
    end
    if ( !reset && ss_rg_we ) begin   // restore (Phase 7.1): chunk 1 words 0-17
        case ( ss_rg_a )
            5'd0, 5'd1, 5'd2, 5'd3: scroll_x[ ss_rg_a[1:0] ] <= ss_rg_d;
            5'd4, 5'd5, 5'd6, 5'd7: scroll_y[ ss_rg_a[1:0] ] <= ss_rg_d;
            5'd8:  scroll_ofs_x <= ss_rg_d;
            5'd9:  scroll_ofs_y <= ss_rg_d;
            5'd10: curr_tile_ofs <= ss_rg_d;
            5'd11: curr_sprite_ofs <= ss_rg_d;
            5'd12, 5'd13, 5'd14, 5'd15: crtc[ ss_rg_a[1:0] ] <= ss_rg_d;
            5'd16: { reset_z80_n, int_en, inc_sprite_ofs, sprite_flip, tile_flip } <= { ss_rg_d[9], ss_rg_d[3:0] };
            default: ;
        endcase
    end
end

assign crtc_nx0 = ( !reset && clk_10M && !cpu_rw && crtc_cs && cpu_a[2:1] == 2'd0 ) ? cpu_dout : crtc[0];
assign crtc_nx1 = ( !reset && clk_10M && !cpu_rw && crtc_cs && cpu_a[2:1] == 2'd1 ) ? cpu_dout : crtc[1];
assign crtc_nx2 = ( !reset && clk_10M && !cpu_rw && crtc_cs && cpu_a[2:1] == 2'd2 ) ? cpu_dout : crtc[2];

// the game's raster takes the outputs at its first frame start with the CRTC totals set
always @(posedge clk_sys) begin
    if ( reset )
        idle_show <= 1'b1;
    else if ( idle_show && ( dw8 ? dw_cen7 : ce_vid ) && crtc[0][7:0] != 8'd0 && crtc[2][7:0] != 8'd0 && hc == 9'd0 && vc == 9'd0 )
        idle_show <= 1'b0;
end

wire [15:0] ram_dout;
wire [9:0]  tile_palette_addr;
wire [15:0] tile_palette_cpu_dout;
wire [15:0] tile_palette_dout;

wire [9:0]  sprite_palette_addr;
wire [15:0] sprite_palette_cpu_dout;
wire [15:0] sprite_palette_dout;

reg [15:0] curr_tile_ofs;
reg [15:0] curr_sprite_ofs;

reg [15:0] scroll_ofs_x;
reg [15:0] scroll_ofs_y;

wire [15:0] cpu_tile_dout_attr;
wire [15:0] cpu_tile_dout_num;

wire [15:0] sprite_0_dout;
wire [15:0] sprite_1_dout;
wire [15:0] sprite_2_dout;
wire [15:0] sprite_3_dout;
wire [15:0] sprite_size_dout;
wire [15:0] sprite_size_cpu_dout;

wire [31:0] tile_attr_dout;
wire [15:0] sprite_attr_0_dout;
wire [15:0] sprite_attr_1_dout;
wire [15:0] sprite_attr_2_dout;
wire [15:0] sprite_attr_3_dout;

wire [15:0] sprite_size_buf_dout;
wire [15:0] sprite_attr_0_buf_dout;
wire [15:0] sprite_attr_1_buf_dout;
wire [15:0] sprite_attr_2_buf_dout;
wire [15:0] sprite_attr_3_buf_dout;

reg [14:0] tile;

reg [7:0] sprite_num;
reg [7:0] sprite_num_copy;

reg [3:0] tile_draw_state;

reg [2:0] layer;    // 4 layers + 1 for initial background

wire [14:0] tile_idx         = dw8 ? { 1'b0, tile_attr[13:0] } : tile_attr[14:0];   // board 8: Arcade-DemonsWorld.sv 1420-1421
wire  [3:0] tile_priority    = tile_attr[31:28];
wire  [5:0] tile_palette_idx = tile_attr[21:16];
wire        tile_hidden      = tile_attr[15];

wire [15:0] tile_fb_out;
wire [15:0] sprite_fb_out;
reg  [15:0] fb_din;
reg  [15:0] sprite_fb_din;

reg tile_fb_w;
reg sprite_fb_w;
reg sprite_buf_w;
reg sprite_size_buf_w;

dual_port_ram #(.LEN(1024), .DATA_WIDTH(16)) tile_line_buffer (
    .clock_a ( clk_sys ),
    .address_a ( tile_fb_addr_w ),
    .wren_a ( tile_fb_w ),
    .data_a ( fb_din ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_addr_r ),
    .wren_b ( 0 ),
//    .data_b ( ),
    .q_b ( tile_fb_out )
);

// port A from the SCU on rally bike (its FCU still runs and is masked), from the FCU elsewhere
dual_port_ram #(.LEN(1024), .DATA_WIDTH(16)) sprite_line_buffer (
    .clock_a ( clk_sys ),
    .address_a ( ( pcb == pcb_rally_bike ) ? scu_fb_addr_w : sprite_fb_addr_w ),
    .wren_a ( ( pcb == pcb_rally_bike ) ? scu_fb_w : sprite_fb_w ),
    .data_a ( ( pcb == pcb_rally_bike ) ? scu_fb_din : sprite_fb_din ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_addr_r ),
    .wren_b ( 0 ),
//    .data_b ( ),
    .q_b ( sprite_fb_out )
);

reg [9:0] x;

// y needs to be one line ahaed of the visible line
// render the first line at the end of the previous frame
// this depends on the timing that the sprite list is valid
// sprites values are copied at the start of vblank (line 240)

// global offsets
wire [9:0] x_ofs_dx         = 495 + { ~layer[1:0], 1'b0 };
wire [9:0] y_ofs_dx         = 257;
wire [9:0] x_ofs_dx_flipped =  17 - { ~layer[1:0], 1'b0 };
wire [9:0] y_ofs_dx_flipped = 255;

// calculate scrolling
wire [9:0] tile_x_unflipped = ( pcb == pcb_rally_bike ) ? scroll_x_latch[layer[1:0]] + x_ofs_dx + 10'd30 :
                                                         scroll_x_latch[layer[1:0]] + x_ofs_dx;
wire [9:0] tile_y_unflipped = scroll_y_latch[layer[1:0]] + y_ofs_dx + scroll_y_offset;
wire [9:0] tile_x_flipped   = ( pcb == pcb_rally_bike ) ? scroll_x_latch[layer[1:0]] + x_ofs_dx_flipped + 10'd30 - 10'd112 :
                                                         319 + scroll_x_latch[layer[1:0]] + x_ofs_dx_flipped;
wire [9:0] tile_y_flipped   = ( pcb == pcb_rally_bike ) ? scroll_y_latch[layer[1:0]] + y_ofs_dx_flipped + scroll_y_offset - 10'd40 :
                                                         239 + scroll_y_latch[layer[1:0]] + y_ofs_dx_flipped + scroll_y_offset;

// reverse tiles when flipped
wire [9:0] curr_x = tile_flip ? tile_x_flipped - x :  tile_x_unflipped + x;
wire [9:0] curr_y = tile_flip ? tile_y_flipped - y :  tile_y_unflipped + y;

reg  [9:0] y;
wire [9:0] y_flipped = ( sprite_flip ? (240 - y ) + scroll_y_offset : y + scroll_y_offset);
wire [9:0] spr_px;           // sprite X: the attribute buffer's, or a carried-over list entry's
wire [9:0] sprite_buf_x = sprite_flip ? 320 - (sprite_x + spr_px ) : sprite_x + spr_px;    // offset from left of frame

reg [3:0] draw_state;
reg [3:0] sprite_state;
reg [3:0] tile_copy_state;
reg [3:0] sprite_copy_state;

// pixel 4 bit colour
wire [3:0] tile_pix;
assign tile_pix = { tile_data[7-curr_x[2:0]], tile_data[15-curr_x[2:0]], tile_data[23-curr_x[2:0]], tile_data[31-curr_x[2:0]] };

wire [2:0] sprite_bit = sprite_x[2:0];
wire [3:0] sprite_pix;
assign sprite_pix = { sprite_data[7-sprite_bit], sprite_data[15-sprite_bit], sprite_data[23-sprite_bit], sprite_data[31-sprite_bit] };

// two lines of buffer alternate
reg  [9:0] tile_fb_addr_w;
wire [9:0] fb_addr_r = {vc[0], 9'b0 } + hc;

reg [9:0] sprite_fb_addr_w;

reg [31:0] tile_attr;

// two lines worth for 4 layers (~8k)
// [15:14] = layer.
// [13:10] = prioity
// [9:4] = palette offset
// [3:0] = tile colour index.

reg [3:0] tile_priority_buf   [327:0];

reg  [9:0] sprite_x;         // offset from left side of sprite
reg  [9:0] sprite_y;

// boards 2 and 8: 14-bit code (spec 3.1; Arcade-DemonsWorld.sv 1530-1531)
wire [14:0] sprite_index    = ( dw8 || pcb == pcb_out_zone ) ? { 1'b0, sprite_attr_0_buf_dout[13:0] } : sprite_attr_0_buf_dout[14:0] /* synthesis keep */;
wire        sprite_hidden   = sprite_attr_0_buf_dout[15] /* synthesis keep */;

wire [5:0] sprite_pal_addr  = sprite_attr_1_buf_dout[5:0] /* synthesis keep */;
wire [5:0] sprite_size_addr = sprite_attr_1_buf_dout[11:6] /* synthesis keep */;
wire [3:0] sprite_priority  = sprite_attr_1_buf_dout[15:12] /* synthesis keep */;

wire [9:0] sprite_pos_x  = (( sprite_attr_2_buf_dout[15:7] < 9'h180 ) ? sprite_attr_2_buf_dout[15:7]  : ( sprite_attr_2_buf_dout[15:7] - 10'h200));
wire [9:0] sprite_pos_y  = (( sprite_attr_3_buf_dout[15:7] < 9'h180 ) ? sprite_attr_3_buf_dout[15:7]  : ( sprite_attr_3_buf_dout[15:7] - 10'h200));

// valid 1 cycle after sprite attr ready
wire [8:0] sprite_height    = { sprite_size_buf_dout[7:4], 3'b0 } /* synthesis keep */;    // in pixels
wire [8:0] sprite_width     = { sprite_size_buf_dout[3:0], 3'b0 } /* synthesis keep */;

reg [7:0] sprite_buf_num;

// FCU sprite list (SPRITE_ENGINE_SPEC 3): 256 lines x 32 slots, pointer and count per line
// entry { code 15, row 3, width 4, priority 4, palette 6, x 9 }; width 0 is an empty slot
reg         fb_we, fd_we;           // list writes: build inserts and clears, display clears
reg  [12:0] fb_wa, fd_wa;           // { line, slot }
reg  [40:0] fb_wd;
reg  [12:0] fd_ra;                  // display reads
wire [40:0] fl_q;
reg         fbp_we, fdp_we, fbc_we; // pointer writes (build, display), count writes (build)
reg   [7:0] fbp_a, fdp_a, fbc_a;
reg   [4:0] fbp_d, fdp_d;
reg   [8:0] fbc_d;
reg   [7:0] fd_pa;                  // display: pointer and count read
wire  [4:0] fp_q;
wire  [8:0] fc_q;

// display side (sprite engine, below)
reg         fl_live;                // line swept: not the first line after vblank
reg   [7:0] fl_L;                   // its list line
reg   [4:0] fl_p;                   // pointer at the line start
reg   [8:0] fl_n;                   // entries listed this frame
reg   [5:0] fl_nc;                  // slots before them: 32 - min(n, 32)
reg   [8:0] fl_thr;                 // first entry the list kept: n - min(n, 32)
reg   [8:0] fl_i;                   // visible sprites met in the scan
reg         fl_surv;                // the current one was kept
reg   [9:0] fl_t, fl_t0;            // board SRCLK of the sweep (saturating), slot start
reg   [5:0] fl_m;                   // slots consumed
reg   [2:0] fa_st;                  // slot check during the erase
reg   [5:0] fa_j, lo_j;
reg         lo_any, lo_mode;        // carried-over entries on the line; drawing one
reg  [14:0] lo_c;
reg   [2:0] lo_so;
reg   [3:0] lo_w, lo_pri;
reg   [5:0] lo_pal;
reg   [8:0] lo_x;

assign spr_px = lo_mode ? ( ( lo_x < 9'h180 ) ? { 1'b0, lo_x } : ( { 1'b0, lo_x } - 10'h200 ) ) : sprite_pos_x;
wire  [8:0] spr_w   = lo_mode ? { 2'd0, lo_w, 3'b0 } : sprite_width;
// board SRCLK of this pixel (chunk c pixel k at t0 + 9 + 12c + k); none from 836 on
wire [10:0] fl_pcyc = { 1'b0, fl_t0 } + 11'd9 + { 2'd0, sprite_x[8:3], 3'b0 } + { 3'd0, sprite_x[8:3], 2'b0 } + { 8'd0, sprite_x[2:0] };
wire        fl_wr   = fl_live && ( lo_mode || fl_surv ) && fl_pcyc < 11'd836;
reg         spr_oldfetch = 1'b0;   // sim only: forced 1 to fetch as before (stream proofs)
wire        fl_skip = fl_live && !spr_oldfetch && fl_pcyc >= 11'd831;   // next chunk starts at 836 or later
wire [10:0] fl_tw   = { 1'b0, fl_t } + { 4'd0, sprite_size_buf_dout[3:0], 3'b0 } + { 5'd0, sprite_size_buf_dout[3:0], 2'b0 } + 11'd4;
wire [10:0] fl_tl   = { 1'b0, fl_t } + { 4'd0, fl_q[22:19], 3'b0 } + { 5'd0, fl_q[22:19], 2'b0 } + 11'd4;

reg [1:0] vtotal_282_flag;

// tile machine frame start and next line; the SCU restarts on both (Arcade-RallyBike.sv 1219, 1310)
wire draw_frame_start = draw_state == 0 && vc == ({ crtc[2][7:0], 1'b1 } - (vt_refresh ? (vtotal_282_flag ? 5'd19 : 4'd7) : 3'd0));
wire draw_line_hc     = hc ==  (vt_refresh ? 9'd444 : 9'd449);
wire scu_restart      = draw_frame_start || ( draw_state == 3 && tile_draw_state == 7 && y != 239 && draw_line_hc );

// Rally Bike: vblank in DCLK1 cycles at the native raster (the NTSC mode is not board timing; it keeps this cut)
reg  [18:0] rb_vlen;
always @(posedge clk_sys)
    rb_vlen <= ( { 1'b0, crtc[2][15:8], 1'b1 } + 10'd1 ) * ( { 1'b0, crtc[0][7:0], 1'b1 } + 10'd1 );

// save or restore, A0 to release: the build starts from empty slots
wire        ss_seq  = ss_st != 4'd0 && ss_st != 4'd1 && ss_st != 4'd2 && ss_st != 4'd7;

// list build in vblank after the copy: sprites in order, each row on its line
localparam [3:0] FB_IDLE = 4'd0, FB_WAIT = 4'd1, FB_RCLR = 4'd2, FB_CCLR = 4'd3, FB_ADDR = 4'd4, FB_ATTR = 4'd5,
                 FB_SIZE = 4'd6, FB_ROW = 4'd7, FB_INS = 4'd8, FB_NEXT = 4'd9;
reg   [3:0] fb_st;
reg   [7:0] fb_num;
reg   [6:0] fb_r;
reg  [12:0] fb_c;
reg         fb_ss;
reg         fb_done;   // built this frame
wire        fb_act   = fb_st >= FB_ADDR;   // owns the buffers' port B
wire  [9:0] fb_v     = sprite_pos_y + { 3'd0, fb_r };   // list line of row fb_r
wire [14:0] fb_code  = sprite_index + { 7'd0, { 4'd0, fb_r[6:3] } * { 4'd0, sprite_size_buf_dout[3:0] } };
wire        fb_last  = { 2'd0, fb_r } + 9'd1 == sprite_height;

always @(posedge clk_sys) begin
    fb_we <= 1'b0; fbp_we <= 1'b0; fbc_we <= 1'b0;
    if ( reset || draw_frame_start ) begin
        fb_st <= FB_IDLE;   // a build never runs into the display
        fb_done <= 1'b0;
    end else begin
        case ( fb_st )
        // the copy repeats through line 240: build from its last one
        FB_IDLE: if ( !fb_done && vc == 9'd241 && sprite_copy_state == 4'd0 ) begin fb_ss <= ss_seq; fb_done <= 1'b1; fb_st <= FB_WAIT; end
        FB_WAIT: if ( sprite_state == 4'd15 || ( sprite_state == 4'd0 && draw_state == 4'd0 ) ) begin
            fb_c <= 13'd0; fb_st <= fb_ss ? FB_RCLR : FB_CCLR;
        end
        FB_RCLR: begin   // every slot empty
            fb_we <= 1'b1; fb_wa <= fb_c; fb_wd <= 41'd0; fb_c <= fb_c + 13'd1;
            if ( fb_c == 13'h1fff ) fb_st <= FB_CCLR;
        end
        FB_CCLR: begin   // counts to 0
            fbc_we <= 1'b1; fbc_a <= fb_c[7:0]; fbc_d <= 9'd0; fb_c <= fb_c + 13'd1;
            if ( fb_c[7:0] == 8'hff ) begin fb_num <= 8'd0; fb_st <= FB_ADDR; end
        end
        FB_ADDR: fb_st <= FB_ATTR;
        FB_ATTR: fb_st <= FB_SIZE;
        FB_SIZE: begin   // the engine's own visibility terms
            fb_r <= 7'd0;
            fb_st <= ( sprite_hidden == 1'b0 && sprite_width != 9'd0 && sprite_height != 9'd0 ) ? FB_ROW : FB_NEXT;
        end
        FB_ROW: begin    // lines 0-255 only
            if ( fb_v[9:8] == 2'd0 ) fb_st <= FB_INS;
            else if ( fb_last ) fb_st <= FB_NEXT;
            else fb_r <= fb_r + 7'd1;
        end
        FB_INS: begin    // append at the pointer; pointer and count step
            fb_we  <= 1'b1; fb_wa <= { fb_v[7:0], fp_q };
            fb_wd  <= { fb_code, fb_r[2:0], sprite_size_buf_dout[3:0], sprite_priority, sprite_pal_addr, sprite_attr_2_buf_dout[15:7] };
            fbp_we <= 1'b1; fbp_a <= fb_v[7:0]; fbp_d <= fp_q + 5'd1;
            fbc_we <= 1'b1; fbc_a <= fb_v[7:0]; fbc_d <= fc_q + 9'd1;
            if ( fb_last ) fb_st <= FB_NEXT;
            else begin fb_r <= fb_r + 7'd1; fb_st <= FB_ROW; end
        end
        FB_NEXT: begin
            if ( fb_num == 8'hff ) fb_st <= FB_IDLE;
            else begin fb_num <= fb_num + 8'd1; fb_st <= FB_ADDR; end
        end
        default: fb_st <= FB_IDLE;
        endcase
    end
end

dual_port_ram #(.LEN(8192), .DATA_WIDTH(41)) spr_list (
    .clock_a ( clk_sys ),
    .address_a ( fb_we ? fb_wa : fd_wa ),
    .wren_a ( fb_we | fd_we ),
    .data_a ( fb_we ? fb_wd : 41'd0 ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fd_ra ),
    .wren_b ( 1'b0 ),
    .q_b ( fl_q )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(5)) spr_ptr (
    .clock_a ( clk_sys ),
    .address_a ( fbp_we ? fbp_a : fdp_a ),
    .wren_a ( fbp_we | fdp_we ),
    .data_a ( fbp_we ? fbp_d : fdp_d ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_v[7:0] : fd_pa ),
    .wren_b ( 1'b0 ),
    .q_b ( fp_q )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(9)) spr_cnt (
    .clock_a ( clk_sys ),
    .address_a ( fbc_a ),
    .wren_a ( fbc_we ),
    .data_a ( fbc_d ),
    .q_a ( ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_v[7:0] : fd_pa ),
    .wren_b ( 1'b0 ),
    .q_b ( fc_q )
);

// rally bike SCU sprite engine with its sprite ROM in DDRAM; held in reset on other boards
scu scu
(
    .clk_sys( clk_sys ),
    .ce_68k( ce_68k ),
    .RESET( RESET ),
    .reset( reset ),
    .enable( pcb == pcb_rally_bike ),

    .draw_active( draw_state > 0 ),
    .y( y ),
    .vc( vc ),
    .tile_flip( tile_flip ),
    .restart( scu_restart ),
    .vlen( rb_vlen ),
    .ss_seq( ss_seq ),

    .ram_cs( scu_ram_cs ),
    .cpu_a( cpu_a ),
    .cpu_dout( cpu_dout ),
    .cpu_rw( cpu_rw ),
    .cpu_lds_n( cpu_lds_n ),
    .cpu_uds_n( cpu_uds_n ),
    .ram_dout( scu_ram_dout ),
    .ss_own( ss_own ),
    .ss_a( ss_ram_a[10:0] ),
    .ss_we( ss_ram_we[10] ),
    .ss_d( ss_ram_d[15:0] ),

    .fb_w( scu_fb_w ),
    .fb_addr_w( scu_fb_addr_w ),
    .fb_din( scu_fb_din ),

    .ioctl_download( ioctl_download ),
    .ioctl_wr( ioctl_wr ),
    .ioctl_addr( ioctl_addr ),
    .ioctl_dout( ioctl_dout ),
    .ioctl_index( ioctl_index ),
    .ioctl_wait( scu_ioctl_wait ),

    .m_rd( scu_m_rd ),
    .m_we( scu_m_we ),
    .m_addr( scu_m_addr ),
    .m_din( scu_m_din ),
    .m_be( scu_m_be ),
    .m_burstcnt( scu_m_burstcnt ),
    .m_busy( scu_m_busy ),
    .m_dout( DDRAM_DOUT ),
    .m_dout_ready( scu_m_dout_ready )
);

always @ (posedge clk_sys) begin // Check System Vcount flag for 60Hz mode
    if ( reset )   // every board, as board 8 (Arcade-DemonsWorld.sv 1555-1556)
        vtotal_282_flag <= 2'd0;
    else if ({crtc[2][7:0], 1'b1 } == 269)
        vtotal_282_flag <= 0;
    else
        vtotal_282_flag <= 1;
end

always @ (posedge clk_sys) begin
    if ( reset == 1 ) begin
        sprite_state <= 0;
        draw_state <= 0;
        sprite_rom_cs <= 0;
        tile_rom_cs <= 0;
        tile_copy_state <= 0;
        sprite_copy_state <= 0;
        tile_draw_state <= 0;
        // renderer reset list, every board as board 8 (Arcade-DemonsWorld.sv 1571-1602)
        sprite_num <= 8'd0;
        sprite_num_copy <= 8'd0;
        sprite_buf_num <= 8'd0;
        sprite_x <= 10'd0;
        sprite_y <= 10'd0;
        sprite_fb_addr_w <= 10'd0;
        sprite_fb_din <= 16'd0;
        sprite_fb_w <= 1'b0;
        sprite_buf_w <= 1'b0;
        sprite_size_buf_w <= 1'b0;
        sprite_rom_addr <= 18'd0;
        sprite_data <= 32'd0;
        fd_we <= 1'b0; fdp_we <= 1'b0; fa_st <= 3'd0; fl_live <= 1'b0; lo_any <= 1'b0; lo_mode <= 1'b0;
        tile <= 15'd0;
        layer <= 3'd4;
        x <= 10'd0;
        y <= 10'd0;
        tile_fb_addr_w <= 10'd0;
        fb_din <= 16'd0;
        tile_fb_w <= 1'b0;
        tile_attr <= 32'd0;
        tile_rom_addr <= 18'd0;
        tile_data <= 32'd0;
        scroll_x_latch[0] <= 16'd0;
        scroll_x_latch[1] <= 16'd0;
        scroll_x_latch[2] <= 16'd0;
        scroll_x_latch[3] <= 16'd0;
        scroll_y_latch[0] <= 16'd0;
        scroll_y_latch[1] <= 16'd0;
        scroll_y_latch[2] <= 16'd0;
        scroll_y_latch[3] <= 16'd0;
    end else begin
        fd_we <= 1'b0; fdp_we <= 1'b0;
        // FCU list: during the erase, the line's pointer and count, and any carried-over entry
        case ( fa_st )
        3'd1: fa_st <= 3'd2;
        3'd2: begin
            fl_p <= fp_q; fl_n <= fc_q;
            fl_nc <= ( fc_q >= 9'd32 ) ? 6'd0 : 6'd32 - fc_q[5:0];
            fl_thr <= ( fc_q >= 9'd32 ) ? fc_q - 9'd32 : 9'd0;
            fa_j <= 6'd0; fa_st <= fl_live ? 3'd3 : 3'd6;
        end
        3'd3: begin
            if ( fa_j == fl_nc ) fa_st <= 3'd6;
            else begin fd_ra <= { fl_L, fl_p + fa_j[4:0] }; fa_st <= 3'd4; end
        end
        3'd4: fa_st <= 3'd5;
        3'd5: begin
            if ( fl_q[22:19] != 4'd0 ) lo_any <= 1'b1;
            fa_j <= fa_j + 6'd1; fa_st <= 3'd3;
        end
        3'd6: begin   // none carried over: empty slots, 7 SRCLK each, all consumed
            if ( !lo_any ) begin
                fl_t <= { 1'b0, fl_nc, 3'b0 } - { 4'd0, fl_nc };
                fl_m <= fl_nc;
                if ( fl_live && fl_nc != 6'd0 ) begin fdp_we <= 1'b1; fdp_a <= fl_L; fdp_d <= fl_p + fl_nc[4:0]; end
            end
            fa_st <= 3'd7;
        end
        default: ;
        endcase

        // render sprites
        // triggered when the tile rendering starts
        if ( sprite_state == 0 && draw_state > 0 ) begin
            sprite_num <= 8'h00;
            sprite_x <= 0;
            sprite_fb_w <= 1;
            sprite_state <= 1;
            sprite_fb_din <= 0;
            sprite_fb_addr_w <= { y[0], 9'b0 };
            // no sprites on the first line after vblank (SPRITE_ENGINE_SPEC 4)
            fl_live <= y != 10'd0 && y_flipped[9:8] == 2'd0;
            fl_L <= y_flipped[7:0]; fd_pa <= y_flipped[7:0]; fa_st <= 3'd1;
            fl_i <= 9'd0; fl_t <= 10'd0; fl_m <= 6'd0; fl_surv <= 1'b0; lo_any <= 1'b0; lo_mode <= 1'b0; lo_j <= 6'd0;
        end else if ( sprite_state == 1 ) begin
            // erase line buffer
            sprite_fb_addr_w <= { y[0], 9'b0 } + sprite_x;
            if ( sprite_x < 320 ) begin
                sprite_x <= sprite_x + 1;
            end else begin
                sprite_x <= 0;
                sprite_fb_w <= 0;
                sprite_state <= lo_any ? 4'd8 : 4'd2;   // carried-over entries first
            end
        end else if ( sprite_state == 8 ) begin
            // carried-over entries, oldest first: the slots before this frame's entries again
            sprite_fb_w <= 0;
            lo_mode <= 1'b0;
            if ( lo_j == fl_nc ) begin
                sprite_state <= 2;
            end else begin
                fd_ra <= { fl_L, fl_p + lo_j[4:0] };
                sprite_state <= 9;
            end
        end else if ( sprite_state == 9 ) begin
            sprite_state <= 10;
        end else if ( sprite_state == 10 ) begin
            // empty 7 SRCLK, entry 12w + 4; consumed (cleared, pointer on) if it started by 830
            lo_j <= lo_j + 6'd1;
            fl_t0 <= fl_t;
            if ( fl_t <= 10'd830 ) begin
                fl_m <= fl_m + 6'd1; fdp_we <= 1'b1; fdp_a <= fl_L; fdp_d <= fl_p + fl_m[4:0] + 5'd1;
            end
            if ( fl_q[22:19] == 4'd0 ) begin
                fl_t <= ( fl_t >= 10'd1017 ) ? 10'd1023 : fl_t + 10'd7;
                sprite_state <= 8;
            end else begin
                fl_t <= fl_tl[10] ? 10'd1023 : fl_tl[9:0];
                if ( fl_t <= 10'd830 ) begin fd_we <= 1'b1; fd_wa <= { fl_L, fl_p + lo_j[4:0] }; end
                lo_c <= fl_q[40:26]; lo_so <= fl_q[25:23]; lo_w <= fl_q[22:19]; lo_pri <= fl_q[18:15]; lo_pal <= fl_q[14:9]; lo_x <= fl_q[8:0];
                if ( fl_t < 10'd827 ) begin lo_mode <= 1'b1; sprite_x <= 0; sprite_state <= 5; end
                else sprite_state <= 8;
            end
        end else if ( sprite_state == 2 ) begin
            // sprite num is valid now
            sprite_state <= 3;
        end else if ( sprite_state == 3 ) begin
            // sprite attr valid now.
            // delay one more cycle to read sprite size
            sprite_state <= 4;
        end else if ( sprite_state == 4 ) begin
            // start loop
            sprite_rom_cs <= 0;
            sprite_fb_w <= 0;
            sprite_y <=  y_flipped - sprite_pos_y;
            // is sprite visible and is current y in sprite y range
            // sprite pos can be negative?
        if ( sprite_hidden == 0 && sprite_width > 0 && ( $signed(y_flipped) >= $signed(sprite_pos_y) ) && $signed(y_flipped) < ( $signed(sprite_pos_y) + $signed(sprite_height) ) ) begin
                // nothing to draw (dropped, or past the budget): no fetch, so the line ends in time
                if ( fl_live && !spr_oldfetch && ( fl_i < fl_thr || fl_t >= 10'd827 ) ) begin
                    if ( sprite_num < 8'hff ) begin sprite_num <= sprite_num + 1; sprite_state <= 2; end
                    else sprite_state <= 15;
                end else begin
                    sprite_state <= 5;
                end
                // FCU list: last 32 kept; 12w + 4 SRCLK each; consumed if started by 830
                fl_i <= fl_i + 9'd1;
                fl_surv <= fl_i >= fl_thr;
                fl_t0 <= fl_t;
                if ( fl_i >= fl_thr ) begin
                    fl_t <= fl_tw[10] ? 10'd1023 : fl_tw[9:0];
                    if ( fl_live && fl_t <= 10'd830 ) begin
                        fd_we <= 1'b1; fd_wa <= { fl_L, fl_p + fl_nc[4:0] + fl_i[4:0] - fl_thr[4:0] };
                        fl_m <= fl_m + 6'd1; fdp_we <= 1'b1; fdp_a <= fl_L; fdp_d <= fl_p + fl_m[4:0] + 5'd1;
                    end
                end
            end else if ( sprite_num < 8'hff ) begin
                sprite_num <= sprite_num + 1;
                sprite_state <= 2;
            end else begin
                sprite_state <= 15;
            end
        end else if ( sprite_state == 5 ) begin
            sprite_rom_addr <= lo_mode ? ( { lo_c, 3'b0 } + { sprite_x[8:3], 3'b0 } + { 15'd0, lo_so } ) :
                                         ( { sprite_index, 3'b0 } + { sprite_x[8:3], 3'b0 } + ( sprite_y[8:3] * sprite_width ) + sprite_y[2:0] );
            sprite_rom_cs <= 1;
            sprite_state <= 6;
        end else if ( sprite_state == 6 ) begin
            // wait for sprite bitmap ready
            if ( sprite_rom_data_valid ) begin
                // latch data and deassert cs
                sprite_data <= sprite_rom_data;
                sprite_rom_cs <= 0;
                sprite_state <= 7;
            end
        end else if ( sprite_state == 7 ) begin
            sprite_fb_w <= 0;
            // draw if pixel value not zero and priority >= previous sprite data
//            if ( sprite_pix > 0 && sprite_priority_buf[sprite_buf_x] == 0 ) begin
//            if ( sprite_pix != 0 && ( sprite_priority == 0 || sprite_priority >= sprite_priority_buf[sprite_buf_x] ) ) begin
            if ( sprite_pix != 0 && fl_wr ) begin
                sprite_fb_din <= { 2'b11, lo_mode ? lo_pri : sprite_priority, lo_mode ? lo_pal : sprite_pal_addr, sprite_pix };
//                if ( sprite_priority == 0 ) begin
//                    sprite_priority_buf[sprite_buf_x] <= { 1'b1, sprite_priority };
//                end else begin
                sprite_fb_addr_w <= { y[0], 9'b0 } + sprite_buf_x;
                sprite_fb_w <= 1;
            end
            if ( sprite_x < ( spr_w - 1 ) && !( sprite_x[2:0] == 7 && fl_skip ) ) begin
                sprite_x <= sprite_x + 1;
                if ( sprite_x[2:0] == 7 ) begin
                    // do recalc bitmap address
                    sprite_state <= 5;
                end
            end else if ( lo_mode ) begin
                sprite_x <= 0;
                sprite_state <= 8;
            end else if ( sprite_num < 8'hff ) begin
                sprite_num <= sprite_num + 1;
                sprite_x <= 0;
                // need to load new attributes and size
                sprite_state <= 2;
            end else begin
                // tile state machine will reset sprite_state when line completes.
                sprite_state <= 15; // done
            end
        end
        // scroll latch, every clk_sys on every board (board 8's per-frame latch gave identical G-sim streams, Phase 6 v6f)
        if (  tile_copy_state == 0 && vc == ( ( pcb == pcb_rally_bike ) ? 9'd240 : 9'd256 )  ) begin
            tile_copy_state <= 1;
        end else begin
            // copy scroll registers
            scroll_x_latch[0] <= scroll_x[0] - scroll_ofs_x;
            scroll_x_latch[1] <= scroll_x[1] - scroll_ofs_x;
            scroll_x_latch[2] <= scroll_x[2] - scroll_ofs_x;
            scroll_x_latch[3] <= scroll_x[3] - scroll_ofs_x;
            scroll_y_latch[0] <= scroll_y[0] - scroll_ofs_y;
            scroll_y_latch[1] <= scroll_y[1] - scroll_ofs_y;
            scroll_y_latch[2] <= scroll_y[2] - scroll_ofs_y;
            scroll_y_latch[3] <= scroll_y[3] - scroll_ofs_y;
        end
        // copy sprite attr/size to buffer
        if (  sprite_copy_state == 0 && vc == 240  ) begin
            sprite_copy_state <= 1;
            sprite_buf_w <= 0;
            sprite_num_copy <= 8'h00;
        end else if ( sprite_copy_state == 1 ) begin
            sprite_num_copy <= sprite_num_copy + 1;
            sprite_buf_num <= sprite_num_copy;
            sprite_buf_w <= 1;
            // wait for read from source
            if ( sprite_num_copy == 8'hff ) begin
                sprite_copy_state <= 2;
            end
        end else if ( sprite_copy_state == 2 ) begin
            sprite_buf_w <= 0;
            sprite_copy_state <= 0;
        end
        // tile state machine
        if ( draw_frame_start ) begin // 282 Lines standard (263 Lines for 60Hz)
            layer <= 4; // layer 4 is layer 0 but draws hidden and transparent
            y <= 0;
            draw_state <= 2;
            sprite_state <= 0;
        end else if ( draw_state == 2 ) begin
            x <= 0;
            draw_state <= 3;
            tile_draw_state <= 0;
        end else if ( draw_state == 3 ) begin
            if ( tile_draw_state == 0 ) begin
                tile <=  { layer[1:0], curr_y[8:3], curr_x[8:3] }; // works
                tile_draw_state <= 4'h1;
            end else if ( tile_draw_state == 1 ) begin
                tile_draw_state <= 2;
            end else if ( tile_draw_state == 2 ) begin
                // latch attribute; board 8 from its per-frame copy (Arcade-DemonsWorld.sv 1730-1731)
                tile_attr <= dw8 ? tile_buf_dout : tile_attr_dout;
                if ( layer == 4 || ( dw8 ? tile_buf_dout[15] : tile_attr_dout[15] ) == 0 ) begin
                    tile_draw_state <= 3;
                end else begin
                    if ( x < 320 ) begin// 319
                        tile_draw_state <= 3;
                        // do we need to read another tile?
                        // last pixel of this tile changes based on flip direction
                        if ( curr_x[2:0] == ( tile_flip ? 0 : 7)  ) begin
                            draw_state <= 3;
                            tile_draw_state <= 0;
                        end
                        x <= x + 1;
                    end else if ( layer > 0 ) begin
                        layer <= layer - 1;
                        tile_fb_w <= 0;
                        draw_state <= 2;
                    end else begin
                        // done
                        tile_draw_state <= 7;
                        tile_fb_w <= 0;
                    end
                end
            end else if ( tile_draw_state == 3 ) begin
                // read bitmap info
                tile_rom_cs <= 1;
                tile_rom_addr <= { tile_idx, curr_y[2:0] };
                tile_draw_state <= 4;
            end else if ( tile_draw_state == 4 ) begin
                // wait for bitmap ram ready
                if ( tile_rom_data_valid ) begin
                    // latch data and deassert cs
                    tile_data <= tile_rom_data;
                    tile_draw_state <= 5;
                    tile_rom_cs <= 0;
                end
            end else if ( tile_draw_state == 5 ) begin
                tile_fb_w <= 0;
                tile_fb_addr_w   <= { y[0], 9'b0 } + x;
                // force render of first layer.
                // if layer == 4 then tile_pix == 0 is not transparent
                // layer 4 is really layer 0
                if ( layer == 4 ) begin
                    tile_priority_buf[x] <= 0; //tile_pix == 0 ? 0  : tile_priority;
                    //fb_din <= { layer[1:0], tile_priority, tile_palette_idx,  tile_pix };
                    fb_din <= { layer[1:0], 4'b0, tile_palette_idx,  tile_pix };
                    tile_fb_w <= 1;
                end else if (tile_hidden == 0 && tile_pix > 0 && tile_priority > 0 && tile_priority >= tile_priority_buf[x] ) begin
                    tile_priority_buf[x] <= tile_priority;
                    // if tile hidden then make the pallette index 0. ie transparent
                    fb_din <= { layer[1:0], tile_priority, tile_palette_idx,  tile_pix };
                    tile_fb_w <= 1;
                end
                if ( x < 320 ) begin// 319
                    // do we need to read another tile?
                    // last pixel of this tile changes based on flip direction
                    if ( curr_x[2:0] == ( tile_flip ? 0 : 7)  ) begin
                        draw_state <= 3;
                        tile_draw_state <= 0;
                    end
                    x <= x + 1;
                end else if ( layer > 0 ) begin
                    layer <= layer - 1;
                    tile_fb_w <= 0;
                    draw_state <= 2;
                end else begin
                    // done
                    tile_draw_state <= 7;
                    tile_fb_w <= 0;
                end
            end else if ( tile_draw_state == 7 ) begin
                // wait for next line or quit
                if ( y == 239 ) begin
                    draw_state <= 0;
                end else if ( draw_line_hc ) begin // 450 Lines standard (445 Lines for NTSC standard 15.73kHz line freq)
                    y <= y + 1;
                    draw_state <= 2;
                    sprite_state <= 0;
                    layer <= 4;
                end
            end
        end
    end
end

// render

// two lines worth for 4 layers (~8k)
// [15:14] = layer.
// [13:10] = prioity
// [9:4] = palette offset
// [3:0] = tile colour index.

// there are 10 70MHz cycles per pixel. clk7_count from 0-9

// dac values based on 120 ohm driver for the resistor dac and 75 ohm output.  4.7k, 2.2k, 1k, 470, 220
// modeled in spice
wire [7:0] dac [0:31] = '{0,12,25,36,50,61,73,83,91,100,111,120,131,139,149,157,145,154,162,170,180,187,195,202,208,214,222,228,236,242,249,255};

// board 8 compositor terms (Arcade-DemonsWorld.sv 1828-1841)
wire sprite_compositor_draw =
    (sprite_fb_out[3:0] > 4'd0) &&
    (sprite_fb_out[13:10] > tile_fb_out[13:10]);

wire [23:0] tile_rgb = {
    dac[tile_palette_dout[4:0]],
    dac[tile_palette_dout[9:5]],
    dac[tile_palette_dout[14:10]]
};
wire [23:0] sprite_rgb = {
    dac[sprite_palette_dout[4:0]],
    dac[sprite_palette_dout[9:5]],
    dac[sprite_palette_dout[14:10]]
};

// board 8: black until the CRTC is programmed and the first (0,0) after it (Arcade-DemonsWorld.sv 1843-1853)
reg crtc_boot;
always @(posedge clk_sys) begin
    if (reset) begin
        crtc_boot <= 1'b1;
    end else if (dw_cen7) begin
        if (!crtc_ready)
            crtc_boot <= 1'b1;
        else if ((hc == 9'd0) && (vc == 9'd0))
            crtc_boot <= 1'b0;
    end
end

always @ (posedge clk_sys) begin
    if ( dw8 ) begin
        // demon's world: palette address every clk_sys, RGB on its pixel enable (Arcade-DemonsWorld.sv 1855-1874)
        if (reset) begin
            rgb <= 24'd0;
            tile_palette_addr <= 10'd0;
            sprite_palette_addr <= 10'd0;
        end else begin
            tile_palette_addr  <= tile_fb_out[9:0];
            sprite_palette_addr <= sprite_fb_out[9:0];

            if (dw_cen7) begin
                if (crtc_boot) begin
                    rgb <= 24'd0;
                end else begin
                    rgb <= tile_rgb;
                    if (sprite_compositor_draw)
                        rgb <= sprite_rgb;
                end
            end
        end
    end else if ( clk7_count == 4 ) begin
        tile_palette_addr  <= tile_fb_out[9:0];
        sprite_palette_addr <= sprite_fb_out[9:0];
    end else if ( clk7_count == 6 ) begin
        // if palette index is zero then it's from layer 3 and is transparent render as blank (black).
        rgb <= { dac[tile_palette_dout[4:0]], dac[tile_palette_dout[9:5]], dac[tile_palette_dout[14:10]] };

        // if not transparent and sprite is higher priority
        if ( sprite_fb_out[3:0] > 0 && ( ( pcb == pcb_rally_bike ) ? ( sprite_fb_out[13:10] >= tile_fb_out[13:10] ) :
                                                                   ( sprite_fb_out[13:10] >  tile_fb_out[13:10] ) ) ) begin
            // draw sprite
            rgb <= { dac[sprite_palette_dout[4:0]], dac[sprite_palette_dout[9:5]], dac[sprite_palette_dout[14:10]] };
        end
    end
end

reg [11:0]  download_addr;
reg         tms_rom_w;
reg  [15:0] tms_rom_din ;

// board 8 DSP ROM download: even byte high, word written on the odd byte (Arcade-DemonsWorld.sv 1876-1917, window moved)
always @ (posedge clk_sys) begin
    // the loaded flag survives the status reset that ends MRA loading; cleared by RESET only
    if (RESET) begin
        dsp_rom_loaded <= 1'b0;
    end else if (dw8 && ioctl_wr && ioctl_index == 16'd0 &&
                 ioctl_addr >= 27'h0288000 && ioctl_addr < 27'h0289000) begin
        dsp_rom_loaded <= 1'b1;
    end

    tms_rom_w     <= 1'b0;
    if ( ioctl_addr >= 27'h0288000 && ioctl_addr < 27'h0289000 ) begin
        // dsp rom is 16 bits wide
        download_addr <= ioctl_addr[11:1] ;
        tms_rom_w     <= dw8 & ioctl_wr & ioctl_addr[0];
        tms_rom_din[ { ~ioctl_addr[0], 3'b111 } -: 8 ] <= ioctl_dout ;
    end
end

dual_port_ram #(.LEN(4096), .DATA_WIDTH(16)) dsp_rom
(
    .clock_a( clk_sys ), // rom download. ioctl stuff.
    .address_a( download_addr ),
    .wren_a( tms_rom_w ), //
    .data_a( tms_rom_din ), // 16 bit wide
    .q_a( ),

    .clock_b( clk_sys ),  // synchronous IKA32010 program fetch
    .address_b( tms_rom_addr ),
    .data_b( 16'd0 ),
    .wren_b( 1'b0 ),
    .q_b( tms_rom_dout )
);

// tile data buffer

reg tile_buf_w;
reg [31:0] tile_buf_dout;
reg [13:0] tile_buf_addr;
reg [13:0] tile_buf_count;
reg  [2:0] dw_tile_copy_state;

// board 8: copy of tile RAM made each frame from line 240 (Arcade-DemonsWorld.sv 1947-1964)
always @ (posedge clk_sys) begin
    if (reset || vc < 240) begin
        tile_buf_count <= 0;
        dw_tile_copy_state <= 0;
        tile_buf_w <= 0;
    end else if ( dw_tile_copy_state == 0 ) begin
        tile_buf_count <= tile_buf_count + 1;

        tile_buf_addr <= tile_buf_count ;
        tile_buf_w <= 1 ;

        if ( &tile_buf_count ) begin
            dw_tile_copy_state <= 1;
        end
    end else if ( dw_tile_copy_state == 1 ) begin
        tile_buf_w <= 0;
    end
end

dual_port_ram #(.LEN(16384), .DATA_WIDTH(32)) ram_tile_buf (
    .clock_a ( clk_sys ),
    .address_a ( dw8 ? tile_buf_addr : tile[13:0] ),
    .wren_a ( tile_buf_w ),
    .data_a ( tile_attr_dout ),

    .clock_b ( clk_sys ),
    .address_b ( tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_buf_dout )
);

// tile attribute ram.  each tile attribute is 2 16bit words
// pppp ---- --cc cccc httt tttt tttt tttt = Tile number (0 - $7fff)
// indirect access through offset register
// board 8: port A on its write strobe, port B read by the per-frame copy (Arcade-DemonsWorld.sv 1983-2010)
dual_port_ram #(.LEN(16384), .DATA_WIDTH(16)) ram_tile_h (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[13:0] : curr_tile_ofs[13:0] ),
    .wren_a ( ss_own ? ss_ram_we[6] : ( dw8 ? ( cpu_write_strobe & tile_attr_cs ) : ( tile_attr_cs & !cpu_rw ) ) ),
    .data_a ( ss_own ? ss_ram_d[31:16] : cpu_dout ),
    .q_a ( cpu_tile_dout_attr ),

    .clock_b ( clk_sys ),
    .address_b ( dw8 ? tile_buf_count : tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_attr_dout[31:16] )
);

dual_port_ram #(.LEN(16384), .DATA_WIDTH(16)) ram_tile_l (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[13:0] : curr_tile_ofs[13:0] ),
    .wren_a ( ss_own ? ss_ram_we[6] : ( dw8 ? ( cpu_write_strobe & tile_num_cs ) : ( tile_num_cs & !cpu_rw ) ) ),
    .data_a ( ss_own ? ss_ram_d[15:0] : cpu_dout ),
    .q_a ( cpu_tile_dout_num ),

    .clock_b ( clk_sys ),
    .address_b ( dw8 ? tile_buf_count : tile[13:0] ),    // only read the tile # for now
    .wren_b ( 0 ),
    .q_b ( tile_attr_dout[15:0] )
);

// sprite attribute ram.  each tile attribute is 4 16bit words
// indirect access through offset register
// split up so 64 bits can be read in a single clock
// board 8: also the DSP's port (Arcade-DemonsWorld.sv 2015-2111)
dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_0 (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[7:0] : ( dw8 & dsp_host_sprite_access ) ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( ss_own ? ss_ram_we[7] : ( dw8 ? ( ( cpu_write_strobe & sprite_0_cs ) | shared_dsp_sprite_word0_w ) : ( sprite_0_cs & !cpu_rw) ) ),
    .data_a ( ss_own ? ss_ram_d[15:0] : ( dw8 & shared_dsp_sprite_word0_w ) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_0_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_0_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_0_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_0_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_num : sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_0_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_1 (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[7:0] : ( dw8 & dsp_host_sprite_access ) ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( ss_own ? ss_ram_we[7] : ( dw8 ? ( ( cpu_write_strobe & sprite_1_cs ) | shared_dsp_sprite_word1_w ) : ( sprite_1_cs  & !cpu_rw ) ) ),
    .data_a ( ss_own ? ss_ram_d[31:16] : ( dw8 & shared_dsp_sprite_word1_w ) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_1_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_1_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_1_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_1_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_num : sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_1_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_2 (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[7:0] : ( dw8 & dsp_host_sprite_access ) ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( ss_own ? ss_ram_we[7] : ( dw8 ? ( ( cpu_write_strobe & sprite_2_cs ) | shared_dsp_sprite_word2_w ) : ( sprite_2_cs  & !cpu_rw ) ) ),
    .data_a ( ss_own ? ss_ram_d[47:32] : ( dw8 & shared_dsp_sprite_word2_w ) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_2_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_2_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_2_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_2_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_num : sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_2_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_3 (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[7:0] : ( dw8 & dsp_host_sprite_access ) ? shared_dsp_sprite_slot : curr_sprite_ofs[9:2] ),
    .wren_a ( ss_own ? ss_ram_we[7] : ( dw8 ? ( ( cpu_write_strobe & sprite_3_cs ) | shared_dsp_sprite_word3_w ) : ( sprite_3_cs  & !cpu_rw ) ) ),
    .data_a ( ss_own ? ss_ram_d[63:48] : ( dw8 & shared_dsp_sprite_word3_w ) ? shared_dsp_ram_din : cpu_dout ),
    .q_a ( sprite_3_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_3_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_3_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_attr_3_dout[15:0] ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( fb_act ? fb_num : sprite_num ),
    .wren_b ( 0 ),
    .q_b ( sprite_attr_3_buf_dout[15:0] )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_size (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),   // board 8: Arcade-DemonsWorld.sv 2127-2132
    .address_a ( ss_own ? ss_ram_a[7:0] : curr_sprite_ofs[7:0] ),
    .wren_a ( ss_own ? ss_ram_we[8] : ( dw8 ? ( cpu_write_strobe & sprite_size_cs ) : ( sprite_size_cs & !cpu_rw) ) ),
    .data_a ( ss_own ? ss_ram_d[15:0] : cpu_dout ),
    .q_a ( sprite_size_cpu_dout ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_num_copy ),
    .wren_b ( 0 ),
    .q_b ( sprite_size_dout )
);

dual_port_ram #(.LEN(256), .DATA_WIDTH(16)) sprite_ram_size_buf (
    .clock_a ( clk_sys ),
    .address_a ( sprite_buf_num ),
    .wren_a ( sprite_buf_w ),
    .data_a ( sprite_size_dout ),
    .q_a (  ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_size_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_size_buf_dout )
);


// tiles  1024 15 bit values.  index is ( 6 bits from tile attribute, 4 bits from bitmap )
// background palette ram low
// does this need to be byte addressable?
// board 8: also the DSP's port (Arcade-DemonsWorld.sv 2160-2222)
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) tile_palram_l (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[9:0] : ( dw8 & dsp_host_palette_access ) ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( ss_own ? ss_ram_we[9] : ( dw8 ? ( ( cpu_write_strobe & tile_palette_cs & !cpu_lds_n ) | ( shared_dsp_palette_w & shared_dsp_palette_tile ) ) : ( tile_palette_cs & !cpu_rw & !cpu_lds_n) ) ),
    .data_a ( ss_own ? ss_ram_d[23:16] : ( dw8 & shared_dsp_palette_w ) ? shared_dsp_ram_din[7:0] : cpu_dout[7:0] ),
    .q_a ( tile_palette_cpu_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( tile_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( tile_palette_dout[7:0] )
);

// background palette ram high
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) tile_palram_h (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[9:0] : ( dw8 & dsp_host_palette_access ) ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( ss_own ? ss_ram_we[9] : ( dw8 ? ( ( cpu_write_strobe & tile_palette_cs & !cpu_uds_n ) | ( shared_dsp_palette_w & shared_dsp_palette_tile ) ) : ( tile_palette_cs & !cpu_rw & !cpu_uds_n) ) ),
    .data_a ( ss_own ? ss_ram_d[31:24] : ( dw8 & shared_dsp_palette_w ) ? shared_dsp_ram_din[15:8] : cpu_dout[15:8] ),
    .q_a ( tile_palette_cpu_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( tile_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( tile_palette_dout[15:8] )
);

// sprite palette ram low
// does this need to be byte addressable?
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) sprite_palram_l (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[9:0] : ( dw8 & dsp_host_palette_access ) ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( ss_own ? ss_ram_we[9] : ( dw8 ? ( ( cpu_write_strobe & sprite_palette_cs & !cpu_lds_n ) | ( shared_dsp_palette_w & !shared_dsp_palette_tile ) ) : ( sprite_palette_cs & !cpu_rw & !cpu_lds_n) ) ),
    .data_a ( ss_own ? ss_ram_d[7:0] : ( dw8 & shared_dsp_palette_w ) ? shared_dsp_ram_din[7:0] : cpu_dout[7:0] ),
    .q_a ( sprite_palette_cpu_dout[7:0] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_palette_dout[7:0] )
);

// background palette ram high
dual_port_ram #(.LEN(1024), .DATA_WIDTH(8)) sprite_palram_h (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[9:0] : ( dw8 & dsp_host_palette_access ) ? shared_dsp_palette_addr : cpu_a[10:1] ),
    .wren_a ( ss_own ? ss_ram_we[9] : ( dw8 ? ( ( cpu_write_strobe & sprite_palette_cs & !cpu_uds_n ) | ( shared_dsp_palette_w & !shared_dsp_palette_tile ) ) : ( sprite_palette_cs & !cpu_rw & !cpu_uds_n) ) ),
    .data_a ( ss_own ? ss_ram_d[15:8] : ( dw8 & shared_dsp_palette_w ) ? shared_dsp_ram_din[15:8] : cpu_dout[15:8] ),
    .q_a ( sprite_palette_cpu_dout[15:8] ),

    .clock_b ( clk_sys ),
    .address_b ( sprite_palette_addr ),
    .wren_b ( 0 ),
    .q_b ( sprite_palette_dout[15:8] )
);


// HIGH SCORES (Phase 7.2, rtl/hiscore.sv): config index 3, scores index 4; work RAM port B, no CPU pause
wire        hs_own, hs_we_h, hs_we_l, hs_busy, hs_ld;
wire [13:0] hs_a;
wire  [7:0] hs_d;
wire [17:0] hs_st, hs_v;
wire        ss_dsp_busy;
// port A uses its word this clock (board 8: a write, or the clock before a read is taken)
wire        hs_dw_nx  = !reset && !pause_cpu && dw_cpu_cen_sum >= 4'd7;
wire        hs_a_use  = dw8 ? ( dw_clk_10M | hs_dw_nx ) : ce_68k;
wire        hs_dsp_ok = !dw8 || ( !ss_dsp_busy && !cpu_halt_by_dsp && !demon_dsp_start_cmd );
wire        hs_wr     = !ss_own && ram_cs && ( dw8 ? cpu_write_strobe : ( ce_68k && !cpu_rw ) );

hiscore hiscore
(
    .clk            ( clk_sys ),
    .reset          ( reset ),
    .ioctl_download ( ioctl_download ),
    .ioctl_upload   ( ioctl_upload ),
    .ioctl_wr       ( ioctl_wr ),
    .ioctl_addr     ( ioctl_addr ),
    .ioctl_dout     ( ioctl_dout ),
    .ioctl_index    ( ioctl_index ),
    .ioctl_din      ( ioctl_din ),
    .upload_req     ( hs_upload_req ),
    .osd_open       ( OSD_STATUS ),
    .autosave       ( status[50] ),
    .save_now       ( status[51] ),
    .configured     ( hs_configured ),
    .vbl            ( vbl ),
    .ss_ok          ( ss_st == 4'd0 || ss_st == 4'd1 ),   // t1_ss idle or at its safe point
    .dsp_ok         ( hs_dsp_ok ),
    .a_word         ( cpu_a[14:1] ),
    .a_use          ( hs_a_use ),
    .w_h            ( hs_wr && !cpu_uds_n ),
    .w_l            ( hs_wr && !cpu_lds_n ),
    .w_a            ( cpu_a[14:1] ),
    .d_we           ( dw8 && shared_dsp_ram_w && !hs_own ),
    .d_a            ( shared_dsp_ram_addr ),
    .own            ( hs_own ),
    .b_a            ( hs_a ),
    .b_we_h         ( hs_we_h ),
    .b_we_l         ( hs_we_l ),
    .b_d            ( hs_d ),
    .q_h            ( shared_dsp_ram_dout[15:8] ),
    .q_l            ( shared_dsp_ram_dout[7:0] ),
    .busy           ( hs_busy ),
    .st             ( hs_st ),
    .st_ld          ( hs_ld ),
    .st_v           ( hs_v )
);

// main 68k ram low; board 8: port B is the DSP's shared RAM (Arcade-DemonsWorld.sv 2241-2254)
dual_port_ram #(.LEN(16384), .DATA_WIDTH(8))    ram16kx8_L (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[13:0] : cpu_a[14:1] ),
    .wren_a ( ss_own ? ss_wb_we : ( dw8 ? ( cpu_write_strobe & ram_cs & !cpu_lds_n ) : ( !cpu_rw & ram_cs & !cpu_lds_n ) ) ),
    .data_a ( ss_own ? ss_wb_d[7:0] : cpu_dout[7:0] ),
    .q_a (  ram_dout[7:0] ),

    .clock_b( clk_sys ),
    .address_b( ( ss_wb_snoop && !dw8 ) ? cpu_a[14:1] : hs_own ? hs_a : shared_dsp_ram_addr ),   // save: old stack words (board 8: port A); high scores
    .wren_b( hs_own ? hs_we_l : ( dw8 & shared_dsp_ram_w ) ),
    .data_b( hs_own ? hs_d : shared_dsp_ram_din[7:0] ),
    .q_b( shared_dsp_ram_dout[7:0] )
    );

// main 68k ram high; board 8: port B is the DSP's shared RAM (Arcade-DemonsWorld.sv 2225-2238)
dual_port_ram #(.LEN(16384), .DATA_WIDTH(8))     ram16kx8_H (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[13:0] : cpu_a[14:1] ),
    .wren_a ( ss_own ? ss_wb_we : ( dw8 ? ( cpu_write_strobe & ram_cs & !cpu_uds_n ) : ( !cpu_rw & ram_cs & !cpu_uds_n ) ) ),
    .data_a ( ss_own ? ss_wb_d[15:8] : cpu_dout[15:8] ),
    .q_a (  ram_dout[15:8] ),

    .clock_b( clk_sys ),
    .address_b( ( ss_wb_snoop && !dw8 ) ? cpu_a[14:1] : hs_own ? hs_a : shared_dsp_ram_addr ),   // save: old stack words (board 8: port A); high scores
    .wren_b( hs_own ? hs_we_h : ( dw8 & shared_dsp_ram_w ) ),
    .data_b( hs_own ? hs_d : shared_dsp_ram_din[15:8] ),
    .q_b( shared_dsp_ram_dout[15:8] )
);


//wire [15:0] z80_shared_addr = z80_addr - 16'h8000;
//wire [23:0] m68k_shard_addr = cpu_a    - 24'h040000;

// z80 and 68k shared ram
// 32k for vimana, fire shark (Arcade-Vimana.sv 1672-1685); the other boards use the low 4k as before
// board 8: no enables, writes on its own strobes (Arcade-DemonsWorld.sv 2263-2276)
dual_port_ram #(.LEN(32768), .DATA_WIDTH(8))  shared_ram (
    .clock_a ( clk_sys ),
    .cen_a ( ss_own | ( dw8 ? 1'b1 : ce_68k ) ),
    .address_a ( ss_own ? ss_ram_a[14:0] : { 3'b000, cpu_a[12:1] } ),
    .wren_a ( ss_own ? ss_ram_we[5] : ( dw8 ? ( cpu_write_strobe & shared_ram_cs & !cpu_lds_n ) : ( shared_ram_cs & !cpu_rw & !cpu_lds_n & !z80_bus_wait ) ) ),
    .data_a ( ss_own ? ss_ram_d[7:0] : cpu_dout[7:0] ),
    .q_a ( cpu_shared_dout[7:0] ),

    .clock_b ( clk_sys ),
    .cen_b ( dw8 ? 1'b1 : ce_z80 ),     // z80 clock is 3.5M
    .address_b ( z80_addr[14:0] ),      // every board as vimana, fire shark; windows per board in sound_ram_1_cs
    .data_b ( z80_dout ),
    .wren_b ( dw8 ? ( dw_clk_3_5M & sound_ram_1_cs & ~z80_wr_n ) : ( sound_ram_1_cs & ~z80_wr_n ) ),
    .q_b ( z80_shared_dout )
);

// shared RAM upper byte 0: it came from a RAM never written (its select was constant 0)
assign cpu_shared_dout[15:8] = 8'h00;

reg  [22:0] sdram_addr;
reg  [31:0] sdram_data;
reg         sdram_we;
reg         sdram_req;

wire        sdram_ack;
wire        sdram_valid;
wire [31:0] sdram_q;

sdram #(.CLK_FREQ(70.0)) sdram
(
  .reset(~pll_locked),
  .sync(ss_sdsync | boot_sdsync),   // save states: refresh counter held at the SDRAM sync (Phase 7.1); the reset tail (Phase 8)
  .clk(clk_sys),

  // controller interface
  .addr(sdram_addr),
  .data(sdram_data),
  .we(sdram_we),
  .req(sdram_req),

  .ack(sdram_ack),
  .valid(sdram_valid),
  .q(sdram_q),

  // SDRAM interface
  .sdram_a(SDRAM_A),
  .sdram_ba(SDRAM_BA),
  .sdram_dq(SDRAM_DQ),
  .sdram_cke(SDRAM_CKE),
  .sdram_cs_n(SDRAM_nCS),
  .sdram_ras_n(SDRAM_nRAS),
  .sdram_cas_n(SDRAM_nCAS),
  .sdram_we_n(SDRAM_nWE),
  .sdram_dqml(SDRAM_DQML),
  .sdram_dqmh(SDRAM_DQMH)
);

wire        prog_cache_rom_cs;
wire [22:0] prog_cache_addr;
wire [15:0] prog_cache_data;
wire        prog_cache_valid;

wire [15:0] prog_rom_data;
wire        prog_rom_data_valid;

// program cache: Zero Wing's (zw_) on boards 0-7, Demon's World's cache_dw (dw_) on board 8 (PHASE5_FOLDMAP 2.7)
wire        zw_cache_rom_cs, dw_cache_rom_cs;
wire [22:0] zw_cache_addr, dw_cache_addr;
wire [15:0] zw_prog_rom_data, dw_prog_rom_data;
wire        zw_prog_rom_data_valid, dw_prog_rom_data_valid;

assign prog_cache_rom_cs   = dw8 ? dw_cache_rom_cs : zw_cache_rom_cs;
assign prog_cache_addr     = dw8 ? dw_cache_addr : zw_cache_addr;
assign prog_rom_data       = dw8 ? dw_prog_rom_data : zw_prog_rom_data;
assign prog_rom_data_valid = dw8 ? dw_prog_rom_data_valid : zw_prog_rom_data_valid;

reg         tile_rom_cs;
reg  [17:0] tile_rom_addr;
wire [31:0] tile_rom_data;
wire        tile_rom_data_valid;

wire        tile_cache_cs;
wire [17:0] tile_cache_addr;
wire [31:0] tile_cache_data;
wire        tile_cache_valid;

reg  [31:0] tile_data;

wire        sprite_rom_cs;
wire [17:0] sprite_rom_addr;
wire [31:0] sprite_rom_data;
wire        sprite_rom_data_valid;

reg  [31:0] sprite_data;

wire  [7:0] sound_rom_1_data;

// sdram priority based rom controller
// is a oe needed?
rom_controller rom_controller
(
    .reset(reset | ss_sdsync),   // save states: reset at the SDRAM sync (Phase 7.1)

    // clock
    .clk(clk_sys),

    // program ROM interface
    .prog_rom_cs(prog_cache_rom_cs),
    .prog_rom_oe(1),
    .prog_rom_addr(prog_cache_addr),
    .prog_rom_data(prog_cache_data),
    .prog_rom_data_valid(prog_cache_valid),

    // character ROM interface
    .tile_rom_cs(tile_cache_cs),
    .tile_rom_oe(1),
    .tile_rom_addr(tile_cache_addr),
    .tile_rom_data(tile_cache_data),
    .tile_rom_data_valid(tile_cache_valid),


    // sprite ROM interface
    .sprite_rom_cs(sprite_rom_cs & ( pcb != pcb_rally_bike )),
    .sprite_rom_oe(1),
    .sprite_rom_addr(sprite_rom_addr),
    .sprite_rom_data(sprite_rom_data),
    .sprite_rom_data_valid(sprite_rom_data_valid),

    // sound ROM #1 interface
    .sound_rom_1_addr(z80_addr),
    .sound_rom_1_data(sound_rom_1_data),

    // IOCTL interface
    .ioctl_addr(ioctl_addr[24:0]),
    .ioctl_data(ioctl_dout[7:0]),
    .ioctl_index(ioctl_index),
    .ioctl_wr(ioctl_wr),
    .ioctl_download( ioctl_rom_download ),   // index 0 only on every board (PLAN 7.4; board 8 already, Arcade-DemonsWorld.sv 2432)
    .dw_mode( dw8 ),
    .download_wait( rom_download_wait ),

    // SDRAM interface
    .sdram_addr(sdram_addr),
    .sdram_data(sdram_data),
    .sdram_we(sdram_we),
    .sdram_req(sdram_req),
    .sdram_ack(sdram_ack),
    .sdram_valid(sdram_valid),
    .sdram_q(sdram_q)
);


cache prog_cache
(
    .reset(reset | ss_sdsync),   // save states: reset at the SDRAM sync of a save and a restore (Phase 7.1)
    .clk(clk_sys),

    // client
    .cache_req(prog_rom_cs & !dw8 & !ss_serve),
    .cache_addr(cpu_a[23:1]),
    .cache_valid(zw_prog_rom_data_valid),
    .cache_data(zw_prog_rom_data),

    // to rom controller
    .rom_req(zw_cache_rom_cs),
    .rom_addr(zw_cache_addr),
    .rom_valid(prog_cache_valid),
    .rom_data(prog_cache_data)
);

// board 8: rtl/dw/cache_dw.v, wired to the controller directly (Arcade-DemonsWorld.sv 2445-2461)
cache_dw prog_cache_dw
(
    .reset(reset | ss_sdsync),
    .clk(clk_sys),

    // 68000 client
    .cache_req(prog_rom_cs & dw8 & !ss_serve),
    .cache_addr(cpu_a[23:1]),
    .cache_valid(dw_prog_rom_data_valid),
    .cache_data(dw_prog_rom_data),

    // SDRAM ROM controller
    .rom_req(dw_cache_rom_cs),
    .rom_addr(dw_cache_addr),
    .rom_valid(prog_cache_valid),
    .rom_data(prog_cache_data)
);

tile_cache tile_cache
(
    .reset(reset | ss_sdsync),
    .clk(clk_sys),

    // client
    .cache_req(tile_rom_cs),
    .cache_addr(tile_rom_addr),
    .cache_data(tile_rom_data),
    .cache_valid(tile_rom_data_valid),

    // to rom controller
    .rom_req(tile_cache_cs),
    .rom_addr(tile_cache_addr),
    .rom_data(tile_cache_data),
    .rom_valid(tile_cache_valid)
);

// SAVE STATES: save sequencer and chunks (rtl/t1_ss.sv; PHASE7_SAVESTATE_DESIGN 2.7)
// chunk 1: board registers, word 0 first (design 2.3, 2.5, 2.6)
wire [383:0] ss_regs = {
    { 13'd0, shared_dsp_palette_w, shared_dsp_sprite_w, shared_dsp_ram_w },
    { tms_reset_count, 8'd0 },   // low byte spare since version 7 (the OPL2 address latch is in chunk 3)
    tms_din,
    shared_dsp_ram_din,
    { 2'd0, shared_dsp_ram_addr },
    { 2'd0, tms_reset, demon_dsp_ctrl_write_active_d, dsp_host_seg, dsp_int_delay, tms_int_n, tms_bio,
      cpu_halt_by_dsp, dsp_execute, dsp_halt_released, dsp_active },
    { 8'd0, sound_latch },
    { 5'd0, sound_latch_set, reset_z80_n, ipl1_n, ipl2_n, vbl_sr, int_ack, int_en, inc_sprite_ofs, sprite_flip, tile_flip },
    crtc[3], crtc[2], crtc[1], crtc[0],
    curr_sprite_ofs, curr_tile_ofs, scroll_ofs_y, scroll_ofs_x,
    scroll_y[3], scroll_y[2], scroll_y[1], scroll_y[0], scroll_x[3], scroll_x[2], scroll_x[1], scroll_x[0] };

t1_ss #(.K_N(16'd1293), .K_T(16'd739), .K_8(16'd1295), .C_E(4'd5), .N_R(4'd6)) t1_ss
(
    .clk            ( clk_sys ),
    .reset          ( reset ),
    .pcb            ( pcb ),
    .dw8            ( dw8 ),
    .turbo          ( turbo_68k ),
    .pause_cpu      ( pause_cpu ),

    .save_req       ( ss_save ),
    .load_req       ( ss_load ),
    .req_slot       ( ss_req_slot ),

    .cpu_as_n       ( cpu_as_n ),
    .cpu_rw         ( cpu_rw ),
    .cpu_uds_n      ( cpu_uds_n ),
    .cpu_lds_n      ( cpu_lds_n ),
    .cpu_fc         ( cpu_fc ),
    .cpu_a          ( cpu_a[23:1] ),
    .cpu_dout       ( cpu_dout ),
    .en2            ( fx68_en2 ),
    .int_en         ( int_en ),
    .ipl_idle       ( ipl2_n & ipl1_n ),
    .ipl7           ( ss_ipl7 ),
    .serve          ( ss_serve ),
    .serve_data     ( ss_serve_data ),
    .hold68         ( ss_hold68 ),
    .irq_frz        ( ss_irq_frz ),
    .rst68          ( ss_rst68 ),
    .as_mask        ( ss_as_mask ),
    .phi_flip       ( ss_phi_flip ),
    .dwait          ( ss_dwait ),
    .sdsync         ( ss_sdsync ),

    .vbl            ( vbl ),
    .vc             ( vc ),
    .hc             ( hc ),
    .pix            ( dw8 ? dw_clk7_count[3:0] : clk7_count[3:0] ),
    .dw_acc         ( dw_cpu_cen_acc ),
    .c10            ( clk10_count[2:0] ),
    .phi1           ( fx68_phi1 ),
    .phase8         ( fx68_phase ),

    .z_rst_n        ( z80_rst_n ),
    .z_cen          ( dw8 ? dw_clk_3_5M : z18_cen ),
    .z_cnt          ( dw8 ? dw_clk_3_5_count[4:0] : clk_3_5_count[4:0] ),
    .z_m1_n         ( z80_m1_n ),
    .z_mreq_n       ( MREQ_n ),
    .z_halt_n       ( z80_halt_n ),
    .z_din          ( z80_din ),
    .z_reg          ( z80_reg ),
    .z_hd           ( z18_st ),
    .zhd            ( ss_zhd ),
    .zhd_we         ( ss_zhd_we ),
    .z_park_en      ( ss_z_park_en ),
    .zhold          ( ss_zhold ),
    .zrst           ( ss_zrst ),
    .dirset         ( ss_dirset ),
    .dir            ( ss_zdir ),

    .dsp_start      ( demon_dsp_start_cmd ),
    .dsp_rom_loaded ( dsp_rom_loaded ),
    .dsp_halt       ( cpu_halt_by_dsp ),
    .dsp_men_n      ( tms_men_n ),
    .dsp_pc         ( tms_rom_addr ),
    .dsp_frz        ( ss_dsp_frz ),
    .dsp_ss_en      ( ss_dsp_en ),
    .dsp_ss_we      ( ss_dsp_we ),
    .dsp_ss_a       ( ss_dsp_a ),
    .dsp_ss_d       ( ss_dsp_d ),
    .q_dsp          ( dsp_ss_q ),

    .opl_halt       ( ss_opl_halt ),
    .opl_frozen     ( ss_opl_frozen ),
    .hs_busy        ( hs_busy ),
    .hs_st          ( hs_st ),
    .hs_ld          ( hs_ld ),
    .hs_v           ( hs_v ),
    .dsp_busy_o     ( ss_dsp_busy ),
    .regs           ( ss_regs ),
    .rg_we          ( ss_rg_we ),
    .rg_a           ( ss_rg_a ),
    .rg_d           ( ss_rg_d ),

    .ram_own        ( ss_own ),
    .ram_a          ( ss_ram_a ),
    .ram_we         ( ss_ram_we ),
    .ram_d          ( ss_ram_d ),
    .q_work         ( ram_dout ),
    .q_shared       ( cpu_shared_dout[7:0] ),
    .q_tile         ( { cpu_tile_dout_attr, cpu_tile_dout_num } ),
    .q_spr          ( { sprite_3_dout, sprite_2_dout, sprite_1_dout, sprite_0_dout } ),
    .q_size         ( sprite_size_cpu_dout ),
    .q_pal          ( { tile_palette_cpu_dout, sprite_palette_cpu_dout } ),
    .q_scu          ( scu_ram_dout ),
    .q_opl          ( opl_ss_q ),
    .ram_cs         ( ram_cs ),
    .q_work_b       ( shared_dsp_ram_dout ),
    .wb_snoop       ( ss_wb_snoop ),
    .wb_we          ( ss_wb_we ),
    .wb_d           ( ss_wb_d ),

    .ddr_rd         ( ss_ddr_rd ),
    .ddr_we         ( ss_ddr_we ),
    .ddr_addr       ( ss_ddr_addr ),
    .ddr_din        ( ss_ddr_din ),
    .ddr_be         ( ss_ddr_be ),
    .ddr_burstcnt   ( ss_ddr_burstcnt ),
    .ddr_busy       ( ss_ddr_busy ),
    .ddr_dout_ready ( ss_ddr_dout_ready ),
    .ddr_dout       ( DDRAM_DOUT ),

    .st             ( ss_st ),
    .res            ( ss_res ),
    .nsave          ( ss_nsave ),
    .invalid        ( ss_invalid ),
    .busy           ( ss_busy ),
    .save_fail      ( ss_save_fail ),
    .save_ok        ( ss_save_ok ),
    .cancel         ( ss_cancel ),
    .rate_bad       ( ss_rate_bad ),
    .apply_fail     ( ss_apply_fail )
);

endmodule


module cc_shifter
(
    input clk_out,
    input cen,
    input i,
    output o
);

// We use a two-stages shift-register to synchronize SignalIn_clkA to the clkB clock domain
reg [1:0] r;

assign o = r[1];    // new signal synchronized to (=ready to be used in) clkB domain

always @(posedge clk_out) if (cen) begin
    r[0] <= i;
    r[1] <= r[0];    // notice that we use clkB
end

endmodule
