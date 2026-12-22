// scu: Rally Bike sprite engine, sprite RAM and buffers; sprite ROM in DDRAM (scu_ddram.sv).
// Board rules from the sprite PROMs (SPRITE_ENGINE_SPEC 2).
// Board 7 only: held in reset on other boards, so it issues no DDRAM traffic there.

module scu
(
    input             clk_sys,
    input             ce_68k,         // 68000 phase enable (the former clk_10M) for the sprite RAM port
    input             RESET,          // hardware reset: the loader runs while the core is held in reset for the download
    input             reset,          // core reset
    input             enable,         // board 7

    // tile machine
    input             draw_active,    // draw_state > 0
    input       [9:0] y,
    input       [8:0] vc,
    input             tile_flip,
    input             restart,        // the tile machine's sprite_state <= 0 (rb:1219, 1310); last assignment wins
    input      [18:0] vlen,           // vertical blank in DCLK1 cycles, as video_timing runs it
    input             ss_seq,         // in a save or restore: no record carried over

    // 68000 sprite RAM 0c0000-0c0fff
    input             ram_cs,
    input      [23:0] cpu_a,
    input      [15:0] cpu_dout,
    input             cpu_rw,
    input             cpu_lds_n,
    input             cpu_uds_n,
    output     [15:0] ram_dout,
    input             ss_own,         // save stream owns port A (Phase 7.1): address ss_a
    input      [10:0] ss_a,
    input             ss_we,          // restore (Phase 7.1 step 7): port A write of ss_d at ss_a while ss_own
    input      [15:0] ss_d,

    // sprite line buffer port A
    output reg        fb_w,
    output reg  [9:0] fb_addr_w,
    output reg [15:0] fb_din,

    // ROM download (SCU region of the index-0 image)
    input             ioctl_download,
    input             ioctl_wr,
    input      [26:0] ioctl_addr,
    input       [7:0] ioctl_dout,
    input      [15:0] ioctl_index,
    output            ioctl_wait,

    // DDRAM master
    output            m_rd,
    output            m_we,
    output     [28:0] m_addr,
    output     [63:0] m_din,
    output      [7:0] m_be,
    output      [7:0] m_burstcnt,
    input             m_busy,
    input      [63:0] m_dout,
    input             m_dout_ready
);

wire rst = reset | ~enable;

reg   [3:0] sprite_state;
reg   [3:0] sprite_copy_state;

reg   [9:0] sprite_x;         // pixel of the 16-pixel row
reg         sprite_flip_x;
reg  [10:0] sprite_index;
reg   [3:0] sprite_row;
reg   [5:0] sprite_pal_addr;
reg   [1:0] sprite_priority;
reg   [9:0] sprite_pos_x;

