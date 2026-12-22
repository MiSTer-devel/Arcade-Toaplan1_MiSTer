derive_pll_clocks
derive_clock_uncertainty

# core specific constraints
# No clk_sys-to-clk_sys false path: game logic is timed from the first build (PLAN 1.6)

# fx68k microcode fetch has two cycles (ijor/fx68k fx68k.txt); the Zero Wing core carried these
set_multicycle_path -start -setup -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|microAddr[*]] 2
set_multicycle_path -start -hold  -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|microAddr[*]] 1
set_multicycle_path -start -setup -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|nanoAddr[*]] 2
set_multicycle_path -start -hold  -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|nanoAddr[*]] 1

# fx68k CCR update (fx68k.txt: not fully verified); carried from the Zero Wing core, reviewed in Phase 8
set_multicycle_path -start -setup -from {*|nanoLatch[*]}        -to {*|excUnit|alu|pswCcr[*]} 2
set_multicycle_path -start -hold  -from {*|nanoLatch[*]}        -to {*|excUnit|alu|pswCcr[*]} 1
set_multicycle_path -start -setup -from {*|excUnit|alu|oper[*]} -to {*|excUnit|alu|pswCcr[*]} 2
set_multicycle_path -start -hold  -from {*|excUnit|alu|oper[*]} -to {*|excUnit|alu|pswCcr[*]} 1
