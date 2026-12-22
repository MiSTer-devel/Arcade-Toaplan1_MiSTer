// Core-side save-state constants for rtl/savestate (TaitoF2 9438df98 rtl/system_consts.sv:23 supplies the same name)
package system_consts;
    parameter bit [31:0] SS_DDR_BASE = 32'h3E00_0000;  // 4 slots of 4 MB; OSD "SS3E000000:400000" (PHASE7 design 1.4)
endpackage
