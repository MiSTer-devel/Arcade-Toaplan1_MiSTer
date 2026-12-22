//

module chip_select
(
    input  [3:0] pcb,

    input [23:0] cpu_a,
    input        cpu_as_n,

    input [15:0] z80_addr,
    input        MREQ_n,
    input        IORQ_n,

    // M68K selects
    output       prog_rom_cs,
    output       ram_cs,
    output       scroll_ofs_x_cs,
    output       scroll_ofs_y_cs,
    output       frame_done_cs,
    output       int_en_cs,
    output       crtc_cs,
    output       tile_ofs_cs,
    output       tile_attr_cs,
    output       tile_num_cs,
    output       scroll_cs,
    output       shared_ram_cs,
    output       vblank_cs,
    output       tile_palette_cs,
    output       bcu_flip_cs,
    output       sprite_palette_cs,
    output       sprite_ofs_cs,
    output       sprite_cs,
    output       sprite_size_cs,
    output       fcu_flip_cs,
    output       reset_z80_cs,

    // Z80 selects
    output       z80_p1_cs,
    output       z80_p2_cs,
    output       z80_dswa_cs,
    output       z80_dswb_cs,
    output       z80_system_cs,
    output       z80_tjump_cs,
    output       z80_sound0_cs,
    output       z80_sound1_cs,

    // Vimana / Fire Shark sound latch (Vimana 58ece46 chip_select)
    output       sound_latch_w_cs,
    output       sound_latch_r_cs,
    output       sound_status_cs,
    output       sound_done_cs,

    // Fire Shark reads inputs on the 68000 (Vimana's p1_cs..tjump_cs on that board)
    output       m68_p1_cs,
    output       m68_p2_cs,
    output       m68_dswa_cs,
    output       m68_dswb_cs,
    output       m68_system_cs,
    output       m68_tjump_cs,

    // Rally Bike SCU sprite RAM (rb/cs:71)
    output       scu_ram_cs,

    // Demon's World DSP control register (DemonsWorld 98522fd7 rtl/demonwld/chip_select.v 103)
    output       dsp_ctrl_cs,

    // other params
    output reg [15:0] scroll_y_offset
);

localparam pcb_zero_wing     = 0;
localparam pcb_out_zone_conv = 1;
localparam pcb_out_zone      = 2;
localparam pcb_hellfire      = 3;
localparam pcb_truxton       = 4;
localparam pcb_vimana        = 5;   // Vimana core id 0
localparam pcb_fireshark     = 6;   // Vimana core id 1 (pcb_samesame)
localparam pcb_rally_bike    = 7;   // RallyBike c590890 (no id there)
localparam pcb_demons_world  = 8;   // DemonsWorld 98522fd7 (no id there)

// every board; boards 5-8's source ranges are 2^width on a 2^width boundary (PHASE6_PAIRS E17)
function m68k_cs;
        input [23:0] base_address;
        input  [7:0] width;
begin
    m68k_cs = ( cpu_a >> width == base_address >> width ) & !cpu_as_n;
end
endfunction

function z80_cs;
        input [7:0] address_lo;
begin
    z80_cs = ( IORQ_n == 0 && z80_addr[7:0] == address_lo );
end
endfunction