// unflipped pixel k at X + k, flipped at X - k (2.2)
wire  [9:0] sprite_buf_x_base = sprite_flip_x ? ( sprite_pos_x - sprite_x ) : ( sprite_pos_x + sprite_x );
wire  [9:0] sprite_buf_x = sprite_buf_x_base + { 9'd0, tile_flip };    // offset from left of frame

reg  [31:0] sprite_data;
wire  [4:0] sprite_bit = { 2'b00, ~sprite_x[2:0] };
wire  [3:0] sprite_pix = { sprite_data[sprite_bit], sprite_data[sprite_bit + 5'd8], sprite_data[sprite_bit + 5'd16], sprite_data[sprite_bit + 5'd24] };

reg         sprite_attr_w;
reg  [10:0] sprite_attr_addr;
wire [15:0] sprite_attr_dout;

reg  [10:0] spritebuf_attr_addr;
wire [15:0] spritebuf_attr_dout;

// prefetched {bank, slot}: slots 0-31, records 32 (previous) and 33 (this frame)
reg   [6:0] lb_raddr;
reg         lb_x3;
wire [63:0] lb_q;
wire [31:0] lb_word = lb_x3 ? lb_q[63:32] : lb_q[31:0];
reg   [5:0] sa_raddr;
wire [32:0] sa_q;             // { code 11, row 4, palette 6, flip x, priority 2, x 9 }
wire  [9:0] pf_n0, pf_n1;     // entries listed per bank

reg  [15:0] sprite_rom_addr;  // the block-RAM ROM address, used only by the SCU_CHECK build

// vblank build reach (2.1): sprite i row r listed iff 43i + 13 + 2r <= V
reg   [2:0] fs_st;
reg  [18:0] fs_t;
reg   [8:0] fs_i;
reg   [9:0] n_cut;            // sprites below it listed in full
reg   [4:0] r_cut;            // rows of sprite n_cut listed
reg   [5:0] fs_off;           // DCLK1 into sprite fs_i at the cut, 0-42
reg  [15:0] fs_w0, fs_w1, fs_w2, fs_w1p;
reg  [32:0] rec_p, rec_c;     // clear records: previous frame's (leading), this frame's (trailing)
reg         rec_pv, rec_cv;
wire  [4:0] fs_rows = ( fs_off < 6'd10 ) ? 5'd0 : ( fs_off >= 6'd40 ) ? 5'd16 : { 1'b0, 4'( ( fs_off - 6'd10 ) >> 1 ) } + 5'd1;
wire  [3:0] fs_b11  = ( fs_off < 6'd8 ) ? ( fs_w1p[9] ? 4'd15 : 4'd0 ) : ( fs_w1[9] ? 4'd15 - fs_rows[3:0] : fs_rows[3:0] );

// per line: previous record if under 32 entries, entries oldest first, this record
reg   [9:0] ln_n;
reg   [5:0] ln_k;             // entries drawn
reg   [1:0] ln_ph;            // 0 previous record, 1 entries, 2 this frame's record, 3 done
wire  [5:0] ln_np = ( ln_n >= 10'd32 ) ? 6'd32 : ln_n[5:0];
wire  [4:0] ln_slot = ( ( ln_n >= 10'd32 ) ? ln_n[4:0] : 5'd0 ) + ln_k[4:0];
reg  [32:0] ent;

wire pf_copy_end = sprite_copy_state == 4'd2 && sprite_attr_addr == 11'h7ff;   // copy ends

always @ (posedge clk_sys) begin
    if ( rst == 1'b1 ) begin
        sprite_state <= 4'd0;
        sprite_copy_state <= 4'd0;
        sprite_flip_x <= 1'b0;
        fs_st <= 3'd0;
        n_cut <= 10'd0;
        r_cut <= 5'd0;
        rec_pv <= 1'b0;
        rec_cv <= 1'b0;
        fb_w <= 1'b0;
    end else begin
        // render sprites
        // triggered when the tile rendering starts
        if ( sprite_state == 4'd0 && draw_active ) begin
            sprite_x <= 10'd0;
            fb_w <= 1'b1;
            sprite_state <= 4'd1;
            fb_din <= 16'd0;
            fb_addr_w <= { y[0], 9'b0 };
        end else if ( sprite_state == 4'd1 ) begin
            // erase line buffer
            fb_addr_w <= { y[0], 9'b0 } + sprite_x;
            if ( sprite_x < 10'd320 ) begin
                sprite_x <= sprite_x + 10'd1;
            end else begin
                sprite_x <= 10'd0;
                fb_w <= 1'b0;
                ln_n <= y[0] ? pf_n1 : pf_n0;
                ln_k <= 6'd0;
                ln_ph <= 2'd0;
                // no sprites on the first line after vblank (2.2)
                sprite_state <= ( y == 10'd0 ) ? 4'd15 : 4'd2;
            end
        end else if ( sprite_state == 4'd2 ) begin
            // next slot to draw
            fb_w <= 1'b0;
            sprite_x <= 10'd0;
            if ( ln_ph == 2'd0 ) begin
                ln_ph <= 2'd1;
                if ( ln_np != 6'd32 && rec_pv ) begin ent <= rec_p; lb_raddr <= { y[0], 6'd32 }; sprite_state <= 4'd5; end
            end else if ( ln_ph == 2'd1 ) begin
                if ( ln_k == ln_np ) begin
                    ln_ph <= 2'd2;
                end else begin
                    sa_raddr <= { y[0], ln_slot }; lb_raddr <= { y[0], 1'b0, ln_slot };
                    ln_k <= ln_k + 6'd1;
                    sprite_state <= 4'd3;
                end
            end else if ( ln_ph == 2'd2 ) begin
                ln_ph <= 2'd3;
                if ( rec_cv ) begin ent <= rec_c; lb_raddr <= { y[0], 6'd33 }; sprite_state <= 4'd5; end
            end else begin
                sprite_state <= 4'd15;
            end
        end else if ( sprite_state == 4'd3 ) begin
            sprite_state <= 4'd4;
        end else if ( sprite_state == 4'd4 ) begin
            ent <= sa_q;
            sprite_state <= 4'd5;
        end else if ( sprite_state == 4'd5 ) begin
            sprite_index    <= ent[32:22];
            sprite_row      <= ent[21:18];
            sprite_pal_addr <= ent[17:12];
            sprite_flip_x   <= ent[11];
            sprite_priority <= ent[10:9];
            sprite_pos_x    <= { 1'b0, ent[8:0] } - 10'd31;
            sprite_state <= 4'd9;
        end else if ( sprite_state == 4'd9 ) begin
            lb_x3 <= sprite_x[3];
            sprite_rom_addr <= { sprite_index, sprite_row, sprite_x[3] };
            sprite_state <= 4'd10;
        end else if ( sprite_state == 4'd10 ) begin
            sprite_state <= 4'd11;
        end else if ( sprite_state == 4'd11 ) begin
            sprite_data <= lb_word;
            sprite_state <= 4'd12;
        end else if ( sprite_state == 4'd12 ) begin
            fb_w <= 1'b0;
            // every pixel not 0 is written: the last one drawn wins (1)
            if ( sprite_pix > 4'd0 ) begin
                fb_din <= { 2'b11, sprite_priority, 2'b00, sprite_pal_addr, sprite_pix };
                fb_addr_w <= { y[0], sprite_buf_x[8:0] };
                fb_w <= 1'b1;
            end
            if ( sprite_x < 10'd15 ) begin
                sprite_x <= sprite_x + 10'd1;
                if ( sprite_x[2:0] == 3'd7 ) sprite_state <= 4'd9;   // second 8 pixels
            end else begin
                sprite_state <= 4'd2;
            end
        end else if ( sprite_state == 4'd15 ) begin
            fb_w <= 1'b0;
        end

        // copy sprite attr/size to buffer
        // write is delayed one clock
        if (  sprite_copy_state == 4'd0 && vc == 9'd240  ) begin
            sprite_copy_state <= 4'd1;
            sprite_attr_w <= 1'b0;
            sprite_attr_addr <= 11'h000;
        end else if ( sprite_copy_state == 4'd1 ) begin
            // sprite_attr_addr valid
            sprite_attr_w <= 1'b1;
            sprite_copy_state <= 4'd2;
        end else if ( sprite_copy_state == 4'd2 ) begin
            // sprite_attr_dout valid and write enabled
            sprite_attr_addr <= sprite_attr_addr + 11'd1;
            // wait for read from source
            if ( sprite_attr_addr == 11'h7ff ) begin
                sprite_attr_w <= 1'b0;
                sprite_copy_state <= 4'd3;
            end else begin
                sprite_copy_state <= 4'd1;
            end
        end else if ( sprite_copy_state == 4'd3 ) begin
            // wait for vc > 240 so copy isn't triggered again this frame
            if ( vc > 9'd240 ) begin
                sprite_copy_state <= 4'd0;
            end
        end

        // after the copy: where the build stops, and the record it leaves
        case ( fs_st )
        3'd0: if ( pf_copy_end ) begin fs_t <= vlen - 19'd3; fs_i <= 9'd0; fs_st <= 3'd1; end
        3'd1: begin   // fs_i = sprite at the cut, fs_t = its DCLK1 offset
            if ( fs_t >= 19'd43 && fs_i != 9'd511 ) begin fs_t <= fs_t - 19'd43; fs_i <= fs_i + 9'd1; end
            else begin
                fs_off <= ( fs_t > 19'd42 ) ? 6'd42 : fs_t[5:0];
                spritebuf_attr_addr <= { fs_i - 9'd1, 2'b01 }; fs_st <= 3'd2;
            end
        end
        3'd2: begin spritebuf_attr_addr <= { fs_i, 2'b00 }; fs_st <= 3'd3; end
        3'd3: begin fs_w1p <= spritebuf_attr_dout; spritebuf_attr_addr <= { ( fs_off >= 6'd2 ) ? fs_i : fs_i - 9'd1, 2'b01 }; fs_st <= 3'd4; end
        3'd4: begin fs_w0 <= spritebuf_attr_dout; spritebuf_attr_addr <= { ( fs_off >= 6'd4 ) ? fs_i : fs_i - 9'd1, 2'b10 }; fs_st <= 3'd5; end
        3'd5: begin fs_w1 <= spritebuf_attr_dout; fs_st <= 3'd6; end
        3'd6: begin fs_w2 <= spritebuf_attr_dout; fs_st <= 3'd7; end
        default: begin   // record {word 0-2, B11}; in a save or restore, previous = this
            n_cut <= ( fs_rows == 5'd16 ) ? { 1'b0, fs_i } + 10'd1 : { 1'b0, fs_i };
            r_cut <= ( fs_rows == 5'd16 ) ? 5'd0 : fs_rows;
            rec_c <= { fs_w0[10:0], fs_b11, fs_w1[5:0], fs_w1[8], fs_w1[11:10], fs_w2[15:7] };
            rec_p <= ss_seq ? { fs_w0[10:0], fs_b11, fs_w1[5:0], fs_w1[8], fs_w1[11:10], fs_w2[15:7] } : rec_c;
            rec_pv <= ss_seq ? 1'b1 : rec_cv;
            rec_cv <= 1'b1;
            fs_st <= 3'd0;
        end
        endcase

        // the tile machine restarts the SCU at frame start and on each new line
        if ( restart ) begin
            sprite_state <= 4'd0;
        end
    end
end

dual_port_ram #(.LEN(2048), .DATA_WIDTH(8)) sprite_ram_l
(
    .clock_a( clk_sys ),
    .cen_a( ce_68k | ss_own ),
    .address_a( ss_own ? ss_a : cpu_a[11:1] ),
    .wren_a( ss_own ? ss_we : ( ram_cs & !cpu_rw & !cpu_lds_n ) ),
    .data_a( ss_own ? ss_d[7:0] : cpu_dout[7:0]  ),
    .q_a( ram_dout[7:0] ),

    .clock_b( clk_sys ),
    .address_b( sprite_attr_addr ),
    .wren_b( 1'b0 ),
    .q_b( sprite_attr_dout[7:0] )
);

dual_port_ram #(.LEN(2048), .DATA_WIDTH(8)) sprite_ram_h
(
    .clock_a( clk_sys ),
    .cen_a( ce_68k | ss_own ),
    .address_a( ss_own ? ss_a : cpu_a[11:1] ),
    .wren_a( ss_own ? ss_we : ( ram_cs & !cpu_rw & !cpu_uds_n ) ),
    .data_a( ss_own ? ss_d[15:8] : cpu_dout[15:8]  ),
    .q_a( ram_dout[15:8] ),

    .clock_b( clk_sys ),
    .address_b( sprite_attr_addr ),
    .wren_b( 1'b0 ),
    .q_b( sprite_attr_dout[15:8] )
);

// the SCU's copy: the clear record's words
dual_port_ram #(.LEN(2048), .DATA_WIDTH(16)) spritebuf_ram
(
    .clock_a( clk_sys ),
    .address_a( sprite_attr_addr ),
    .wren_a( sprite_attr_w ),
    .data_a( sprite_attr_dout ),
    .q_a( ),

    .clock_b( clk_sys ),
    .address_b( spritebuf_attr_addr ),
    .wren_b( 1'b0 ),
    .q_b( spritebuf_attr_dout )
);

// copy of the sprite attribute buffer for the prefetcher
wire [10:0] pf_attr_addr;
wire [15:0] pf_attr_dout;

dual_port_ram #(.LEN(2048), .DATA_WIDTH(16)) spritebuf_pf
(
    .clock_a( clk_sys ),
    .address_a( sprite_attr_addr ),
    .wren_a( sprite_attr_w ),
    .data_a( sprite_attr_dout ),
    .q_a( ),

    .clock_b( clk_sys ),
    .address_b( pf_attr_addr ),
    .wren_b( 1'b0 ),
    .q_b( pf_attr_dout )
);

// prefetch line y+1 when the SCU starts line y (line 0 shows no sprites)
wire       pf_start    = sprite_state == 4'd0 && draw_active && y < 10'd239;
wire [9:0] pf_line     = y + 10'd1;
wire [15:0] scu_err_ld, scu_err_pf;

scu_ddram scu_ddram
(
    .clk( clk_sys ),
    .rst_ld( RESET ),
    .reset( rst ),
    .ioctl_download( ioctl_download ),
    .ioctl_wr( ioctl_wr & enable ),
    .ioctl_addr( ioctl_addr ),
    .ioctl_dout( ioctl_dout ),
    .ioctl_index( ioctl_index ),
    .ioctl_wait( ioctl_wait ),
    .pf_start( pf_start ),
    .pf_line( pf_line ),
    .n_cut( n_cut ),
    .r_cut( r_cut ),
    .rec_p( rec_p[32:18] ),
    .rec_c( rec_c[32:18] ),
    .attr_addr( pf_attr_addr ),
    .attr_dout( pf_attr_dout ),
    .lb_raddr( lb_raddr ),
    .lb_q( lb_q ),
    .sa_raddr( sa_raddr ),
    .sa_q( sa_q ),
    .pf_n0( pf_n0 ),
    .pf_n1( pf_n1 ),
    .m_rd( m_rd ),
    .m_we( m_we ),
    .m_addr( m_addr ),
    .m_din( m_din ),
    .m_be( m_be ),
    .m_burstcnt( m_burstcnt ),
    .m_busy( m_busy ),
    .m_dout( m_dout ),
    .m_dout_ready( m_dout_ready ),
    .err_ld( scu_err_ld ),
    .err_pf( scu_err_pf )
);

`ifdef SCU_CHECK
// check build: the original block-RAM sprite ROM kept beside the DDRAM path; every SCU read compared
wire [31:0] sprite_rom_dout;
integer scu_check_n = 0, scu_check_bad = 0;
always @(posedge clk_sys) if ( sprite_state == 4'd11 ) begin
    scu_check_n = scu_check_n + 1;
    if ( lb_word != sprite_rom_dout ) begin
        if ( scu_check_bad < 10 ) $display("SCU_CHECK y %0d slot %0d x3 %0d addr %h: rom %h line buffer %h", y, lb_raddr, lb_x3, sprite_rom_addr, sprite_rom_dout, lb_word);
        scu_check_bad = scu_check_bad + 1;
    end
end
final $display("SCU_CHECK reads %0d mismatches %0d, err_ld %0d err_pf %0d", scu_check_n, scu_check_bad, scu_err_ld, scu_err_pf);

wire sprite_rom_w = ioctl_download & ioctl_wr & ( ioctl_index == 16'd0 );

wire sbit0 = (ioctl_addr >= 27'h0180000 && ioctl_addr < 27'h0190000 );
wire sbit1 = (ioctl_addr >= 27'h0190000 && ioctl_addr < 27'h01a0000 );
wire sbit2 = (ioctl_addr >= 27'h01a0000 && ioctl_addr < 27'h01b0000 );
wire sbit3 = (ioctl_addr >= 27'h01b0000 && ioctl_addr < 27'h01c0000 );

dual_port_ram #(.LEN(65536), .DATA_WIDTH(8)) sprite_rom_0
(
    .clock_a( clk_sys ), .address_a( ioctl_addr[15:0] ), .wren_a( sprite_rom_w & sbit0 ), .data_a( ioctl_dout[7:0] ), .q_a( ),
    .clock_b( clk_sys ), .address_b( sprite_rom_addr ), .wren_b( 1'b0 ), .q_b( sprite_rom_dout[7:0] )
);

dual_port_ram #(.LEN(65536), .DATA_WIDTH(8)) sprite_rom_1
(
    .clock_a( clk_sys ), .address_a( ioctl_addr[15:0] ), .wren_a( sprite_rom_w & sbit1 ), .data_a( ioctl_dout[7:0] ), .q_a( ),
    .clock_b( clk_sys ), .address_b( sprite_rom_addr ), .wren_b( 1'b0 ), .q_b( sprite_rom_dout[15:8] )
);

dual_port_ram #(.LEN(65536), .DATA_WIDTH(8)) sprite_rom_2
(
    .clock_a( clk_sys ), .address_a( ioctl_addr[15:0] ), .wren_a( sprite_rom_w & sbit2 ), .data_a( ioctl_dout[7:0] ), .q_a( ),
    .clock_b( clk_sys ), .address_b( sprite_rom_addr ), .wren_b( 1'b0 ), .q_b( sprite_rom_dout[23:16] )
);

dual_port_ram #(.LEN(65536), .DATA_WIDTH(8)) sprite_rom_3
(
    .clock_a( clk_sys ), .address_a( ioctl_addr[15:0] ), .wren_a( sprite_rom_w & sbit3 ), .data_a( ioctl_dout[7:0] ), .q_a( ),
    .clock_b( clk_sys ), .address_b( sprite_rom_addr ), .wren_b( 1'b0 ), .q_b( sprite_rom_dout[31:24] )
);
`endif

endmodule