always @(*) begin

    if (pcb == pcb_zero_wing || pcb == pcb_hellfire || pcb == pcb_rally_bike || pcb == pcb_demons_world) begin
        scroll_y_offset = 16;
    end else begin
        scroll_y_offset = 0;
    end

    // Vimana / Fire Shark only; 0 on boards 0-4
    sound_latch_w_cs  = 0;
    sound_latch_r_cs  = 0;
    sound_status_cs   = 0;
    sound_done_cs     = 0;
    m68_p1_cs         = 0;
    m68_p2_cs         = 0;
    m68_dswa_cs       = 0;
    m68_dswb_cs       = 0;
    m68_system_cs     = 0;
    m68_tjump_cs      = 0;

    // Rally Bike only; 0 on boards 0-6
    scu_ram_cs        = 0;

    // Demon's World only; 0 on boards 0-7
    dsp_ctrl_cs       = 0;

    // every select 0 unless its board's arm sets it: no latches (board ids without an arm, Out Zone's reset_z80_cs)
    prog_rom_cs       = 0;
    ram_cs            = 0;
    scroll_ofs_x_cs   = 0;
    scroll_ofs_y_cs   = 0;
    frame_done_cs     = 0;
    int_en_cs         = 0;
    crtc_cs           = 0;
    tile_ofs_cs       = 0;
    tile_attr_cs      = 0;
    tile_num_cs       = 0;
    scroll_cs         = 0;
    shared_ram_cs     = 0;
    vblank_cs         = 0;
    tile_palette_cs   = 0;
    bcu_flip_cs       = 0;
    sprite_palette_cs = 0;
    sprite_ofs_cs     = 0;
    sprite_cs         = 0;
    sprite_size_cs    = 0;
    fcu_flip_cs       = 0;
    reset_z80_cs      = 0;
    z80_p1_cs         = 0;
    z80_p2_cs         = 0;
    z80_dswa_cs       = 0;
    z80_dswb_cs       = 0;
    z80_system_cs     = 0;
    z80_tjump_cs      = 0;
    z80_sound0_cs     = 0;
    z80_sound1_cs     = 0;


    // Setup lines depending on pcb
    case (pcb)
        pcb_out_zone_conv, pcb_zero_wing: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );

            ram_cs            = m68k_cs( 'h080000, 15 );

            scroll_ofs_x_cs   = m68k_cs( 'h0c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h0c0002,  1 );
            fcu_flip_cs       = m68k_cs( 'h0c0006,  1 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h440000, 12 );

            bcu_flip_cs       = m68k_cs( 'h480000,  1 );
            tile_ofs_cs       = m68k_cs( 'h480002,  1 );
            tile_attr_cs      = m68k_cs( 'h480004,  1 );
            tile_num_cs       = m68k_cs( 'h480006,  1 );
            scroll_cs         = m68k_cs( 'h480010,  4 );

            frame_done_cs     = m68k_cs( 'h4c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h4c0002,  1 );
            sprite_cs         = m68k_cs( 'h4c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h4c0006,  1 );

            reset_z80_cs      = 0;

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h08 );
            z80_dswa_cs       = z80_cs( 8'h20 );
            z80_dswb_cs       = z80_cs( 8'h28 );
            z80_system_cs     = z80_cs( 8'h80 );
            z80_tjump_cs      = z80_cs( 8'h88 );
            z80_sound0_cs     = z80_cs( 8'ha8 );
            z80_sound1_cs     = z80_cs( 8'ha9 );
        end

        pcb_out_zone: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            frame_done_cs     = m68k_cs( 'h100000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h100002,  1 );
            sprite_cs         = m68k_cs( 'h100004,  1 );
            sprite_size_cs    = m68k_cs( 'h100006,  1 );

            shared_ram_cs     = m68k_cs( 'h140000, 12 );

            tile_ofs_cs       = m68k_cs( 'h200002,  1 );
            tile_attr_cs      = m68k_cs( 'h200004,  1 );
            tile_num_cs       = m68k_cs( 'h200006,  1 );
            bcu_flip_cs       = m68k_cs( 'h200000,  1 );
            scroll_cs         = m68k_cs( 'h200010,  4 );

            ram_cs            = m68k_cs( 'h240000, 14 );

            vblank_cs         = m68k_cs( 'h300000,  1 );
            int_en_cs         = m68k_cs( 'h300002,  1 );
            crtc_cs           = m68k_cs( 'h300008,  3 );

            tile_palette_cs   = m68k_cs( 'h304000, 11 );
            sprite_palette_cs = m68k_cs( 'h306000, 11 );

            scroll_ofs_x_cs   = m68k_cs( 'h340000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h340002,  1 );
            fcu_flip_cs       = m68k_cs( 'h340006,  1 );

            z80_p1_cs         = z80_cs( 8'h14 );
            z80_p2_cs         = z80_cs( 8'h18 );
            z80_dswa_cs       = z80_cs( 8'h08 );
            z80_dswb_cs       = z80_cs( 8'h0c );
            z80_system_cs     = z80_cs( 8'h10 );
            z80_tjump_cs      = z80_cs( 8'h1c );
            z80_sound0_cs     = z80_cs( 8'h00 );
            z80_sound1_cs     = z80_cs( 8'h01 );
        end

        pcb_hellfire: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            ram_cs            = m68k_cs( 'h040000, 15 );

            shared_ram_cs     = m68k_cs( 'h0c0000, 12 );

            vblank_cs         = m68k_cs( 'h080000,  1 );
            int_en_cs         = m68k_cs( 'h080002,  1 );
            crtc_cs           = m68k_cs( 'h080008,  3 );

            tile_palette_cs   = m68k_cs( 'h084000, 11 );
            sprite_palette_cs = m68k_cs( 'h086000, 11 );

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            scroll_ofs_x_cs   = m68k_cs( 'h180000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h180002,  1 );
            fcu_flip_cs       = m68k_cs( 'h180006,  1 );
            reset_z80_cs      = m68k_cs( 'h180008,  1 );

            frame_done_cs     = m68k_cs( 'h140000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h140002,  1 );
            sprite_cs         = m68k_cs( 'h140004,  1 );
            sprite_size_cs    = m68k_cs( 'h140006,  1 );

            z80_p1_cs         = z80_cs( 8'h40 );
            z80_p2_cs         = z80_cs( 8'h50 );
            z80_dswa_cs       = z80_cs( 8'h00 );
            z80_dswb_cs       = z80_cs( 8'h10 );
            z80_system_cs     = z80_cs( 8'h60 );
            z80_tjump_cs      = z80_cs( 8'h20 );
            z80_sound0_cs     = z80_cs( 8'h70 );
            z80_sound1_cs     = z80_cs( 8'h71 );
        end

        pcb_truxton: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );
            ram_cs            = m68k_cs( 'h080000, 14 );

            frame_done_cs     = m68k_cs( 'h0c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h0c0002,  1 );
            sprite_cs         = m68k_cs( 'h0c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h0c0006,  1 );

            shared_ram_cs     = m68k_cs( 'h180000, 12 );
            vblank_cs         = m68k_cs( 'h140000,  1 );
            int_en_cs         = m68k_cs( 'h140002,  1 );
            crtc_cs           = m68k_cs( 'h140008,  3 );
            tile_palette_cs   = m68k_cs( 'h144000, 11 );
            sprite_palette_cs = m68k_cs( 'h146000, 11 );

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            scroll_ofs_x_cs   = m68k_cs( 'h1c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h1c0002,  1 );
            fcu_flip_cs       = m68k_cs( 'h1c0006,  1 );

            reset_z80_cs      = m68k_cs( 'h1d0000,  1 );

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h10 );
            z80_dswa_cs       = z80_cs( 8'h40 );
            z80_dswb_cs       = z80_cs( 8'h50 );
            z80_system_cs     = z80_cs( 8'h20 );
            z80_tjump_cs      = z80_cs( 8'h70 );
            z80_sound0_cs     = z80_cs( 8'h60 );
            z80_sound1_cs     = z80_cs( 8'h61 );
        end

        // Vimana 58ece46 rtl/chip_select.v 81-126; Z80 inputs on the z80_* names
        pcb_vimana: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );

            scroll_ofs_x_cs   = m68k_cs( 'h080000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h080002,  1 );
            fcu_flip_cs       = m68k_cs( 'h080006,  1 );

            frame_done_cs     = m68k_cs( 'h0c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h0c0002,  1 );
            sprite_cs         = m68k_cs( 'h0c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h0c0006,  1 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h440000, 11 );

            ram_cs            = m68k_cs( 'h480000, 15 );

            bcu_flip_cs       = m68k_cs( 'h4c0000,  1 );
            tile_ofs_cs       = m68k_cs( 'h4c0002,  1 );
            tile_attr_cs      = m68k_cs( 'h4c0004,  1 );
            tile_num_cs       = m68k_cs( 'h4c0006,  1 );
            scroll_cs         = m68k_cs( 'h4c0010,  4 );

            reset_z80_cs      = 0;

            z80_dswb_cs       = z80_cs( 8'h60 ); // port a inverted
            z80_tjump_cs      = z80_cs( 8'h66 ); // port g ( x ^ 0xFF) | 0xC0
            z80_p1_cs         = z80_cs( 8'h80 );
            z80_p2_cs         = z80_cs( 8'h81 );
            z80_dswa_cs       = z80_cs( 8'h82 );
            z80_system_cs     = z80_cs( 8'h83 );

            sound_latch_w_cs  = 0;
            sound_latch_r_cs  = 0;
            sound_status_cs   = 0;
            sound_done_cs     = 0;

            z80_sound0_cs     = z80_cs( 8'h87 );
            z80_sound1_cs     = z80_cs( 8'h8f );
        end

        // Vimana 58ece46 rtl/chip_select.v 128-174 (pcb_samesame); 68000 inputs on the m68_* names
        pcb_fireshark: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );

            scroll_ofs_x_cs   = m68k_cs( 'h080000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h080002,  1 );
            fcu_flip_cs       = m68k_cs( 'h080006,  1 );

            ram_cs            = m68k_cs( 'h0c0000, 14 );

            vblank_cs         = m68k_cs( 'h100000,  1 );
            int_en_cs         = m68k_cs( 'h100002,  1 );
            crtc_cs           = m68k_cs( 'h100008,  3 );

            tile_palette_cs   = m68k_cs( 'h104000, 11 );
            sprite_palette_cs = m68k_cs( 'h106000, 11 );

            shared_ram_cs     = 0;

            m68_p1_cs         = m68k_cs( 'h140000,  1 );
            m68_p2_cs         = m68k_cs( 'h140002,  1 );
            m68_dswa_cs       = m68k_cs( 'h140004,  1 );
            m68_dswb_cs       = m68k_cs( 'h140006,  1 );
            m68_system_cs     = m68k_cs( 'h140008,  1 );
            m68_tjump_cs      = m68k_cs( 'h14000a,  1 );
            sound_latch_w_cs  = m68k_cs( 'h14000e,  1 );

            bcu_flip_cs       = m68k_cs( 'h180000,  1 );
            tile_ofs_cs       = m68k_cs( 'h180002,  1 );
            tile_attr_cs      = m68k_cs( 'h180004,  1 );
            tile_num_cs       = m68k_cs( 'h180006,  1 );
            scroll_cs         = m68k_cs( 'h180010,  4 );

            frame_done_cs     = m68k_cs( 'h1c0000,  1 );
            sprite_ofs_cs     = m68k_cs( 'h1c0002,  1 );
            sprite_cs         = m68k_cs( 'h1c0004,  1 );
            sprite_size_cs    = m68k_cs( 'h1c0006,  1 );

            reset_z80_cs      = 0;

            // no Z80-side input ports on this board
            z80_p1_cs         = 0;
            z80_p2_cs         = 0;
            z80_dswa_cs       = 0;
            z80_dswb_cs       = 0;
            z80_system_cs     = 0;
            z80_tjump_cs      = 0;

            sound_status_cs   = z80_cs( 8'h63 );

            z80_sound0_cs     = z80_cs( 8'h80 );
            z80_sound1_cs     = z80_cs( 8'h81 );

            sound_latch_r_cs  = z80_cs( 8'ha0 );
            sound_done_cs     = z80_cs( 8'hb0 );
        end

        // RallyBike c590890 rtl/chip_select.v 64-100; selects it never drives set to 0
        pcb_rally_bike: begin
            prog_rom_cs       = m68k_cs( 'h000000, 19 );
            ram_cs            = m68k_cs( 'h080000, 14 );

            scu_ram_cs        = m68k_cs( 'h0c0000, 12 );

            bcu_flip_cs       = m68k_cs( 'h100000,  1 );
            tile_ofs_cs       = m68k_cs( 'h100002,  1 );
            tile_attr_cs      = m68k_cs( 'h100004,  1 );
            tile_num_cs       = m68k_cs( 'h100006,  1 );
            scroll_cs         = m68k_cs( 'h100010,  4 );

            vblank_cs         = m68k_cs( 'h140000,  1 );
            int_en_cs         = m68k_cs( 'h140002,  1 );
            crtc_cs           = m68k_cs( 'h140008,  3 );

            tile_palette_cs   = m68k_cs( 'h144000, 11 );
            sprite_palette_cs = m68k_cs( 'h146000, 11 );

            shared_ram_cs     = m68k_cs( 'h180000, 12 );

            scroll_ofs_x_cs   = m68k_cs( 'h1c0000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'h1c0002,  1 );
            reset_z80_cs      = m68k_cs( 'h1c8000,  1 );

            frame_done_cs     = 0;
            sprite_ofs_cs     = 0;
            sprite_cs         = 0;
            sprite_size_cs    = 0;
            fcu_flip_cs       = 0;

            z80_p1_cs         = z80_cs( 8'h00 );
            z80_p2_cs         = z80_cs( 8'h10 );
            z80_system_cs     = z80_cs( 8'h20 );
            z80_dswa_cs       = z80_cs( 8'h40 );
            z80_dswb_cs       = z80_cs( 8'h50 );
            z80_sound0_cs     = z80_cs( 8'h60 );
            z80_sound1_cs     = z80_cs( 8'h61 );
            z80_tjump_cs      = z80_cs( 8'h70 );
        end

        // DemonsWorld 98522fd7 rtl/demonwld/chip_select.v 69-119; its dsp_addr/r/bio selects are tied 0 there and not carried
        pcb_demons_world: begin
            prog_rom_cs       = m68k_cs( 'h000000, 18 );
            ram_cs            = m68k_cs( 'hc00000, 14 );

            scroll_ofs_x_cs   = m68k_cs( 'he00000,  1 );
            scroll_ofs_y_cs   = m68k_cs( 'he00002,  1 );
            fcu_flip_cs       = m68k_cs( 'he00006,  1 );

            vblank_cs         = m68k_cs( 'h400000,  1 );
            int_en_cs         = m68k_cs( 'h400002,  1 );
            crtc_cs           = m68k_cs( 'h400008,  3 );

            tile_palette_cs   = m68k_cs( 'h404000, 11 );
            sprite_palette_cs = m68k_cs( 'h406000, 11 );

            shared_ram_cs     = m68k_cs( 'h600000, 12 );

            bcu_flip_cs       = m68k_cs( 'h800000,  1 );
            tile_ofs_cs       = m68k_cs( 'h800002,  1 );
            tile_attr_cs      = m68k_cs( 'h800004,  1 );
            tile_num_cs       = m68k_cs( 'h800006,  0 );   // one address, as the source's 800006-800006
            scroll_cs         = m68k_cs( 'h800010,  4 );

            frame_done_cs     = m68k_cs( 'ha00000,  1 );
            sprite_ofs_cs     = m68k_cs( 'ha00002,  1 );
            sprite_cs         = m68k_cs( 'ha00004,  1 );
            sprite_size_cs    = m68k_cs( 'ha00006,  1 );

            reset_z80_cs      = m68k_cs( 'he00008,  1 );
            dsp_ctrl_cs       = m68k_cs( 'he0000a,  1 );

            z80_p1_cs         = z80_cs( 8'h80 );
            z80_p2_cs         = z80_cs( 8'hc0 );
            z80_dswa_cs       = z80_cs( 8'he0 );
            z80_dswb_cs       = z80_cs( 8'ha0 );
            z80_system_cs     = z80_cs( 8'h60 );
            z80_tjump_cs      = z80_cs( 8'h20 );
            z80_sound0_cs     = z80_cs( 8'h00 );
            z80_sound1_cs     = z80_cs( 8'h01 );
        end

        default:;
    endcase
end

endmodule
