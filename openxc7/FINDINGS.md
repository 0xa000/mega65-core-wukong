# mega65-core-wukong × openXC7 recon findings

Date started: 2026-07-25. Goal: catalogue every wrinkle in getting the Wukong
mega65-core target through ghdl + yosys + nextpnr-xilinx (openXC7), with
UberDDR3 attic RAM dropped.

## Build setup

- Source list extracted from `vivado/wukong_gen.tcl` → `openxc7/vhdl.lst` (143
  + 2 added) and `openxc7/verilog.lst` (28; DDR3 trio dropped, `opl3.vh` is an
  include).
- UberDDR3 (`ddr3_controller.v`, `ddr3_phy.v`, `ddr3_top_wukong.v`) replaced by
  `openxc7/ddr3_top_wukong_stub.v` (acks all wishbone, returns 0, calib=1) so
  `sdram_controller_wukong.vhdl` + `slow_devices` still elaborate.
- Generated VHDL (hyppo, charrom, shadowram, colourram, oskmem, termmem,
  version) produced by `make preliminaries`. The "broken build" was just empty
  submodules: `Ophis` and `cbmconvert` needed `git submodule update --init
  --force` (they existed in .git but had empty worktrees).
- `driverom1541.vhdl` generated with zero-filled ROM images via
  `src/tools/mkdriverom` (real 1541 ROMs live outside the repo). Dead code
  (`if false generate` in iomapper) but GHDL still analyzes it.

## Wrinkle catalogue (analysis phase — all resolved, ghdl -m exits 0)

1. **VHDL standard must be 93, not 08.** `sid_voice.vhdl` uses `release` as an
   enum literal (reserved word in VHDL-2008). The repo's own sim flow uses
   ghdl default std. Flow uses `--std=93 -fsynopsys -frelaxed`.
2. **UNISIM: components-only library required.** Full Vivado unisim sim models
   fail analysis under `-fsynopsys` (XADC.vhd `=` overload ambiguity vs
   std_logic_signed). Fix: analyze only `unisim_VCOMP.vhd` (component decls)
   into a local `unisim` lib → all primitive instances stay blackboxes, which
   is what synth_xilinx wants anyway. Same trick as wukong-hdmi's blackbox
   package, generalized.
3. **XPM library needed** (`vga_to_hdmi.vhdl`, `upscaler.vhdl`:
   xpm_cdc_single/array_single/pulse/handshake). Fix: analyze Vivado's
   `xpm_VCOMP.vhd` into an `xpm` lib; feed `xpm_cdc.sv` to yosys via
   `read_verilog -sv` for implementations.
4. **Mixed-language `entity work.X` bindings are Vivado-only.** GHDL needs
   component instantiation (unbound component → yosys blackbox → linked to the
   Verilog module by name). Sites patched:
   - `sid_6581.vhdl`: 3× `sid_voice_8580` → component (declaration added).
   - `slow_devices.vhdl`: `opl2` → component (declaration already existed in
     the file — only the instantiation needed changing!).
   - `internal1541.vhdl` (dead code): needs units `cpu6502` and `driverom1541`
     at analysis; added `simple_cpu6502.vhdl` + generated `driverom1541.vhdl`
     to the file list instead of patching.
5. **Port range mismatch** `keyboard_complex` → `keyboard_to_matrix_wukong`:
   `matrix_col_idx : integer range 0 to 8` vs driving signal `range 0 to 15`.
   Vivado tolerates, GHDL errors. Widened to 0..15 (matches the standard
   `keyboard_to_matrix.vhdl`).
6. **VHDL-93 buffer-port association**: `audio_out_test_tone.vhdl` connected
   audio_clock's `out` formals directly to its own `buffer`-mode ports
   (illegal in 93, OK in 08). Rerouted through internal `_i` signals.

Remaining analysis warnings: 67, all benign (unbound blackbox instances,
default-configuration notes, name hiding).

## Synthesis phase

7. **Vivado 2023.2's `xpm_cdc.sv` no longer parses in yosys** (macro-heavy SV,
   `ifdef sim-only registers). Wrote plain-Verilog implementations of the four
   used primitives in `openxc7/xpm_cdc_impl.v` (single, array_single, pulse,
   handshake) following documented XPM behaviour, with ASYNC_REG attributes.
8. **`// synthesis translate off` (space, no underscore)** in `6502_top.v` and
   `6502_ucode.v`. Vivado accepts both spellings; yosys only honors
   `translate_off`/`translate_on`. Without it, a sim-only `$finish` in
   6502_top.v is a hard yosys error. Patched to underscore form (Vivado
   accepts it too → upstreamable). Note: in 6502_ucode.v the guarded block is
   the microcode-ROM default-init loop, so skipping it matches Vivado
   semantics exactly.

First GHDL-elaboration sweep found 9 errors in 6 files (then a ghdl crash,
`CONSTRAINT_ERROR elab-vhdl_context.adb:756`, presumably error-recovery
fallout — worth a ghdl bug report if reproducible in isolation):

9. **gs4510 math unit output bus is a registered internal tristate** — all 16
   units (multiply32 ×8, shifter32 ×4, divider32 ×4) drive
   `math_output_value_low/high`, each outputting 'Z' when not selected.
   Vivado converts internal tristates to muxes; GHDL synth refuses multiple
   drivers outright. Fix: per-unit output array + explicit mux selected by
   `math_output_counter` delayed one mathclock cycle (cycle-exact with the old
   bus, since exactly one unit drove per cycle). Units' 'Z' branches removed
   (hold last value instead).
10. **viciv `palette_fastio_address` assigned in both comb and clocked regions
    of the giant register process** (line 1304). GHDL: "clocked logic requires
    clocked logic on else part". Fix: clocked write path renamed to
    `palette_fastio_address_reg`; comb read path gets default
    `<= palette_fastio_address_reg` and overrides during palette reads.
11. **ram32x1024 (palette RAM) is the Vivado shared-variable TDP template**
    written from two processes (cpuclock + pixelclock). GHDL refuses
    multi-process shared-variable writes. Both instantiations tie `web` to
    zeros, so port B write loop deleted → single-writer, dual-clock read.
12. **pixel_driver `cv_pixel_strobe` double-driven**: concurrent selected
    assignment (from the 3 frame generators) AND a clocked assignment in the
    composite-video process. `cv_pixel_strobe_int` was declared but unused —
    clocked assignment redirected there. Revisit if composite video is ever
    wanted (probably an upstream bug: _int looks like an unfinished rename).
13. **iomapper `capslock_from_keymapper` double-driven**: keymapper's
    `capslock_out` + c65uart's `porte(0)` (inout formal counts as a driver for
    the whole port even though the drive loop skips bit 0). Fix: c65uart port
    split — `porte` narrowed to (7 downto 1), new `capslock_in : in` port.
14b. **sprite.vhdl: variable default value depends on a signal**
    (`variable sprite_number_mod_4 ... := (sprite_number mod 4) * 2`). GHDL
    synth rejects signal-dependent variable initializers. Moved computation to
    the top of the process body (sprite_number is constant per instance).
14c. **ps2_to_matrix.vhdl: clocked process with combinational tail** reading
    the clocked region's variables (keyram write logic after `end if` of
    rising_edge). Moved the tail inside the clocked block — behaviour
    identical (signals still transition post-edge, RAM samples next edge).
14. **framepacker uses dynamically-bounded slices** (`bit_queue(31 - (len-8)
    downto 0) <= ...`) — GHDL: "slice bounds must be constant or dynamic
    (canonical form)". It's the ethernet video streamer, on the strip list
    anyway → replaced by `openxc7/framepacker_stub.vhdl` in vhdl.lst.

15. **ghdl-yosys-plugin importer: "wire not found for $posedge"** while
    importing iomapper, even though standalone `ghdl --synth` succeeds.
    Debug technique that found it: `ghdl --synth --out=verilog` and grep the
    netlist for `posedge` outside `always @` headers → found
    `assign n673 = 1'b0; // posedge` feeding a mux on `key_presenting`.
    Root cause: `key_presenting : inout` on c65uart (with default) is only
    ever *read* there, but the phantom inout driver + iomapper's real clocked
    driver made GHDL synthesize an edge-as-value resolution net. The plugin's
    get_src() has no case for Id_Posedge → hard error. Fixed by changing the
    port to `in`. (Two upstream reports possible: plugin should at least name
    the offending net; mega65-core should not declare read-only ports inout.)
    Watch for the same pattern on other read-only inout ports (machine.vhdl
    has several: j21out, slow_prefetched_request_toggle, hpd_a, i2c pads...).

16. **Verilog→VHDL references need extra GHDL tops.** monitor_ctrl.v
    instantiates the VHDL entities `uart_rx_buffered` and `UART_TX_CTRL`
    (Vivado binds these by name across languages). Their src/verilog/*.v
    namesakes are empty port-shells (Vivado-side blackboxes) — linking those
    would silently kill the serial monitor. GHDL only gives *top-level*
    modules unmangled names, so the fix is: drop the .v shells from
    verilog.lst and elaborate the two entities as additional `ghdl` tops in
    the same yosys run (the plugin's `ghdl` command is happily re-invocable;
    already-imported blackboxes are skipped, only non-blackbox re-definition
    is an error, ghdl.cc:699). Notes: (a) they also need their own `ghdl -m`
    passes — they're outside container's VHDL dependency cone; (b) GHDL
    preserves the *source-code case* of entity/port names (`UART_RX` stays
    uppercase), and the Verilog instantiations match the VHDL source
    spellings exactly, so case-sensitive yosys linking Just Works — no
    renames needed.

17. **monitor_mem.v blocking-assignment RAM defeats yosys memory inference.**
    The 4KB monitor program RAM uses the write-first idiom
    `ram[addr] = di; do = ram[addr];` (blocking). Vivado infers a write-first
    BRAM; yosys's Verilog frontend mem2reg's it into 32k flip-flops + a
    4096-way byte mux ("Replacing memory \ram with list of registers",
    because of the blocking read-after-write on line 531). Beyond wrecking
    the LUT budget, PROC_MUX then crawls: measured 17 words/min over 8195
    per-word decoders ≈ 7 h for that one pass. Fix: switch the always block
    to non-blocking (`<=`) — standard BRAM template, infers cleanly. Semantic
    delta: read-during-write to the same address now returns old data
    (read-first) instead of new; the monitor CPU never reads and writes the
    same address in one cycle, so this is harmless. Upstreamable, but note
    monitor_mem.v embeds the generated monitor program image — check whether
    the file is regenerated by the monitor build before PRing.
    (Same mem2reg warning fires for small opl2/envelope register arrays —
    those are a few words each and fine as registers.)

18. **yosys assert on dual-clock shared-variable RAMs** (`Assert 'port.clk ==
    wport.clk' failed in kernel/mem.cc:532`, during MEMORY_DFF). GHDL models
    a shared-variable read from a second process as a transparent/collision
    read port; when that port's clock differs from the write port's, yosys's
    memory model can't represent it and hits an internal assert instead of a
    graceful error (upstreamable yosys/plugin issue). Triggered first by
    colourram (`ram8x32k`: write+read on clka, read on clkb). Live modules
    with the same pattern, all actually single-writer: colourram, shadowram
    (chipram), ram32x1024 (palette), sid_coeffs (web tied to '0' at its only
    instantiation, and clka=clkb there anyway). Fix for all four: `shared
    variable` → `signal`, `:=` → `<=`, and delete sid_coeffs' dead port-B
    write. Semantic delta: shadowram/ram32x1024 port-A read-during-write now
    returns old data instead of new (write-first → read-first); no user
    reads and writes the same address in one cycle. dpram8x4096/driverom/
    driverom1541/chipram8bit share the template but are dead code (never
    imported into the netlist) — left untouched.

19. **Round-9 full synthesis "succeeded" but chipram landed in LUTRAM: 24576×
    RAM128X1D + ~24k LCs of muxing** (more SLICEM LUTs than the chip has).
    Root-cause chain, proven with reduced test cases (scratchpad/memtest):
    - GHDL's VHDL signal semantics make every RAM read "old data" →
      the shared write+read port needs BRAM WRITE_MODE=READ_FIRST
      (`rdwr old` in yosys memory_libmap terms).
    - synth_xilinx passes `-D HAS_CONFLICT_BUG` for xc7 (the S6/V6
      READ_FIRST-with-async-clocks erratum): in brams_xc4v.txt, READ_FIRST
      then requires *both TDP ports in one clock domain* (`clock posedge
      "C"`).
    - shadowram = write+ungated-read on ClkA, read on ClkB → no valid BRAM
      mapping → silent fallback to $__XILINX_LUTRAM_DP_. (With `ram_style=
      block` attribute — which GHDL forwards! — it errors "no valid mapping"
      instead.)
    - 1w+1r cross-clock (no shared port) maps fine: 96 RAMB36E1.
    Fix: gate the same-clock read with the write's else-branch → the shared
    port becomes NO_CHANGE mode, which has no clock-domain restriction.
    Semantic delta: during a write cycle the read output holds its previous
    value instead of returning the old memory word — no consumer cares.
    Applied to: shadowram (chipram), ram32x1024 (VIC-IV palette), sid_coeffs,
    charrom (NB: charrom.vhdl is a *generated* file — the fix must go into
    the generator for a real PR; colourram was already gated this way, which
    is why it mapped to BRAM).
    Upstream angle: memory_libmap could allow READ_FIRST + async clocks when
    the cross-port collision is a don't-care, or at least warn when a forced
    fallback explodes a memory into >1000 LUTRAM cells.

20. **Leftover netlist junk for nextpnr**: 102 `$_TBUF_` cells (fastio 'Z'-bus
    internal tristates; also the source of the 16 harmless "multiple
    conflicting drivers" check warnings) and 2 `$print` cells (report
    statements). nextpnr-xilinx accepts neither. Fix in flow: `tribuf -merge
    -logic` after the ghdl imports (same tristate→one-hot-mux conversion
    Vivado does) and `delete t:$print` before write_json.

## Utilization vs xc7a100t budget

Round 12 (2026-07-26), flattened netlist, all memories mapped sanely,
tristates converted, nextpnr-ready:

| resource   | used                    | budget (xc7a100t)   | note |
|------------|-------------------------|---------------------|------|
| LCs (est.) | 33,739                  | 63,400 LUT6         | 53% — comfortable |
| LUT cells  | 47,522 (+ FF 25,172)    |                     | |
| BRAM       | 120×RAMB36 + 12×RAMB18  | 135 RAMB36          | ≈126 equiv = 93% — the real pinch point |
| DSP48E1    | 116                     | 240                 | fine |
| LUTRAM     | 256×RAM256X1S + 27×RAM128X1S | SLICEM budget  | small stuff, fine |

(Hierarchical round-10b estimate was 54k LCs; flattening enabled cross-module
optimization, -38%.) Sound/OPL tie-off (user-approved option) would free
roughly 3-4k LCs and a few BRAMs if ever needed.

Flow notes: `hierarchy -top container; flatten; tribuf -merge -logic;` before
`synth_xilinx -flatten`, then `delete t:$print; delete t:$scopeinfo;` before
write_json (nextpnr chokes on all three cell/construct kinds).

21. **openXC7 nextpnr-xilinx cannot pack single-port LUTRAM primitives**:
    RAM32X1S/64X1S/128X1S/256X1S all hit "Cannot pack unsupported primitive"
    (pack_dram.cc:434) — only the dual-port D variants and the RAM32M/64M
    multi-bit forms are implemented. yosys's memory_libmap freely emits
    RAM256X1S/RAM128X1S for single-port LUTRAMs (oskmem, termmem, …). Fix:
    `openxc7/lutram_s_map.v` techmap rewriting RAM128X1S → RAM128X1D (dual
    read port unused) and RAM256X1S → 2×RAM128X1D + WE decode + output mux;
    run after synth_xilinx, before write_json. Gotcha: because the map runs
    post-synth, its glue must be explicit LUT2/LUT3 primitives — RTL
    operators stay as generic $and/$not/$mux cells, which nextpnr's timing
    analyser then rejects ("incomplete specification of timing ports" — the
    round-3 P&R failure after the TRNG fix). (Upstream candidates: teach
    pack_dram the S variants, or make synth_xilinx's lutram library
    nextpnr-aware.)

22. **neoTRNG ring oscillators are fatal combinatorial loops for nextpnr.**
    gs4510's trng0 (neoTRNG V2) builds entropy from latch/inverter chains
    (`inv_chain_s/_l`) — deliberate combinational loops, guarded in Vivado by
    ALLOW_COMBINATORIAL_LOOPS attributes that yosys/nextpnr ignore. nextpnr
    packs them fine but dies building the timing graph ("timing analysis
    failed due to presence of combinatorial loops"). Fix: neoTRNG has a
    built-in `IS_SIM` generic that swaps the oscillators for a clocked
    16-bit LFSR — set `IS_SIM => true` at the gs4510 instantiation
    (gs4510.vhdl:1594). Randomness quality drops from TRNG to PRNG ($D7EF
    CPU random register); acceptable for bring-up, revisit if real entropy
    is ever needed (e.g. seed from jitter between the many clock domains).

23. **monitor_top.v's `(* keep_hierarchy *)` survives every flatten and
    breaks nextpnr timing.** The Verilog serial monitor (module name
    `uart_monitor`) carries a keep_hierarchy attribute, so `flatten` and
    `synth_xilinx -flatten` both leave it (and its nested `microcode`
    module) as a hierarchical island. nextpnr-xilinx silently treats the
    instance as an untimed blackbox → "timing analysis failed" with
    baffling loop-ish messages pointing at the nets on its boundary
    (rounds 3-4 red herring after the real loops were fixed). Fix in flow:
    `setattr -mod -unset keep_hierarchy; setattr -unset keep_hierarchy;
    flatten;` after synth. (nextpnr could error loudly on non-primitive
    cell instances instead.)

24. **Undriven 'x' bits also kill nextpnr's timing walker with the same
    error.** monitor_top.v declares `key_scancode`/`key_scancode_toggle` as
    output regs but never assigns them (unimplemented feature); yosys emits
    'x' constants, and any LUT input tied to 'x' leaves the timing-budget
    BFS unable to complete → same "timing analysis failed" message as a real
    loop. Vivado ties undriven regs off silently. Fix in flow: `setundef
    -zero` after flatten. Lesson for debugging this error class: check the
    "remaining fanin" LUT's input bits in the JSON — 'x' bit = undriven,
    named bit = trace the driver (blackbox/hierarchy island), only loops of
    actual LUTs are real combinational cycles.

25. **No XADC bel in the openXC7 chipdb** — placement fails on
    `fpgatemp0.xadc_inst` ("no Bels remaining of type 'XADC'"). fpgatemp is
    just the die-temperature readout (hypervisor register). Stubbed with a
    constant ~40degC reading (`openxc7/fpgatemp_stub.vhdl`, swapped in
    vhdl.lst). Note the round-6 milestone though: timing analysis PASSED and
    constraint-based placement ran (214 cells) — the XDC parses and IO/clock
    placement works.

26. **HeAP analytical placer hangs (or is pathologically slow) on the full
    core**: after "Running main analytical placer" it produced zero output
    for 3.7 h of pegged single-core CPU (memory stable), on ~120k cells
    with 93% BRAM occupancy. Suspect legalization thrash on the nearly-full
    BRAM columns. Killed; retrying with `--placer sa` (streams progress, so
    slow vs stuck is at least observable). Vivado reference point for the
    same design: complete synth+P&R ≈ 15 min.

27. **SA placer baseline: fails chain legalization after 2.8 h.** Full-fat
    core (135,448 packed cells), `--placer sa`: initial placement 61 min,
    annealing 165 iterations (~36 s/iter) converging 21.3M → 20.8M wirelen,
    then "Legalising relative constraints... ERROR: failed to place chain".
    The chains are NOT the problem: longest is 22 CARRY4 (~22 slices), all
    1,262 chains trivially column-sized. Contributing factor: nextpnr packs
    50,083 LUT1 bels vs ~7.7k LUT1+INV in the netlist — it materializes
    ~42k route-through LUT1s (suspect: MUXCY DI/AX legs, where Vivado uses
    the O5 half-LUT instead), inflating fracturable-LUT utilization from
    ~55% to ~77%. At that pressure the SA legalizer can't slot a 22-high
    chain. VERDICT for the recon: the unmodified core does not place with
    either fork placer (HeAP hangs ≥3.7 h silent, SA fails legalization).
    Next: carve tier-1 peripherals + tighter synthesis, and the himbaechel
    comparison (task #8).

28. **Root cause of the chain-legalization failures: name-order legalization
    + tile poisoning.** In nextpnr common/place_common.cc,
    `legalise_constraints()` walks chains in cell-name order; each legalised
    chain is locked STRENGTH_STRONG (`lockdown_chain`), and `valid_loc_for()`
    rejects ANY tile containing a strong cell. So hundreds of short carry
    chains lock first and fragment the SLICE columns, and the six 22-tile
    math-unit chains (88-bit adders) that sort late find no clean column —
    even at ~50% utilisation (carved netlist, 62,122 cells, failed identically
    to the 135k full-fat one). Fix applied to the local fork: legalise chains
    longest-first (stable sort roots by recursive chain size) — standard
    bin-packing order; short chains still fit the gaps afterwards.
    Strong upstream candidate for openXC7 (and the same pattern exists in
    upstream nextpnr's placer1 lineage).

29. **Carve results** (9 stubs: multisid, audio_complex, opl2+12 helper .v,
    ethernet, buffereduart, iec_serial, touch, mouse_input pass-through,
    visual_keyboard pass-through, rain pass-through; plus -abc9): packed
    cells 135,448 → 62,122. All fastio-facing stubs idle at 'Z' (shared
    tristate bus — a constant-0 stub would fight the bus after tribuf
    conversion; multisid nearly shipped that way).

## nextpnr

(chipdb at `<work>/openxc7/nextpnr-xilinx/chipdb/xc7a100tfgg676-1.bin`;
`--freq 40 --timing-allow-fail`; NEXTPNR_EXTRA="--placer sa" for the SA placer)

## Himbaechel evaluation (pivot 2026-07-27)

Context: community intel (mega65+nextpnr insider) — the openXC7 nextpnr-xilinx
fork is a dead end; upstream nextpnr's himbaechel xilinx uarch is the living
codebase and has already run simplified mega65-cores. Pivot ladder: blinky →
MMCM → HDMI → carved mega65. Tree: `<work>/openxc7/
nextpnr-himbaechel` (upstream YosysHQ/nextpnr master).

H1. **Build**: `cmake -B build -DARCH=himbaechel -DHIMBAECHEL_UARCH=xilinx
    -DHIMBAECHEL_PRJXRAY_DB=<db> -DHIMBAECHEL_XILINX_DEVICES=xc7a100t`.
    The build generates `chipdb-xc7a100t.bin` itself (gen/xilinx_gen.py →
    bbasm). IMPORTANT: point the prjxray db at the fork-tree checkout
    `nextpnr-xilinx/xilinx/external/prjxray-db` (commit 381966a) — the
    installed prjxray-db-openxc7 r264 lacks OSERDES W10/W14, needed for
    HDMI (known from the HDMI debugging).

H2. **Rung 1, plain blinky: works end-to-end, HARDWARE-CONFIRMED**
    (2026-07-27). `synth_xilinx` → `nextpnr-himbaechel --device
    xc7a100tfgg676-1 -o xdc=... -o fasm=... --router router2` → fasm2frames
    → xc7frames2bit → openFPGALoader. Artifacts in
    `<work>/openxc7/himbaechel-wukong/blinky/`.

H3. **Himbaechel inherited the fork's MMCM loop-filter bug** (shared
    write_mmcm lineage): filter word written to FILTREG1_RESERVED, TABLE
    hardcoded 0x3d4, POWER_REG 0xffff — the exact non-locking configuration
    root-caused in the wukong MMCM saga. Ported the hardware-validated fix
    to `himbaechel/uarch/xilinx/fasm.cc`: TABLE = filter_lookup[M-1],
    FILTREG1_RESERVED = 0x8, POWER_REG = 0x100 integer / 0x9900 fractional.
    After the patch the emitted fasm is bit-identical to the known-good
    fork build (TABLE/FILTREG/POWER/LKTABLE all match). Rung 2
    HARDWARE-CONFIRMED 2026-07-27 (LEDs blink = MMCM locks).
    → upstream PR candidate (YosysHQ/nextpnr).

H4. **Himbaechel inherited the OUT_DIFF-on-TMDS_33 bug too** (fork PR 1):
    no `is_tmds33` guard before `write_bit("OUT_DIFF")` — hardware-proven
    to disable the TMDS driver ("no transmitter present"). Guard ported to
    himbaechel fasm.cc. → upstream PR candidate.

H5. **Chipdb gap: MMCM CLKOUTxB pins have no wire mapping.** wukong-hdmi
    routes (see H6) but router1's legality check errors "No wire found for
    port CLKOUT1B" — GHDL emits nets for VHDL `open` ports, and the
    B-outputs (CLKOUT0B/1B/2B/3B) have no bel-pin→wire entries in the
    generated chipdb. Workaround: strip dangling B-output connections from
    the JSON. Real fix: chipdb generator/meta.

H7. **Rung 3, wukong-hdmi: HARDWARE-CONFIRMED 2026-07-27** — full 640x480
    DVI test card (all colour bars), LED0 solid (MMCM lock), LED1 flashing.
    Routed Fmax 33.45 MHz @ 25 required. Crucially: NO matched-track
    routeClock hack needed — himbaechel's clock router + real OSERDES
    timing handle CLK/CLKDIV alignment on their own (the fork needed a
    custom BFS restriction for this). Required the H3+H4 ported fixes and
    the H5 dangling-CLKOUTxB workaround.

H8. **mega65-on-himbaechel netlist/XDC adaptations**: (a) XDC parser is
    stricter than the fork's — no `set_property -dict {...}` (expanded to
    plain pairs by script), no `get_cells`/`get_iobanks` targets (dead DDR3
    LOCs commented), `create_generated_clock`/`set_false_path` ignored with
    warnings (STA consequence: derived clocks unconstrained — revisit);
    (b) chipdb lacks ICAPE2 (fork had it) — mega65's reconfig block uses it
    write-only for core switching, output unread → cell deleted from the
    JSON (core switching disabled for bring-up); (c) same dangling
    MMCM/PLL output strip as H5 (36 connections).

H9. **mega65-on-himbaechel blocker (IN PROGRESS): SRL+FF clusters fail
    validity at every anchor on the chip.** Static placer converges
    beautifully (overlap COMB 9.9%/FF 1.7%/RAM 0%/DSP 0% in ~27 min;
    the BRAM legalise marathon was our bel_area[RAMB36]=0x0 fix away from
    fast). But strict legalisation stalls forever on an SRL16E-derived
    cell ('$auto$ff.cc:337:slice$239129', is_srl=1 in=6, clustered with
    its FF at constr_z=+2). Custom stall-probe instrumentation (added to
    placer_static.cc + explain-threading through the uarch validity code)
    shows: getClusterPlacement struct-fail=0, validity-fail=6437, VALID=0
    across a whole-chip anchor sweep — structurally placeable everywhere,
    validity-rejected everywhere, including SLICEM anchors where a lone
    SRL should be legal (minimal single-SRL16E design places fine).
    Also: the inner search loop in legalise_placement_strict has NO
    termination for a never-valid cell (only exit needs >=1 valid
    candidate; safety valve counts queue pops, not inner iterations) —
    that's the true mechanism of the "silent hang" failure mode, and
    explains the fork-HeAP hang symptom class too. Upstream-worthy on its
    own.
    RESOLVED — root cause was a PACKER bug: `pack_lutffs` (himbaechel
    xilinx uarch pack.cc) has a clock/control-set compatibility check
    (`can_add_ff_to_cluster`) on the "LUT already clustered" branch, but
    the fresh-LUT branch pairs LUT+FF UNCONDITIONALLY. For an SRL/LUTRAM
    driver the slice write clock is the slice CLK, which the paired FF
    must share — the mega65 netlist had an SRL16E (CLK=net A) clustered
    with an FDRE (C=net B), provably different nets in the JSON, so the
    validity check (FF-clk-vs-wclk, xilinx_place.cc:342) correctly
    rejected every bel on the chip. Fix: in the fresh-LUT branch, skip
    pairing when the LUT has a CLK port and the FF's CK net or CLK
    polarity differs. Diagnosed via three rounds of custom stall-probe
    instrumentation (struct/avail/validity classification over whole-chip
    anchor sweeps + explain-threading + tile-type tags).
    THREE upstream PR candidates from this one hunt:
    (a) pack_lutffs clock check (the bug fix),
    (b) stall detection in placer_static's strict legaliser (turn the
        infinite loop into a diagnostic error),
    (c) bel_area[RAMB36E1] 0x0 → 1x6 (BRAM density modeling; cut BRAM
        legalisation from ~40 min of rip-up cycling to fast convergence).

H10. **SRLC32E Q31 cascade unimplemented** (`// FIXME: Q31 support` in
    pack.cc; the fork had the same gap) — router setup dies "No wire found
    for port Q31". mega65 had exactly one Q31 user, a fixed 32-deep delay
    with the addressed Q output dangling — netlist workaround: tie A=31
    and move Q31's load to Q (bit-identical function). Proper fix needs
    cascade clustering (MC31 only reaches the next LUT in-slice).

H11. **Placement checkpointing (user idea) — upstream FR material.**
    `--write placed.json` does save NEXTPNR_BEL per cell, but reloading
    that json into himbaechel-xilinx re-runs the pack stage on already-
    packed cells and dies ("Unexpected IOBUF BEL"), plus `-o xdc=` on
    reload double-applies LOC/IOSTANDARD ("found multiple properties").
    Repro: 7s HDMI design, run with --write, reload output. FR ask:
    pack idempotency on reload, or --no-pack/--no-place resume flags, or
    a real checkpoint format. Would have saved ~6×35 min in this session's
    debug loop alone.

H12. **BRAM cascade placement + router VCC self-conflict (the last two
    routing blockers).**
    (a) Cascaded RAMB36 pairs (48 in shadowram) had no placement
    relationship; CASCADEOUT→CASCADEIN are dedicated adjacent-site wires →
    "Failed to route arc". Fixed: pack_bram clusters each pair, and a new
    XilinxImpl::getClusterPlacement override places the partner via a
    precomputed next-RAMB36-in-column map (bel z indices are NOT uniform
    across BRAM tiles — at (x,y+5,z=1) you may find a FIFO18E1_RDCLKINV —
    so BaseArch's fixed-offset cluster placement cannot express this;
    also: grid Y increases downwards, cascade partner is at SMALLER y, and
    column spacing alternates 5/6 at clock-region rows).
    (b) Router2 then livelocked at exactly 6 overused wires for 3000+
    iterations (no stall detection — same unbounded-fixed-point defect
    class as the legalizer). Custom periodic overused-wire diagnostics
    showed all 6 wires used twice by $PACKER_VCC_NET with no arch-bound
    net: three stacked-SRL 5LUT/6LUT pairs share physical input pins, and
    both cells' packer-added A1→VCC ties create two same-net sinks on one
    wire — reconvergent same-net arcs = permanent self-conflict.
    fixup_placement's LUT-connectivity dedupe explicitly skipped
    memory/SRL pairs. Fixed: drop the 5LUT's duplicate tie when the 6LUT
    connects the same net to the same shared pin.
    Both upstream PR candidates; ditto the router2 periodic overuse
    diagnostics themselves.

H13. **ROOT-CAUSED (2026-07-28): router2 constant-net ripup is a no-op —
    upstream bug in commit fe528400.** The livelock at 6 wires was NOT a
    WireId alias. Diagnostic history, in order:
    - Alias-scan (enumerate ALL per-net entries resolving to the
      conflicted flat wire index) disproved the alias theory and exposed
      the invisible second holder: every conflicted wire is held by BOTH
      $PACKER_VCC_NET and $PACKER_GND_NET (the original one-holder print
      sat in the first-net-seen branch of update_congestion, so the
      partner could never appear). VCC enters the INT IMUX via its
      VCC_WIRE tie pseudo-pip, GND via GFAN1; both continue into the same
      CLB LUT input (CLBLM_M_A1 / CLBLL_LL_B1) as a route-through.
    - Sink-naming pass: NO arc of either net terminates on these wires
      (they're intermediate route-through hops), and refcount == iteration
      number exactly (50 at iter 50, 5550 at iter 5550) → every re-route
      re-binds the same path without any matching unbind.
    - Root cause, common/route/router2.cc ripup_arc: upstream fe528400
      ("archapi: Add new API for global constant routing", the gowin
      const-network feature) added to the unbind-walk condition
      `net->constant_value == IdString() || getWireConstantValue(cursor)
      == net->constant_value`. For a constant net this keeps walking only
      WHILE standing on const-valued wires — but the walk starts at the
      sink, on general routing, so it terminates before unbinding a
      single wire. Every ripup_arc on a constant net is a silent no-op:
      congestion on contested taps can never resolve, and refcounts leak
      +1 per iteration. The intended semantics (mirroring the bind side,
      which roots each const arc at a "tap" wire bound with a null pip —
      route_arc's const_mode midpoint bind, and bind_and_check's
      const-value break) is: walk from the sink unbinding until the
      route-tree root (entry with pip == PipId()), which is src for
      normal nets and the tap for const nets.
    - FIX (in tree, upstream PR candidate): ripup_arc loop becomes
      `while (cursor != src) { pip = entry.first; unbind; if (pip ==
      PipId()) break; cursor = getPipSrcWire(pip); }`. This unbinds the
      tap too, balancing the per-arc midpoint bind.
    Affects EVERY himbaechel arch using constant routing (xilinx, gowin):
    any design where a const-net arc ever needs rerouting can livelock.
    Upstream: this + stall-detection is a meaty router2 bug report; the
    ripup fix is the highest-value PR candidate in the tree.
    VERIFIED 2026-07-28 (pnr_fix.log): routing converged to 0 overused in
    30 iterations (previously livelocked at 5600+). STA reports cpuclock
    38.56 MHz vs 40.50 MHz target (5% miss, logged as the run's 1 error)
    but the flow completed and wrote the fasm. fasm2frames (fork-tree
    prjxray db) + xc7frames2bit produced container.bit (3.8 MB) and it
    loads on the Wukong (DONE high) — the first mega65-core bitstream
    through a fully open toolchain. Behavior on hardware TBD.

H6. **Router2 is dramatically faster than the fork's router**: full
    wukong-hdmi routed to zero overuse in 14 iterations / 3.96 s (the fork
    took minutes on the same design). STA also actually times MMCM-derived
    clocks (the fork's fell to TMG_IGNORE).

H14. **A/B: the fixup shared-pin dedupes (SRL + general) are OBSOLETE.**
    With the H13 ripup fix in place, reverting both dedupe hacks still
    routes to 0 overused (50k→51→2→0 in ~25 iters) — they were symptom
    patches for the ripup bug (the "VCC self-conflicts" were leaked stale
    bindings, not genuine double-sinks). Bonus: the no-dedupe build's
    cpuclock came in at 40.44 MHz vs 40.50 target (0.15% miss vs 5%).
    Do NOT carry these patches upstream.

H15. **Hardware bring-up debugging (2026-07-28, serial monitor at 2Mbaud
    on uart_txd=E3/rsrx=F3).** First boot: HDMI test-card-perfect garbage
    screen ("random characters"). Root-cause trail, in order:
    - BRAM INIT propagation confirmed good: 7,197 nonzero INIT lines /126
      BRAM tiles in the fasm; hyppo ROM verified byte-perfect over the
      CPU bus (JMP table at $FFF8000 matches source hyppo.vhdl exactly).
    - The MEGA65 serial monitor WORKS under openXC7 (banner, r/m/s/f/b/t/g
      commands) — an excellent debug platform for bring-up.
    - CPU per-instruction execution is CORRECT: single-stepped ~60
      instructions of real hyppo boot ($8100 → $A59E → JSR $A517 → audio
      mixer init loop) with every opcode, branch, JSR/RTS and I/O write
      matching the ROM disassembly. Hardware breakpoints work (bA59E).
    - At FULL SPEED the CPU derails within ~10^2-10^3 instructions. The
      hypervisor stack (in hyppo BRAM, write-tested OK) preserved the
      evidence: first JSR frame correct, then frames pointing into low
      memory. Crash attractor PC=$B5B5 where the pending RTS return was
      $A5B5 — and EVERY bad PC ever observed is a doubled byte (B5B5,
      B7B9-adjacent wanders, reset-time "vector"). Signature: 16-bit
      values assembled from two sequential 8-bit reads get one byte in
      both halves, ONLY during back-to-back (pipelined) accesses.
      Stepped execution (quiescent pipeline between instructions) never
      fails. Candidates: marginal cpuclock path that STA under-reports,
      or a miscompiled fetch/read-overlap handshake in gs4510.
    - The monitor's own memory-WRITE engine shows a sibling fault:
      s-command bytes land duplicated (each odd-indexed byte written
      twice) into chipram; single-byte writes to hyppo BRAM land clean —
      region-dependent, deterministic, reads always perfect. Monitor
      runs on cpuclock/uartclock=cpuclock: plausibly the same root cause.
      (Also on the suspect list: our monitor_mem.v blocking→non-blocking
      conversion changed read-during-write from write-first to read-first
      for the monitor CPU's firmware RAM — to be A/B'd separately.)
    - Red herring for the record: garbage RAM reads as $13 = BPL rel16 on
      the 4510, so "wild branch targets" in the trace were CORRECT
      execution of 16-bit branches with offset $1313. The isolated branch
      sign-extension expression (gs4510.vhdl:7635) synthesizes correctly
      through ghdl+yosys (leaf repro eval-verified).
    - Discrimination experiment: CLKOUT4_DIVIDE 40→50 patched directly in
      container.json (netlist-level PLL param edit, no resynthesis) →
      cpuclock 32.4 MHz (STA PASS, 25% margin), video clocks untouched.
      NB: uartclock=cpuclock, so the monitor baud scales to 1.6Mbaud.
      VERDICT (container3.bit): failure IDENTICAL at 32.4 MHz — same
      doubled-byte PCs, same BRK-wander, monitor alive at 1.6Mbaud
      (proving the clock change took). TIMING EXONERATED. The fault is a
      deterministic logic miscompile (ghdl+yosys) in gs4510's memory-read
      pipeline, exercised only by back-to-back accesses (full-speed
      execution), never by stepped execution. Interesting asymmetry: JMP
      $nnnn 16-bit operand fetch works at speed, RTS's two stack pops
      byte-double — suspicion falls on the stack-pop state sequencing /
      memory_read_value latch timing in the synthesized netlist.
      ROOT CAUSE FOUND (user's hunch: "we patched other VHDL — factor?"):
      NOT a toolchain miscompile — OUR OWN async→sync read conversion on
      hyppo.vhdl. hyppo/charrom/colourram/shadowram are GENERATED,
      GITIGNORED files, so the git-diff patch audit missed them. The
      original hyppo read (still present, commented out) is COMBINATIONAL
      (`data_o <= ram(address)` outside the clocked block, 'Z' when
      deselected); upstream mempacker.c emits the same async template, so
      Vivado builds give gs4510 same-cycle hyppo data (distributed RAM).
      Our registered-read BRAM conversion delivers data one cycle late:
      pipelined back-to-back accesses latch the PREVIOUS byte (doubled
      bytes, corrupt RTS pops/vectors); stepped execution parks the
      address long enough to mask it; frequency-independent. gs4510
      already feeds hyppo_address_next (its shadowram-style early
      address), so the sync read is one cycle beyond spec regardless.
      Shadowram itself is safe (upstream is sync BRAM by design, 384KB).
      LESSON (general): converting an async-read memory to sync-read for
      BRAM inference changes CPU-visible latency — audit every such
      conversion against the consumer's sampling, and remember generated
      files are invisible to git-based patch audits.
      Fix options: (a) add one hyppo read wait state in gs4510;
      (b) clock the hyppo BRAM on falling edge (half-cycle recovery,
      needs toolchain support for BRAM clock inversion); (c) faithful
      distributed RAM (~2k LUTs, long combinational path into the CPU).
      The netlist-sim rig remains the right tool to VERIFY any fix and
      would have caught this (source-sim of patched VHDL vs original).

H16. **himbaechel: BUFG output cannot route to fabric LUT inputs.**
    After the async-hyppo resynthesis shifted placement, routing died on
    `Failed to route arc of net 'machine0.phi_1mhz', BUFGCTRL_X0Y5.O ->
    SLICE.A1` — deterministic across seeds (two different sink positions,
    same failure), so a routing-graph gap, not congestion: the global
    clock network exit to ordinary LUT-input IMUXes appears unmodelled
    (clock-pin sinks of the same net routed fine; route_clocks falls back
    to router2 which then can't reach the LUT input either). The MEGA65
    phi_1/2/3MHz ticks are BUFG-buffered slow signals with both FF-clock
    and LUT-input sinks, which trips this. WORKAROUND (fixup_json.py
    --bypass-phi-bufg): delete the three phi BUFG cells and rewire their
    readers to the BUFG inputs — fabric routing; skew harmless at 1-3MHz
    (caveat: any FF genuinely clocked by phi now has fabric clock skew —
    acceptable for bring-up). Upstream: candidate himbaechel issue with
    the BUFGCTRL.O->IMUX repro. Vivado 2023.2 reference route of the same
    construct (BUFG->LUT input, xc7a100tfgg676-2, user's suggestion):
      CLK_BUFG_BUFGCTRL0_O -> CLK_BUFG_CK_GCLK0 -> REBUF x3 ->
      CLK_HROW_CK_MUX_OUT_L0 -> CLK_HROW_CK_HCLK_OUT_L0 ->
      CLK_HROW_CK_BUFHCLK_L0 -> HCLK_LEAF_CLK_B_BOT0 -> GCLK_B0_WEST ->
      GFAN1 -> IMUX_L4 -> CLBLL_LL_A6
    i.e. the fabric exit is GCLK_B -> GFAN -> IMUX. GFAN->IMUX pips are
    proven present in the himbaechel graph (the GND const net uses them)
    and gen/filters.py include_pip does NOT drop GCLK_B->GFAN, so the
    blockage is likely routing policy (clock pre-routing/reservations or
    wire classification), not the chipdb. Repro testcase saved:
    scratchpad bufg2lut/{top.v,run.tcl}.

H17. **UPSTREAM BUG (one character): himbaechel drops RAM64M/RAM32M
    initialisation.** After the async-hyppo build, hyppo read all zeros
    on hardware despite the fasm containing the LUTRAM cells (RAM modes +
    INIT features present, but every DRAM INIT[63:0] = 0). Leaf repro
    (himbaechel-wukong/lutramtest: one RAM64M with INIT_A-D on LEDs)
    reproduced it in a 4-cell design. NOTE: the first leaf attempt used
    WE=0 and yosys constant-folded the RAM into plain logic LUTs — a
    LUTRAM leaf test needs a live write port. Diagnostic print in
    get_lut_init showed a perfect pin permutation but init already zero →
    the loss is before fasm. Root cause pack_dram.cc RAM64M/RAM32M
    split: `ctx->idf("INIT%c", 'A'+i)` builds "INITA" but the UNISIM
    parameter is "INIT_A" — the count() never matches and INIT silently
    never transfers to the split RAMD64E/RAMD32 cells. Fix: "INIT_%c"
    (both branches). Verified in the leaf test (all four INITs now reach
    the fasm). Affects EVERY himbaechel-xilinx design with initialised
    multi-bit LUTRAM. Clean upstream PR with the lutramtest repro.
    SECOND LAYER: fixing the name ACTIVATED dead code in the RAM32M
    branch that then crashed post-routing (`Assertion failure: str[i] ==
    S0 || ...` property.h:62): it pushed `as_bits()` vector<bool> bytes
    (0x00/0x01) into a string for Property::from_string — Property's
    canonical form wants '0'/'1' chars. Fixed by de-interleaving the
    canonical `.str` directly and calling update_intval(). Both fixes
    belong in the same upstream PR; the mega65 (61x RAM32M + 816x RAM64M)
    is the stress test, lutramtest the minimal repro (extend it with a
    RAM32M for the PR).

H18. **(pending confirmation) himbaechel STA appears optimistic on the
    async LUTRAM read path.** With hyppo as distributed RAM (combinational
    read through RAMD64E O6 + F7/F8 mux trees into the CPU), STA reports
    cpuclock 35.95 MHz PASS at 32.40 — yet on silicon a monitor-patched
    JSR $8200/RTS/JMP-self micro-test at $8100 runs PERFECTLY when
    single-stepped and falls through the JMP at full speed (CPU fetches
    stale/garbled bytes). Same bitstream, same data verified byte-perfect
    via monitor reads. Everything points at the LUTRAM fetch path being
    dynamically marginal with the timing model under-reporting it.
    Discrimination experiment: v8 build with CLKOUT4_DIVIDE 81 →
    cpuclock 20.0 MHz (huge real margin). Boots → model gap confirmed
    (upstream: check RAMD64E/MUXF7/MUXF8 cell delays in the xilinx uarch
    timing data); still fails → something nastier in the DRAM packing.
    NB monitor baud scales with cpuclock: 2M x 20/40.5 ≈ 988k.

H19. **20 MHz build (container8.bit): CONFIRMED H18 + boot goes DEEP —
    new blocker is the expansion-bus stub.** At cpuclock 20.0 MHz the
    machine transformed: full-speed execution works (JSR/RTS fine), the
    screen dropped and RETURNED (hyppo video mode switch), and the CPU
    ended in a stable state at PC=$DE04 (expansion/cartridge IO region,
    IO=FF) — no BRK-wander. So H18 confirmed: the async-LUTRAM fetch path
    fails somewhere between 20 and 32.4 MHz real, while STA claims
    35.95 MHz — himbaechel's RAMD64E/MUXF7/F8 timing model is optimistic
    by >75%. Upstream: check DRAM cell delays in the xilinx uarch.
    NEW BLOCKER: monitor memory dumps return "Read timeout" — the gs4510
    monitor port starves because the CPU is stuck mid-access. REFINED
    after liveness sampling (5x 'r' over ~8 s: register state bit-for-bit
    frozen, PC=$DE04, In=05 05): NOT the DDR3 stub (it acks and asserts
    calib_complete; sdram wrapper has a go-non-busy hack). The CPU had
    been EXECUTING timeout-debug bytes ($05 = slow_devices' "stuck in
    CartridgePortRequest" marker) fetched from cartridge space, then
    hard-wedged in the slow-bus TOGGLE handshake: CartridgePortRequest/
    AcceptWait wait for accept/read strobes from
    expansion_port_controller with no timeout (the retry code upstream is
    commented out: "Don't retry, as this can result in an infinite
    loop"), and a toggle protocol that desyncs once is wedged forever.
    Note expansion_port_controller makes its own phi2 from pixelclock, so
    the phi-BUFG bypass is NOT implicated. FIX APPLIED (slow_devices.
    vhdl): CartridgePortRequest returns $FF instantly on this cartless
    board, as an empty bus would read; hyppo's cartridge probe then finds
    no signature and boots on. Red vertical pixel stripe on the left of
    the display: unexplained, catalogue later (VIC state from mid-boot
    config, or a display-path artifact).

H20. **`setundef -zero` turned 'Z'-tied active-low inputs into asserted
    signals — a phantom Ultimax cartridge with stuck NMI/IRQ/DMA.** After
    the cartridge-port instant-$FF fix, the CPU still wedged at $DE04,
    but now fetching $FF — and $0777DE04 is a 28-bit EXPANSION-space
    address: the CPU was trying to EXECUTE from cartridge ROM. Cause:
    wukong.vhdl ties the nonexistent cartridge connector's inputs to
    literal 'Z' (cart_exrom, cart_game, cart_nmi, cart_irq, cart_dma,
    cart_d_in). Our post-synthesis `setundef -zero` resolves 'Z' to '0'
    — which for these ACTIVE-LOW lines means: EXROM+GAME asserted
    (Ultimax cartridge present → machine maps and jumps into ghost
    cartridge ROM) and NMI/IRQ/DMA permanently asserted. Fix: tie all of
    them to '1' (and cart_d_in to all-ones = empty bus) in wukong.vhdl.
    LESSON (general, for the port catalogue): with `setundef -zero` in
    the flow, EVERY literal 'Z' on an input port must be audited for
    polarity — 'Z' + zero-fill silently asserts active-low signals.
    (Also recataloged: the "0777" prefix the monitor shows on resolved
    addresses all day is consistent with real 28-bit addresses only for
    this expansion-space case; elsewhere it remains a display artifact.)

H21. **Second slow-bus wedge: attic-RAM reads hang in
    ExpansionRAMReadWait.** After exorcising the phantom cartridge (H20),
    the CPU still hard-wedged at $DE04 (In=FF) — now OUTSIDE hypervisor
    mode (SP=$01F8, B=$00): hyppo completed/abandoned its boot and
    dropped to C64 mode, wandered through $FF-space, and stalled on a
    read that routes to the expansion (attic) RAM. ExpansionRAMReadWait
    is the only remaining infinite-wait state: its ready check compares
    the DATA READY TOGGLE AS A LEVEL (`= '1'`; proper != last-toggle
    code and the timeout/retry are commented out upstream in the user's
    UberDDR3 integration commit) — with the dead DDR3 stub the toggle
    never lands in the right phase. Even monitor single-step cannot
    advance a CPU wedged mid-bus-cycle (step can't finish an instruction
    whose memory access never completes) — useful diagnostic signature
    to distinguish bus wedges from logic crashes. FIX: keep
    expansionram_eternally_busy='1' (attic is a stub anyway) so all
    attic accesses take the existing instant dummy-response path.

H22. **OPEN (end of 2026-07-28): the $DE04 wedge survives both slow-bus
    fixes — prime suspect is C64-mode 1MHz pacing via the bypassed phi
    ticks.** v10 (cartridge $FF + exrom/game/nmi/irq/dma tied) and v11
    (attic eternally busy) show a BIT-IDENTICAL wedge to v9: PC=$DE04,
    A=$B9 Y=$FF SP=$01F8 B=$00 (non-hypervisor), In=FF FF FF, frozen
    even under single-step, monitor memory dumps time out, uS column
    frozen at 17 (it varies on a healthy machine). Since the patched
    paths changed nothing, the wedge is likely NOT a slow-bus wait but
    CPU instruction PACING: on hypervisor exit the machine drops to 1MHz
    C64 speed, which paces instructions on phi_1mhz ticks — and every
    build that gets this far carries the phi-BUFG bypass (H16). If tick
    delivery broke (bypass rewire, or tick generation itself), the CPU
    waits forever for the next phi edge: matches every symptom including
    steppability-loss. TOMORROW: read pixel_driver's phi tick generation
    + gs4510's phi_internal pacing; verify the bypass rewire preserved
    the tick nets; consider forcing full-speed mode on hypervisor exit
    for bring-up (or fixing H16 properly so the BUFGs can stay).
    STATE: hyppo boots completely through its hypervisor phase at 20 MHz
    and hands off to C64 mode. The wedge is at the handoff. An SD card
    with MEGA65 system files will be needed for anything beyond the
    C64-mode drop (user to confirm card presence).

H23. **2026-07-29: H22's phi-pacing hypothesis REFUTED on hardware — the
    $DE04 wedge is a hard MEMORY-BUS wedge (undecoded-address fetch with
    no bus timeout), NOT phi tick starvation.** Reflashed container11.bit
    (20 MHz) on a fresh session; wedge reproduces bit-identically
    (PC=$DE04 A=B9 X=0F Y=FF Z=3F SP=01F8 In=FFFFFF uS frozen@17,
    resolved long addr shown as $0777DE04). DECISIVE TEST: the serial
    monitor still answers `r` (register latches read fine) but EVERY `m`
    memory dump returns only the address header `:0000xxxx:` with NO data
    bytes — even chip RAM `m0002`. So the shared memory-access state
    machine is stuck mid-cycle and no monitor access can complete.
    A phi-pause CANNOT do this: monitor mem access sets
    monitor_mem_attention_request_drive='1', which bypasses the phi
    pacing gate (gs4510.vhdl:4766 `cpuspeed_internal /= x"40" and
    monitor_mem_attention_request_drive='0'`). Reg-read-OK + all-mem-read-
    hang is the signature of a bus wedge, not instruction pacing.
    Also verified STATICALLY that the phi bypass is sound: fixup_json.py
    --bypass-phi-bufg rewires phi_Nmhz_out readers to the BUFG *input*
    net (phi_Nmhz_ubuf, the same source register in pixel_driver.vhdl:
    814), preserving the strobe; and gs4510 consumes phi_1/2/3mhz only as
    cpuclock-SAMPLED DATA (phi_internal <= phi_1mhz at 4757), never as a
    clock. So the tick nets were never the problem. MECHANISM: the
    ROM-less C64-mode handoff (no C64 KERNAL/BASIC loaded → code area is
    $FF) lets the CPU wander until a fetch lands on an undecoded high
    28-bit address ($0777DE04 / expansion-mapped $DExx region, decoded in
    gs4510.vhdl:9159-9184 to x"7FFD"/sector-buffer depending on
    sector_buffer_mapped). No device asserts ready for that address and
    there is no general bus timeout, so the gs4510 memory wait hangs
    forever → CPU frozen → monitor mem starved. ROOT BLOCKER (confirmed
    direction): hyppo has no system ROMs to boot because the SD card path
    has no valid MEGA65 system files. Two ways forward: (a) provide a
    formatted SD card with MEGA65 system files so hyppo boots a real
    system (physical, user-gated; SD wired to Wukong pins J8/L4/J6/M5 per
    wukong.xdc:53-56); (b) add a general undecoded-bus read timeout ($FF
    dummy response) as a bring-up robustness fix so the machine keeps
    running past bad accesses (needs a resynthesis; also good upstream
    hardening). NEXT: user to confirm SD card presence + MEGA65 system
    files; decide (a) vs (b).
    CORRECTION (see H24): the "boots through the hypervisor phase and
    wedges at the C64-mode handoff" narrative in H22/H23 was
    over-interpretation. The machine never legitimately reached any
    handoff: hyppo fetches were off-by-one from the start (H24), so the
    CPU derailed within the first instructions of hyppo and wandered as
    shifted garbage until a fetch hit the undecoded $0777DE04 and wedged
    the bus. The observed screen activity was derailed-execution side
    effects, not a completed hypervisor boot. The undecoded-bus-timeout
    robustness point stands on its own.

H24. **2026-07-29 (separate session, verified here): hyppo reads were
    OFF-BY-ONE on back-to-back accesses — the async (combinational) read
    restored in H15 was the WRONG latency; gs4510's fastio pipeline is
    designed around a 1-cycle registered BRAM read. hyppo.vhdl reverted
    to the synchronous read (the original v1-v4 form).** Evidence:
    (1) Hardware: monitor inspection showed the machine still in very
    early hyppo with memory reads shifted — address A+1 holding the byte
    that belongs at A. (2) Reference: the HEALTHY Vivado build's tree
    (<work>/mega65-core-wukong, June, predates all openXC7 work)
    carries the exact same sync patch with the async form commented out —
    the known-good bitstream ran with 1-cycle hyppo latency. (3) Static
    mechanism (this session's re-verification): gs4510 registers
    hyppo_address (gs4510.vhdl:2357); on back-to-back accesses the NEXT
    address is registered during the cycle in which the PREVIOUS read's
    data is sampled. An async LUTRAM's data_o tracks the address change
    combinationally, so the sample captures the next address's byte
    (off-by-one); a registered BRAM output holds the previous byte
    through that cycle (correct). Single-stepping inserts idle cycles
    between accesses — which is why stepping was always flawless and why
    H15's stepped-perfect/full-speed-broken evidence pointed the wrong
    way. H15's claim about the upstream template was factually right
    (mempacker.c emits `data_o <= ram(address)` OUTSIDE the clocked
    block) but irrelevant: the working Vivado port never used that form.
    Consequences: H15's async conversion is REVERSED (sync read is
    correct AND infers BRAM — both problems solved at once); H18's "STA
    optimistic on async LUTRAM path" is moot for hyppo (the LUTRAM is
    gone; the 20 MHz down-clock is retained for the first sync rebuild
    to change one variable at a time); H17's pack_dram INIT fixes remain
    valid upstream bugs (lutramtest repro unaffected). Build flow now
    recorded end-to-end in himbaechel-wukong/mega65/build.sh (yosys args
    live in openxc7/Makefile; nextpnr/fasm2frames/xc7frames2bit args were
    previously nowhere on disk).

H25. **2026-07-29: v12 (sync hyppo, 20 MHz) still wedges instantly — but
    differently: PC=$DE01 (was $DE04), uS=53 (was 17), A=$B9 X=$0F
    IDENTICAL across v9-v12. A deterministic trajectory, not garbage
    wandering. Diagnosis: corrupted RTS — SP=$01F8 with page-1 stack in
    CHIP RAM, and $DE01 is exactly RTS-popping a bogus $DE00. Root
    suspect found by auditing every generated memory against the healthy
    Vivado tree: our shadowram (chip RAM, 384KB) gates its port-A read
    with `wea /= '0'` (NO_CHANGE mode — a hack added so yosys would infer
    dual-clock BRAM; ungated reads need READ_FIRST which yosys forbids on
    xilinx dual-clock, HAS_CONFLICT_BUG, and falls back to 24k
    RAM128X1D). The healthy Vivado shadowram reads UNCONDITIONALLY after
    a shared-variable write (WRITE_FIRST): on a write cycle doa delivers
    the just-written byte. With gs4510's posted-write pipeline sharing
    port A, NO_CHANGE serves STALE doa whenever a write interleaves a
    read — corrupted stack pops (this wedge) and very likely the
    monitor's chipram-only write anomalies (byte doubling; hyppo-region
    writes were always clean because hyppo is a separate BRAM). FIX
    (v13): keep the NO_CHANGE-gated BRAM read for inference, add an
    explicit registered bypass (last_dia/last_wea; doa = last_dia when
    last_wea='1' else doa_ram) — cycle-exact match to the Vivado
    semantics. v12 timing note: with hyppo back in BRAM, cpuclock Fmax
    jumped to 40.74 MHz (was ~real-fail below 32.4 with async LUTRAM) —
    more H24 corroboration; 20 MHz retained until boot is healthy.
    SAME-CLASS DEVIATIONS catalogued but NOT yet fixed (low boot risk):
    charrom (Vivado: ungated READ_FIRST cpu port; ours NO_CHANGE — only
    matters for CPU read-during-charset-upload), ram32x1024/palette
    (Vivado: WRITE_FIRST with byte enables; partial-write bypass not
    exactly emulatable — candidate for the red-stripe hunt), sid_coeffs
    (audio only). Revisit if symptoms persist. Wedge-at-$DExx addendum:
    the resolved $0777DE01 confirms an undecoded-address fetch hang (H23
    class); a general bus timeout remains a worthwhile robustness fix.

H26. **2026-07-29: v13 (sync hyppo + shadowram write-first bypass) still
    wedges — signature EXACTLY back to v9-v11 (PC=$DE04 A=$B9 X=$0F
    Y=$FF In=FFFFFF uS=17; v12's variant DE01/Y=A0/uS=53 disappeared
    with the shadowram fix). So the H25 stale-read was real and changed
    the trajectory, but the terminal wedge has an independent cause. The
    one invariant across ALL builds: a fetch from resolved $0777DExx —
    the $07xxxxxx slow-device window — that no device acks; the H19/H21
    patches evidently don't cover the path this address takes through
    slow_devices. Rather than whack paths one wedge at a time, v14 adds
    the H23-(b) robustness fix at the CPU boundary: a slow-bus WATCHDOG
    in gs4510's accessing_slowram wait (was a bare `null` — infinite):
    after 1024 cpuclock cycles (~51us at 20 MHz, far beyond legit slow-
    bus latency) the access is abandoned, whatever is on
    slow_access_rdata is consumed, and execution proceeds. Late acks
    leave the ready-toggle desynced — acceptable while the slow bus is
    stubs; marked as bring-up hack in gs4510.vhdl. Payoff: hard wedges
    become observable machines — monitor memory access always completes,
    breakpoints/tracing work, and the actual corruption trajectory can
    finally be watched live. ALSO this session: fixup_json.py phi-BUFG
    bypass hardened — it matched 'phi_' only against a bit's FIRST
    net-name alias; a resynthesis promoted a $techmap gensym to primary
    alias for phi_1mhz and the bypass silently skipped that BUFG (the
    H16 fatal-risk one; caught because P&R treated phi_1mhz as a clock
    again). Now matches ALL aliases. P&R note: since the v13 netlist,
    static placement takes ~18 min (was ~4-5) — deterministic, cause
    unknown, benign so far (routing still converges ~30 iters).

H27. **2026-07-29: ROOT CAUSE OF THE $DExx DEATH SPIRAL FOUND AND FIXED —
    hyppo's first-boot FLASH MENU launch. HYPPO NOW BOOTS CORRECTLY into
    its SD-card wait loop.** With the H26 watchdog making the machine
    observable, breakpoint bisection took one step: bp at reset_entry
    ($A59E) hit cleanly with sane registers. The boot path then reaches
    try_flash_menu/first_boot_flag_instruction ($A5EB, main.asm:604-636):
    on FIRST boot this is `bit dont_launch_flash_menu` ($2C) which FALLS
    THROUGH to launch_flash_menu — hyppo DMAs the flash-menu utility and
    exits hypervisor into it. In our build that utility's storage path is
    stubbed/carved (QSPI reconfig deleted, ICAPE2 gone), so the machine
    jumped into garbage, wandered into the $07xxxxxx slow-bus window and
    (pre-watchdog) hard-wedged at $DExx. On real hardware hyppo
    self-modifies $A5EB to $4C (jmp) after first boot — our resets always
    looked like first boot. FIX: byte $25EB of the hyppo image $2C→$4C
    (= jmp dont_launch_flash_menu, permanently skip flash menu): tested
    LIVE via monitor write to $FFFA5EB (hyppo BRAM writes are clean and
    survive soft reset) — after '!' the machine boots with a PROPER
    hypervisor state (B=$BF SP=$BEFF, first time ever) and settles in
    sdwaitawhile ($A236) called from $A652: hyppo's normal SD-card
    reset/retry loop, the expected SD-less behavior. Patch made permanent
    in hyppo.vhdl (offset $25EB, context 2F AB [2C→4C] 3A A6 verified).
    Marked bring-up: proper fix is either providing the utility image or
    hyppo config. Monitor reads over the CPU bus are now byte-perfect
    (H24 fix confirmed on hardware: mFFF8000 = 4C 5F 8C EA...).
    NEXT: SD card with MEGA65 system files (MEGA65.ROM etc.) in the
    Wukong SD slot (J8/L4/J6/M5) to boot past the SD wait; check HDMI
    for the hyppo banner/help text (printed before the flash-menu
    branch); then walk the boot further (charrom load, C64/C65 mode).

H28. **2026-07-29: THE ENTIRE IOMAPPER FASTIO READ BUS WAS SEVERED AT
    SYNTHESIS — one constant-'Z' driver makes yosys `flatten` collapse a
    shared tristate bus to constant z, silently dropping ALL its real
    drivers.** Symptom chain: with hyppo looping in sdwaitawhile and a
    known-good (Vivado-verified) SD card inserted, every $D680-$D69F read
    returned constant $A0; a CPU-side injected test program (results via
    trusted chipram readback) proved the CPU itself reads $A0 from
    $D680/$D685 — sdcardio status is unreadable, so hyppo can never see
    the card. Netlist: machine0.iomapper0.data_o (the shared fastio read
    bus, ~7 entities driving (others=>'Z') when deselected) was constant
    0 with zero drivers in container.json ($A0 = residue of machine-level
    fastio drivers). WRITES still worked — sdcardio has all its FFs
    (2060) and pins; only readback was severed, for EVERY iomapper
    peripheral (sdcardio, CIAs, c65uart ⇒ also no keyboard/joystick
    reads, no CIA timers readable, etc.).
    MECHANISM (bisected on the real netlist, then reduced to a 12-line
    repro in scratchpad/tribus/): ghdl emits each entity's tristate as a
    mux tree with constant-z legs; per-entity that is fine and yosys
    `tribuf -merge -logic` correctly merges multiple such drivers into a
    $pmux (verified: 2- and 3-driver repros with blocks/generates and
    the exact `std_logic_vector(fastio_rdata) => data_o` conversion port
    maps all synthesize CORRECTLY). The failure needs one extra
    ingredient: an instance whose module's output port has const-folded
    to UNCONDITIONAL 'Z' (a wholly-'Z' mux tree). ghdl then ties that
    port to the constant zzzzzzzz inside the module; when `flatten`
    inlines it, the shared outer net acquires a CONSTANT connection, and
    yosys's connection canonicalization makes the whole net constant z —
    the surviving real drivers (mux trees of the other entities) end up
    driving a dead constant net; tribuf still builds the pmux but it
    drives nothing; opt_clean deletes it; `setundef -zero` turns the z
    into the constant 0. In VHDL semantics a permanent-'Z' driver on a
    resolved bus is legal and contributes nothing (Vivado handles it
    fine) — yosys flatten turns it into a bus-killer, SILENTLY.
    Repro (tribus/drv2.vhdl + drvz.vhdl + top4.vhdl): two normal
    conditional-'Z' drivers + one `fastio_rdata <= (others => 'Z');`
    constant driver on one bus → post-flatten data_o = ['z'×8]. Remove
    the constant driver → correct pmux. UPSTREAM: yosys issue (flatten
    should either merge const-z connections like tribuf drivers or at
    least warn); possibly also ghdl (could emit the const-z port as a
    tribuf-shaped mux to survive).
    Our const-z drivers (scan of the full raw container netlist for
    output ports with all-z bits connected to real nets): framepacker0
    (thumbnail logic carved ⇒ fastio_rdata const-z), buffered_uart0
    (carved), multisid (SID cores carved) — all three on data_o; PLUS
    buffered_uart0.irq (const-z ⇒ setundef would make the ACTIVE-LOW
    uart_irq permanently asserted = IRQ storm the moment hyppo drops to
    C64 mode — H20-class time bomb defused before it ever fired). Also
    found, benign: c65uart0.irq dangling, touch0 sda/scl in sdcardio
    (single-driver i2c nets, panel absent), iomapper0.pmoda 2 const-z
    bit-lanes (unused PMOD pins). FIX (iomapper.vhdl, marked as carve
    hacks): framepacker0/buffered_uart0 `fastio_rdata => open`, multisid
    `data_o => open`, buffered_uart0 `irq => open` + uart_irq default
    '1'. Verified on the iomapper front-end netlist: data_o back to real
    bits driven by the merged tribuf/pmux; uart_irq folds to '1'.
    Debugging pitfalls worth keeping: (a) per-entity net aliases all
    showing 'z' post-flatten does NOT mean each entity broke — they are
    all aliases of ONE collapsed net; (b) the raw ghdl JSON (pre-flatten)
    is the ground truth for connectivity — the bug was invisible there
    (all port bits real) and only materialized in `flatten`; (c) scan
    for the hazard design-wide by listing module output ports whose bits
    are all-'z' and checking instance connections against multi-driven
    nets — 3 bus-killers and 1 irq bomb found in one pass.
    HARDWARE-CONFIRMED (v15): $D680 reads $10 (sane SD status) instead of
    the $A0 residue; hyppo sails past the SD wait, initializes the card
    (~5s of live SD traffic at $A23C..$A2B8), LOADS MEGA65.ROM off the
    user's card and exits hypervisor — fastio reads work.

H29. **2026-07-29: EVERY WIDTH-1 RAMB36 IS MISCONFIGURED BY THE FASM
    WRITER — chipram stores hit BYTE PAIRS (address LSB ignored, both
    bytes of the aligned pair written). Two missing feature classes in
    himbaechel fasm.cc; also present in the openXC7 nextpnr-xilinx fork.**
    Symptom: v15 loaded MEGA65.ROM but every chipram byte was DOUBLED
    (98 98 7C 7C ... at $20000; C64-mode handoff crashed into a BRK loop
    at $0000 on vectors FA FA). Bisection: raw SD sector read into the
    sdcardio sector buffer is CLEAN (MBR 55 AA at exactly $1FE — SPI,
    controller, buffer, fastio readback all correct), so the corruption
    is in the sector-buffer→chipram copy... which is a plain CPU
    LDA/STA loop (dos.asm drfim_rr1) — then a minimal injected program
    (STA $0500 of $77) showed 77 77: ONE 8-bit store writes TWO bytes.
    Characterization (monitor ramp + distinct-byte writes): store to
    addr N writes value to BOTH N&~1 and N|1 — pair-aligned aliasing,
    write-side only in effect (content ends up pair-duplicated; reads
    are consistent with stored content). v14 A/B: identical fault —
    predates v15; retroactively explains v14's "$A0 from both $D685 and
    $D680" injected-test result (indistinguishable from pair-write) and
    means chipram was never byte-writable in any himbaechel build.
    Hyppo survived only because its code/vars/stack live in the hyppo
    BRAM (byte-wide RAMB36), not chipram.
    ROOT CAUSE: yosys maps the 384KB shadowram as 8 bit-planes of
    64K x 1 built from depth-CASCADED pairs of 32K x 1 RAMB36E1 (96
    cells 'ram.N.M.genblk1.genblk1.lower/upper', READ/WRITE_WIDTH=1,
    RAM_EXTENSION_A/B=LOWER/UPPER). Two fasm gaps:
    (1) write_bram_width emits only the per-half RAMB18_Yx
        {READ,WRITE}_WIDTH_x_1 bits. True 32K x 1 mode ALSO needs the
        RAMB36-level BRAM36_{READ,WRITE}_WIDTH_{A,B}_1 features
        (segbits 27_179/180/181/184). Without them the two 16K halves
        (which interleave even/odd bit addresses in width-1 mode) both
        respond at addr>>1: every write hits bit pair 2k/2k+1 — the
        observed byte-pair aliasing, in every width-1 RAMB36 in the
        design (112 tiles: 96 shadowram + 16 others e.g. VIC buffers).
    (2) RAM_EXTENSION_A/B is NEVER emitted, so the LOWER cell of each
        depth-cascade pair (feature RAM_EXTENSION_{A,B}_LOWER, segbits
        27_187/188; UPPER shares the NONE default encoding) was left in
        non-cascade mode. Masked by (1) — with (1) alone fixed, the
        broken cascade makes shadowram fail HARDER (hyppo crashes
        before its banner, first chipram touch), verified on hardware
        via a hand-patched fasm (append BRAM36 width bits only:
        fasm2frames accepts them; chipram ramp + distinct-pair writes
        became byte-perfect — 99 A7 — but boot regressed until the
        cascade bits also go in).
    BOTH fixed in himbaechel fasm.cc write_bram_half (RAMB36 push
    block appended after the half loop). The openXC7 fork
    (nextpnr-xilinx/xilinx/fasm.cc) has the IDENTICAL gaps — likely
    why mega65-class designs never worked there either; upstream both.
    Debugging pitfalls: the CASCOUT_{ARD,BWR}_ACTIVE fasm features mark
    cascade ADDRESS wire usage on ~both members (97 tiles) — NOT a
    lower/upper discriminator; and monitor writes to $FFFxxxx go to
    hyppo BRAM/register space, not chipram ($FFFBD00 = hyppo offset
    $3D00 — why gBD00 injected programs execute it in hypervisor mode,
    and why 'sFFF0540' writes vanish: that's not RAM).
    Fallout to retest once v16 (both bits) is on hardware: clean ROM
    load, C64/C65 handoff, HDMI output of the boot screen.

H30. **2026-07-30: CASCADED BRAM PAIRS ONLY EVER ACCESS THEIR UPPER
    32K HALF — nextpnr pack_bram TIES THE CASCADE SELECT PIN TO VCC.**
    Symptom (v16, H29 fixed): hyppo banner + clean-looking ROM load,
    then MEGA65-mode startup dies at `JMP ($1100)`→$2000 (blue
    screen / BRK flood at $2020). Traced the ROM startup live:
    ($1100)=$2000 is CORRECT — $F045 deliberately stores it, and under
    the boot-time MAP (MAPL=$E300, block 1 → +$30000) $2000 executes
    chipram $32000 = ROM offset $12000 (C65 BASIC entry jump table).
    But chipram $32000 held ROM offset $1A000 — displaced +$8000.
    Fingerprinting all 32 4K boundaries of $20000-$3FFFF: the upper
    32K of each 64K half is correct, the lower 32K is a DUPLICATE of
    the upper. I.e. within each depth-cascaded 64K x 1 BRAM pair, only
    the UPPER cell is ever read or written; A15 is stuck at 1. The
    ascending ROM load makes the +$8000 writes win everywhere. (All
    prior chipram tests — ramp, pair writes at $5xx — stayed inside
    one 32K half, so H29 verification missed it.)
    Root cause: pack.cc pack_bram maps logical ADDRARDADDR[15] onto
    bel pin ADDRARDADDRL15 via port_multixform (correct: that pin is
    the lower/upper select of a cascaded pair, same net on both
    members, RAM_EXTENSION tells each cell which polarity selects it),
    but the post-transform tie-up loop then UNCONDITIONALLY
    disconnects ADDRARDADDRL15/ADDRBWRADDRL15 and ties them to VCC
    (only correct for non-cascaded RAMB36). The netlist was fine all
    along (yosys drives bit 15 with the real address MSB on both
    cells). Fix: only tie the pins when they are not already driven.
    The openXC7 fork has the IDENTICAL tie loop
    (nextpnr-xilinx/xilinx/pack.cc:866) — confirmed by inspection. Upstream candidate alongside H29 — H29+H30 together
    are "depth-cascaded BRAM never worked in nextpnr-xilinx fasm/pack".
    Verified on hardware (v17, 2026-07-30): 4K fingerprint map 32/32
    byte-perfect, and the machine BOOTS TO THE BASIC READY PROMPT —
    "THE MEGA65 PERSONAL COMPUTER / BASIC 65 V920418 / READY." on
    HDMI, CPU in the KERNAL idle loop ($E1C5-$E201). End of the
    bring-up ladder: blinky → MMCM → HDMI → hyppo → SD/FAT → ROM
    load → MEGA65-mode BASIC.

## Uncarve phase (2026-08-06 →)

Building back up from the carved v17 boot state to a maximum
functional wukong build. Out by choice: ethernet (wukong PHY ≠ R6
PHY), opl2, mouse_input, touch, iec_serial; fpgatemp stays stubbed
(XADC). Ladder, one component per build: v18 rain → v19
visual_keyboard → v20 framepacker → v21 buffereduart → v22 multisid
→ v23 audio_complex → UberDDR3 attic RAM → 40.5 MHz cpuclock.
Process rule learned on v18: `rm -rf openxc7/work` after EVERY
vhdl.lst change — ghdl -m happily elaborates the stale stub
architecture out of the work library (tell: yosys "Used module:
<entity>_Bstub" + a ghdl "also defined in ...stub" warning); verify
the real architecture name in the synth log before waiting out PnR.

H31. **2026-08-08: "ROUTING GOT SLOW" WAS ~95% ONE NET — MMCM/PLL
    LOCKED OUTPUTS FLOOD ROUTER2; TRUE OF EVERY MEGA65 ROUTE EVER
    DONE HERE.** v18 (+rain) PnR ballooned to ~40 min vs v17's 7m21s.
    False lead first: binary provenance (v17 was built from the dirty
    bring-up tree — now tag v17-boots-src — v18 from the clean
    fixes-integration — tag v18-run1-src; the deltas are
    diagnostics-only, and upstream meanwhile adopted gatecat's own
    router2 const-ripup fix 90b9be48, == flipped to !=, stops the
    walk at the const wire WITHOUT unbinding vs ours which unbinds
    through the null-pip tap — semantics differ, untested on mega65).
    Controls with one binary (worktree nextpnr-v17bin, branch
    diag/router2-phase-timing): v17 netlist 7m39s, v18 netlist
    40m46s — netlist, not binary/environment. New always-on router2
    diagnostics (commits 973264c6 + 78a8aa7b): per-iteration phase
    line (quads | halves | serial | retry; router2 partitions nets by
    bounding box into 4 parallel quadrant bins, 2+2 half-die bins at
    2-way parallelism, a serial bin for nets crossing both split
    axes, then serial retries; <200-net queues take an uninstrumented
    fast path) and a top-10 slow-net report (>=1 s, with phase, bb,
    arc count). Verdict: iter1 halves 854 s of 988; iter2 halves
    1130 s of 1237 — and the naming run pinned ~all of it on
    `audio_tone.clock.locked` (MMCME2_ADV LOCKED → 32 FDRE CE + 5
    LUTs, 37 arcs, ~22 s/ARC; plus clocks.locked_pll_cpu, 2 arcs).
    v17 had the same disease milder (locked = 179+16 s of its ~4-min
    route, ~80%); rain merely widened locked's bb (a sink drifted:
    26→65 tiles) and added congestion so it failed iter1 and re-ran
    in iter2. NOT a chipdb gap: prjxray shows LOCKED really has ONE
    escape pip (CMT_LR_LOWER_B_MMCM_LOCKED->CMT_TOP_LOGIC_OUTS_L_
    B18_1) — it's the A* flooding its 25000×bb-perimeter budget per
    arc through a single-wire bottleneck under a weak lookahead
    (upstream perf story; const nets are immune — each arc terminates
    at the nearest tap: GND 43k arcs in 6.4 s).
    FIX (design side, hardware-pending): synchronise LOCKED once and
    fan out the registered copy — audio_clock.vhdl (3-FF sync on the
    pcm clock; count/clken async-clear converted to sync clear; rsto
    from the sync) and clocking50mhz.vhdl (3-FF sync on always-
    running clk_in for the ANDed lock term feeding master_reset).
    Also a genuine CDC improvement (raw async LOCKED gated 32 CEs) —
    upstream candidate for mega65-core. Result: v18b PnR = 4m45s
    including bitstream; iter1 halves 854→6.7 s; all clocks PASS
    (cpu 37.6 @ 20, pixel 97.2 @ 81). Routing is now ~40 s — faster
    than the v17 era ever was.

H32. **2026-08-08: v19 (visual_keyboard) — PIXELCLOCK CLOSURE IS
    SEED-SENSITIVE; NEXTPNR TREATS A FAILING CLOCK AS FATAL.** Default
    seed: pixelclock 77.31 vs 81 MHz required → nextpnr ERROR, no
    bitstream (critical path = LUT chain from
    visual_keyboard0.address[1], the OSK address decode). --seed 2:
    89.55 MHz PASS, container19.bit produced. build.sh grew SEED= and
    TIMING_ALLOW_FAIL= env knobs. Utilization: RAMB36 unchanged
    120/135 (the zoom ram32x1024 landed in RAMB18s, 11/270), LUTs
    41% — no H25-style LUTRAM fallback explosion.

H33. **2026-08-08: v20 (framepacker) — GHDL-YOSYS CANNOT SYNTHESISE
    SLICES WITH SIGNAL-DEPENDENT WIDTH; PLUS A REPORTABLE GHDL
    CRASH.** framepacker.vhdl's RLE bit-packer used five slices whose
    WIDTH depends on bit_queue_len ("left and right bounds of a slice
    must be either constant or dynamic"): lines ~393 (inside a
    report!), 468/469, 581, 597, 601. Rewritten semantics-preserving
    as full-word shift/mask forms (constant ALL_ONES32; shift_right
    with dynamic amount = barrel shifter is fine) — keep-top-L /
    append-below / zero-pad idioms. Upstream candidate for
    mega65-core (unblocks any ghdl-based flow; Vivado semantics
    unchanged). Secondary find: after printing those errors ghdl
    CRASHED — "GHDL Bug occurred", CONSTRAINT_ERROR at
    elab-vhdl_context.adb:756 (error-recovery path) — reportable to
    ghdl/ghdl with a trivial repro. Also reverted the H28
    framepacker `fastio_rdata => open` carve back to
    `std_logic_vector(fastio_rdata) => data_o`.

H34. **2026-08-08: UberDDR3 LEAF TEST BUILDS CLEAN THROUGH HIMBAECHEL —
    ISERDES/OSERDES/IDELAY/IDELAYCTRL ALL PLACE, ROUTE AND EMIT FASM.**
    New leaf project himbaechel-wukong/ddr3/ (top.v + build.sh +
    wukong-ddr3.xdc extracted from the mega65 XDC): replicates the
    mega65 clock chain exactly (50→MMCM×27/25→54→PLL×30→324/324p90/81
    + PLL×20/5→200; H31-style locked sync) and instantiates the REAL
    ddr3_top_wukong (sources read from the mega65 tree; generics
    12346/3086 ps as in sdram_controller_wukong) plus a 64-word
    wishbone memtest (led0=calib_complete; led1 solid=PASS,
    blink=FAIL, dark=stuck). Result: full flow OK first try — 18
    ISERDESE2 + 43 OSERDESE2 + 18 IDELAYE2 + 1 IDELAYCTRL placed, 715
    SERDES/DELAY fasm lines, clk81 closes at 109 MHz, top.bit
    produced. ODELAYE2 moot (ddr3_top_wukong hardcodes
    ODELAY_SUPPORTED=0 — Artix has no HP banks; i_ddr3_clk_90 path).
    Open question for hardware: IDELAYCTRL fasm is routing-only
    (REFCLK/RST/RDY pips, no site-enable feature) — if calibration
    never completes on the board, that's suspect #1. Hardware verdict
    pending; on PASS, the mega65 unstub is: drop ddr3_top_wukong_stub.v
    from openxc7/Makefile VLOG_FILES (add the 3 real verilog files),
    retire cartridge/expansionram_eternally_busy in slow_devices.

H35. **2026-08-08: VIVADO A/B OF THE DDR3 LEAF — FASM-LEVEL VERDICT:
    NO FUNCTIONAL GAP FOUND; IDELAYCTRL WORRY CLEARED.** Same
    top.v/UberDDR3 sources + XDC built with Vivado 2023.2
    (himbaechel-wukong/ddr3/vivado/build.tcl; needed one XDC add the
    leaf extraction had missed: `set_property INTERNAL_VREF 0.675
    [get_iobanks 16]` — himbaechel IGNORES that property (xdc.cc
    warning) but independently INFERS bank vref from SSTL input
    standards and emits HCLK_IOI3.VREF.V_675_MV itself; value
    happens to be right for SSTL135). Decoded with bit2fasm and
    diffed per feature class (placement differs; DDR3 pins are
    XDC-fixed so IO tiles are comparable):
    - VREF + STEPDOWN: identical.
    - IDELAYCTRL: NO site-enable feature exists — Vivado also emits
      only REFCLK routing. Nothing to miss.
    - IDELAY: VAR_LOAD 18=18; ISERDES SRTYPE.SYNC 18=18.
    - ILOGIC DDLY select: alternative encodings — we emit the
      LIOI_ILOGIC*_DDLY pip, Vivado the IDELMUXE3.P1 site feature;
      P1 = !bit (28_26/29_101 clear), bits agree.
    - DATA_RATE_TQ "gap" dissolved: all 18 TQ-connected OSERDES
      (DQ/DQS) are BUF per the RTL and we emit BUF; Vivado's 23 SDRs
      sit on cmd serialisers with TQ UNUSED (yosys trims the port,
      himbaechel then defaults BUF; Vivado programs the don't-care).
    - Remaining diffs are Vivado default/don't-care emissions on
      unused site halves (phantom ISERDES.MODE/SRTYPE.ASYNC/
      IDELAY_TYPE_FIXED on output-only tiles, IS_Dx_INVERTED +
      TDDR.SRUSED on unused-TQ cells, BUFR_DIVIDE.BYPASS, IN_TERM.
      NONE spread, clk_in pullup, LED DRIVE group naming).
    Methodology note: this Vivado-reference fasm diff (as for MMCM
    H-series and TMDS) is cheap (~5 min Vivado run for a leaf) and
    should precede hardware for every new primitive class.

H36. **2026-08-08: v24 (DDR3 UNSTUB) — GHDL EMITS VHDL `inout` TOP
    PORTS AS "output" IN THE JSON; NEXTPNR THEN REJECTS THE PORT AS
    UN-BUFFERED.** First full-mega65 build with the real UberDDR3
    (Makefile: stub replaced by ddr3_top_wukong/controller/phy .v;
    slow_devices: H21 expansionram_eternally_busy latch re-enabled
    so busy clearing after calibration marks attic RAM present).
    Synthesis fine; nextpnr died in IO buffer insertion: "IO port
    'ddr3_dq[1]' is missing an IO buffer". Netlist inspection showed
    the PHY's own IOBUF sits DIRECTLY on the top port bit — correct
    structure — but the port's JSON direction is "output" where the
    verilog frontend (ddr3 leaf, H34) emits "inout". Third
    ghdl-yosys-plugin Verilog-parity gap (after `=> open` dangling
    pins and ascending-range `upto`); silently breaks any VHDL
    design with bidirectional pins under nextpnr. Trivial repro:
    one entity with an inout port wired to an IOBUF blackbox,
    compare port_directions against the read_verilog equivalent.
    WORKAROUND (fixup_json.py step 4b): any top port with bits on an
    IOBUF/IOBUFDS IO/IOB pin is rewritten to "inout"
    (ddr3_dq/ddr3_dqs_p/ddr3_dqs_n). Upstream issue to draft
    alongside the other two in upstream-issues/.

H37. **2026-08-08: CROSS-TOOL EXPERIMENT — VIVADO P&R ON THE YOSYS
    NETLIST ALSO FAILS 81 MHz PIXELCLOCK → THE NETLIST, NOT THE
    PLACER/ROUTER, IS THE TIMING BOTTLENECK.** Setup
    (himbaechel-wukong/mega65/vivado-xnetlist/): container_v25.json
    (post-fixup, exactly what nextpnr routed) → yosys write_verilog
    -noattr → Vivado 2023.2 synth_design (pass-through verified:
    LUTs 48,020 vs 48,055, CARRY4/MUXF/DSP/BRAM/SRL/SERDES counts
    IDENTICAL, only ~161 dead FDCEs pruned) → place+route, same
    wukong.xdc. Pitfall en route: yosys write_verilog emits
    real-typed parameters as STRINGS (.CLKFBOUT_MULT_F("27.000000"));
    Vivado silently substitutes primitive DEFAULTS → MMCM/PLL VCO
    DRC failures. sed to bare literals fixed it (same hazard class
    as the ghdl real-generics issue, opposite direction).
    RESULT (Intra Clock Table): clock81/pixelclock WNS -3.685 ns ⇒
    ~62 MHz achieved (nextpnr: 73.3 by its own rougher model);
    cpuclock ~29 MHz achieved vs nextpnr 31.8; WHS +0.054 all
    domains (Vivado hold-fix routing works — cf. v25's two -0.05 ns
    hold violations, router2 has no hold fixing). Overall WNS -12.4
    is unconstrained inter-clock paths (vanilla flow false-paths
    them; ignore). CONSEQUENCES: (a) full-Vivado closes this design
    via SYNTHESIS depth, not P&R strength; (b) pixel/40.5 closure
    work must target synthesis quality (abc9 depth, mux trees) or
    RTL pipelining; (c) remaining matrix cell worth running: Vivado
    synth → nextpnr P&R (write_edif/verilog → yosys → json), tests
    whether himbaechel closes on a shallow netlist; (d) hold-fixing
    is a concrete router2 gap worth an upstream note.

H38. **2026-08-17: HDMI COLOR TINTS / LADDER GLYPH NOISE — nextpnr
X_ORIG_PORT SEPARATOR BUG (LUT INIT corruption).** Three PnR runs of the
same hdmi netlist gave white/green/yellow test cards; deterministic per
binary (same seed = byte-identical fasm). Routed-json forensics found
mangled pin-map attrs ("I4I3 " vs "I4 I3") from upstream fixup_routing
(xilinx_place.cc:602/617: separator appended after each entry instead of
between); fasm get_lut_init splits on spaces and dict::operator[]
silently maps unknown tokens to bit 0 -> wrong INIT for any
routing-permuted LUT pin carrying >1 logical port. hdmi had 50 corrupted
LUTs (specimen INIT matched the buggy interpretation bit-for-bit),
v18b had 5, v19 had 3. Fixed (nextpnr 03319184 + fail-loud 35be5ab5,
branch fix/lutperm-attr-separator, upstream PR #7 drafted);
hdmi_lutfix.bit shows correct card, 18b/19 lutfix builds cleaner but
other symptoms remained (H40/H41). Bug present since the himbaechel
import; golden builds were lucky draws.

H39. **2026-08-17: TERMMEM/LUTRAM EXONERATED — LEAF LADDER + WEMUX
DISJOINTNESS.** Suspected 128-deep LUTRAM (termmem = first RAM128X1D
use) for the matrix corruption: leaf tests PASS on hardware
(himbaechel-wukong/lutram128 = direct RAM128X1D ROM+RAM;
himbaechel-wukong/termmemtest = the real termmem.vhdl via ghdl with
rain-style traffic, at 50 AND 81.25 MHz). Netlist INITs match the VHDL
image 256/256. RAM128X1D packs with DPRA tied 0 / DPO dangling (reads
via SPO; functionally single-port). Suspected FF-CE vs DRAM-WE WEMUX
conflict DISPROVEN: fasm cross-tab shows perfect disjointness (0 of 283
DRAM slices have both CEUSEDMUX and WEMUX.CE) - the router models the
CE pin correctly. Pitfall: INIT-content slice->tile mapping gives wrong
tiles for low-entropy chunks; use feature co-occurrence instead.

H40. **2026-08-17: MATRIX BANNER DROPPED CHARS = UNSYNCHRONISED
MONITOR-CHAR CDC (period-9 signature).** Dropped banner chars came in
pairs exactly 9 positions apart, different per build - a rhythm, not
addressing. monitor_top (uartclock=cpuclock) feeds monitor_char_valid
raw into rain.vhdl's pixelclock process; ack returned combinationally.
Vivado times the same-MMCM 1:4 crossing; nextpnr ignores cross-domain
paths entirely (upstream issue candidate). Fix f90402823: 2-FF sync on
valid + registered ack. HARDWARE-CONFIRMED (v27): banner complete.
Remaining matrix-mode issue: glyph pixel displacements (jagged/zig-zag)
persist across pixel-Fmax 97->55 builds, so not seed timing - next hunt
is the H25 read-during-write family in the render path.

H41. **2026-08-17: v21+ HYPPO HALT = BUFFEREDUART READ DRIVER NEVER
TRISTATES (wire-OR fastio bus contamination).** All rungs >=21 stopped
at the hyppo flash-menu hint (white border, deliberate nfm1 loop).
Live JTAG+serial diagnosis: $D611 reads $60 = real $00 OR uart
offset-1 idle status (rx_empty|tx_empty) -> phantom NO SCROLL+CAPS ->
hyppo halts by design; after PC bypass (t1/gA65B/t0) hyppo found the
SDHC card but disk-count=00 because the sector buffer $FFD6E00 reads
the uart register bank; kill shot: write $0A to $D0E0 then $03 to the
buffer -> buffer reads $0B = $0A|$03. Under ghdl+yosys the
conditional-Z fastio_rdata driver drives its 16-register bank at EVERY
address, OR-merged onto the shared bus (framepacker's equivalent
tristate synthesises fine - difference unexplained, repro extraction
pending; upstream issue candidate, possibly the plugin 'Z'->'x'
class). Workaround af32526e5 (v27): fastio_rdata => open again.
**v27 BOOTS TO BASIC with the full v25 feature set incl. DDR3 attic
RAM.** Debug playbook additions: mon.py (himbaechel-wukong/mega65/),
hyppo screen $0400 is 16-bit (2 bytes/cell, 80/row), C65 BASIC screen
$0800 8-bit; m65 -S during hyppo derails the machine - dump charmem
via monitor instead; HICKUP.sym maps hyppo addresses.

## Strip-list decisions

- UberDDR3/attic: stubbed (this file). User confirmed sound/OPL can also be
  tied off later if LUTs demand it.

H42. **2026-08-18: MATRIX-MODE GLYPH ZIG-ZAG = RTL BUG IN rain.vhdl
(free-running pixel-stretch phase), NOT a toolchain issue.** Built a
differential sim harness (himbaechel-wukong/rainleaf/): the real
rain.vhdl + termmem + lfsr16 leaf, ghdl RTL sim vs post-synthesis
netlist sim (iverilog + Vivado unisims) with byte-identical stimulus
(synthetic PAL raster: strobe every 3rd 81 MHz cycle, 864-strobe
lines; banner typed through the monitor-char handshake; green channel
dumped as PGM frames). Pure RTL sim ALREADY reproduces the zig-zag
(user-confirmed match with board photos): every odd scanline displaced
+1 640H pixel vs its even partner, so the two scanlines of each font
row disagree -> jagged edges on all glyphs. Mechanism: char_bit_stretch
(the 2x pixel-stretch phase) free-runs across raster lines; the
char_bit_count=0 latch branch preempts its toggle branch, making the
per-line toggle count odd -> phase flips every scanline. FIX (verified
in sim, scanline pairs now pixel-identical): anchor char_bit_stretch
<= '0' in the line-start (external_frame_x_zero edge) branch. Upstream
mega65-core candidate; behaviour is toolchain-independent (Vivado
would render the same, given the same raster parity). En route, two
eliminations: (1) ghdl-yosys negative integer division ((y-1)/2 in
rain's yoffset) synthesizes with correct VHDL truncate-toward-zero
semantics (leaf-tested exhaustively); (2) H39's termmem exoneration
had a hole - termmemtest inferred RAM256X1S natively but the container
forces RAM128X1D pairs via our lutram_s_map.v techmap (openXC7
nextpnr-xilinx-era workaround). himbaechel packs all single-port
DRAM variants natively (pack_dram.cc), so v28 drops the techmap
entirely. Builds: container28 = v27 minus techmap (cpu 41.11 PASS,
pixel 73.80 - best recent draw); container29 = v28 + rain fix.
Board test: CTRL+* -> banner glyphs should have clean vertical edges.
OSK row-offset (v19 symptom) is a SEPARATE hunt (viskbd render path).

H42-UPDATE (2026-08-18 late): the anchor-only fix was NOT sufficient -
the sim harness + user review of rendered frames exposed THREE defects
in the rain.vhdl text pixel pipeline (the zig-zag was only the most
visible): (1) free-running stretch phase (zig-zag, as described above);
(2) the rotate scheme cannot fit 8 font pixels x 2 ticks in the 16-tick
cell without a seam - depending on phase/guard, either the last font
pixel lingers 3 ticks (glyphs grow an extra pixel on the right: user's
'e'/'p' observation) or the first column ghosts at the cell end;
(3) display order was b0-FIRST (rotate wraps b7 into the displayed bit
0), shifting every glyph one pixel right and wrapping the rightmost
font column to the cell's left edge (visible on 'm'/'p' whose rows use
bit 0). FINAL FIX (commit c9d198b82): replace the shifter entirely -
strobe-aligned char reload (reload replaces the 0-decrement, exact
16-tick cells) + char_px indexed from char_bit_count msb-first.
VERIFIED: automated per-cell check of the rendered frame against the
termmem font ROM = 320/320 cells pixel-identical (zero mismatched
scanline pairs, zero odd-width strokes). PITFALLS from this hunt:
(a) x".." token-regex parsing of generated meminit VHDL picks up the 2
signal-default tokens before the array -> off-by-two byte view that
faked a "corrupt font" (asciifont.bin/pngprepare/mempacker all clean,
verified against assets/ascii00-7f.png with PIL); (b) termmem.vhdl IS
a GENERATED file (mempacker; banner carries local build date) - H15
lesson applies; (c) odd-width-run detection on rendered frames misses
even-width wrong-content artifacts - verify against the font ROM, not
just internal consistency.

H43 (OPEN, 2026-08-18): SYNTHESIZED rain netlist renders screen
content ONE TEXT ROW shifted vs RTL sim (secure-header "REJECT - Wipe
secure compartment" line, correctly blanked in RTL non-secure mode,
becomes visible; typed text lands one row lower). Deterministic across
frames; IDENTICAL with and without lutram_s_map techmap (techmap fully
exonerated - frames bit-equal); present in pre-fix and fixed-source
netlists alike. Localisation: content lags exactly one line starting
at the header/screen boundary => prime suspect is the skip_rows/
skip_bytes special row-advance branch (rain.vhdl, header->screen
transition; osk_rasters_used unsigned-wrap condition + skip_rows*50
multiply). Same symptom family as the v19 OSK row offset (viskbd).
Next: VCD-probe skip_bytes/row_counter/line_screen_address FFs in the
netlist sim at the boundary (names survive flattening). NOTE for board
tests: if a REJECT row is visible on the board in matrix mode, H43 is
hardware-real, not a sim artifact.

H44 (2026-08-18): NEXTPNR CRASH "attempting to reserve sink input path
wire 'X98Y31/SLICE_X0Y0.WEMUX_OUT' for nets '$PACKER_VCC_NET' and
'$abc...flatten\hdmi0...'" — router2 setup aborts right after clock
routing. Hit on the FIRST v29 attempt (no-techmap netlist + rain
variant-A fix, SEED=5, A+diag binary); v28 (same flow, different
netlist) and v29 attempt 2 (SEED=6) route fine, so it is placement/
seed-dependent. Mechanism smell: with native RAM256X1S packing the
DRAM WE path uses WEMUX; a slice got a VCC tie and a real WE net
assigned to the same WEMUX_OUT reservation — pack/route interface bug,
possibly the same WEMUX modeling area H39 examined (there the router
handled CE/WE conflicts correctly; this is the reservation step).
Upstream nextpnr issue candidate; repro = seed sweep on a no-techmap
container netlist until the placer parks the offending pair together.

H43-RESOLVED (2026-08-18 23:59): the one-text-row shift is a SIM-ONLY
ARTIFACT — root cause is a YOSYS WRITE_VERILOG BUG, hardware flow is
clean. Proof chain: VCD of the netlist sim showed skip_bytes stuck at 0
and osk_rasters_used with z bits at the row 4->5 boundary (lsa 2796
held instead of advancing to 2846 while row_counter advanced - exactly
one missed += skip_bytes). The verilog text has LUT readers of
skip_bytes[10:1] with NO driver and no alias assign (only the constant
bits are assigned). But the JSON of the SAME design state has ZERO
dangling read nets (sole hit = a $specify2 timing cell): every reader
input is driven by net-id. nextpnr consumes the json -> the board never
had the bug; v27's matrix screen had no REJECT row. write_verilog
drops the FF-output-to-alias connection for part of a wire whose other
bits are constant-folded (assign {skip_bytes[31:11], skip_bytes[0]} =
0 is emitted; bits [10:1] left floating). 30-LINE REPRO:
himbaechel-wukong/rainleaf/skiptest/ (skiptest.vhdl + recipe; verilog
shows 0 FF-driven skip_bytes bits, json shows full connectivity) -
yosys upstream issue candidate. HARNESS CAVEAT recorded: iverilog
netlist sims via write_verilog can carry phantom x-corruption on
alias-dropped wires - cross-check the json connectivity before
trusting a netlist-sim divergence (the techmap-vs-nomap bit-identical
comparison remains valid - both sides carried the same artifact).
Also from this hunt: osk_rasters_used bits 9:10 legitimately pruned
(unread); wreduce narrowing skip_bytes 32->11 bits legitimate.

## H45 (2026-08-19): yosys DSP48E1 packing drops nonzero sync-load constant — REJECT row on hardware
Board result v29: boots to BASIC, matrix glyphs crisp (H42 CONFIRMED on hardware),
but the REJECT banner row is visible = one-row text shift. This OVERTURNS H43:
the netlist-sim divergence was real miscompilation, not a write_verilog artifact.

Mechanism: rain.vhdl `if <osk cond> then skip_bytes <= skip_rows*50; else skip_bytes <= 50;`
synth_xilinx (yosys 0.66) maps the multiply into a DSP48E1 (B=const 25, bit0
const 0), absorbs the skip_bytes register into MREG, and absorbs the else-branch
load-of-50 as RSTM = NOT(osk cond). RSTM resets M to ZERO, not 50 → skip_bytes=0
whenever the OSK is off (i.e. always) → the header-exit advance (rain.vhdl:679)
adds 0 → the first green text row re-fetches banner row 4 (REJECT, which rows
3-4 blanking at rain.vhdl:904 no longer hides because row_counter is now 5) and
all monitor text shifts down one row. Also AREG=1+MREG=1 replicates the
skip_rows FF into AREG (latency OK). abc9 not involved (noabc netlist equally broken).
Likely also the real cause of the v19 OSK row offset.

Proof chain:
- skiptest_synth.v + Vivado unisims DSP48E1 model: lsa stuck at 0 forever;
  ghdl-direct netlist (no DSP): +50 per advance. TB = rainleaf/skiptest/tb_skip.v.
- Pure-Verilog 15-line repro, no ghdl needed: rainleaf/skiptest/dspbug.v +
  tb_dspbug.v. Behavioral sim +50/advance; synth_xilinx netlist stuck at 0.
  Ready-made upstream yosys issue payload.

Blast radius (rainleaf/skiptest/dspscan.py on container_v29.json): 109 DSP48E1,
35 with a net-driven reset on an active internal register: rain RSTM (proven bad),
20x RSTB in cpu0.fd0 (fast divide), 12 SID voices RSTB, framepacker RSTA/RSTM.
Net-driven reset is only WRONG when the absorbed mux constant was nonzero —
each site needs an RTL check, or fix yosys once.

NEXT (v30): preferred = patch yosys xilinx_dsp pass (absorption must require
reset/load value == 0), rebuild, resynth — fixes all 35 sites and is the
upstream PR. Quick alternative = rain.vhdl shift-add workaround
(skip_rows*32 + skip_rows*16 + skip_rows*2, no $mul → no DSP) fixes only the
REJECT row. Upstream-issues item 10 (write_verilog claim) needs rewriting in
light of H45. Header text not fitting horizontally is inherent: 50 chars x 16px
= 800px > 720px active — not a regression.

## H45-RESOLVED (2026-08-19): yosys patched, renderer pixel-perfect through synthesis
Root cause pinpointed in yosys source: `techlibs/xilinx/xilinx_dsp.pmg`'s
`in_dffe` subpattern guards `filter ff->type.in($dff,$dffe) ||
param(ff, \SRST_VALUE).is_fully_zero()`, but `out_dffe` (MREG/PREG absorption)
matched $sdff/$sdffe with NO reset-value check — a sync load of a nonzero
constant became RSTM (reset to zero). microchip_dsp.pmg checks `srstZero`
correctly; xilinx_dsp48a.pmg had the same hole.

Fix: same one-line filter added to both out_dffe subpatterns. Local yosys tree
(<work>/openxc7/yosys, v0.68+36) patched, committed on branch
`xilinx-dsp-nonzero-srst` (a7f34c146); ghdl plugin rebuilt against it
(<work>/openxc7/ghdl-yosys-plugin/ghdl.so, YOSYS_CONFIG=build/yosys-config).
openxc7/Makefile now takes YOSYS/GHDL_PLUGIN vars, defaulting to the patched
local pair.

Verification ladder (all PASS):
- dspbug.v pure-Verilog repro: pre-patch RSTM net-driven + sim 0/0/0; post-patch
  DSP still inferred, register in fabric, sim == behavioral (250/300/350).
- skiptest VHDL end-to-end through patched yosys+plugin: lsa +50/advance.
- rainleaf full renderer resynth + 6-frame unisims netlist sim: 0 differing
  pixels vs RTL golden on frames 3-5 (v29 flow had the rows-80+ shift).
- v30 container.json: matrix skip_bytes on FDREs; 34 remaining net-driven DSP
  resets all passed the now-universal is_fully_zero guard (legit).

H43 FULLY RETRACTED: v29 rain_synth.v text was faithful (DSP .P drives
skip_bytes[10:1], assign covers const bits) — there never was a write_verilog
alias-drop; the netlist sims were correctly simulating a miscompiled design.

Upstream: issue draft + fix.patch + self-contained repro (iverilog + yosys'
own cells_sim.v, no Vivado) in upstream-issues/yosys-dsp-nonzero-srst[.md].

v30 = v29 (techmap flow, renderer rewrite) + patched yosys 0.68. NOTE: yosys
0.66 -> 0.68+patch is a toolchain jump; whole-netlist placement roulette
applies. Build via SKIP_SYNTH=1 SEED=5 TIMING_ALLOW_FAIL=1 ./build.sh 30.

## H44-FIXED / v30 BUILT (2026-08-19)
First v30 pnr crashed on the H44 WEMUX hole with a new victim: the placer put
audio0's left/right mic SRL16E delay lines (same wclk, different CE) in one
SLICEM; router2 died reserving WEMUX_OUT for both nets. Root cause fixed in
nextpnr-himbaechel (commit f249fbf9, fixes-integration-v2): xc7_logic_tile_valid
now tracks the WE net alongside wclk and rejects mixed-WE slices (WEMUX_OUT is
one per-slice signal shared by all LUTRAM WE / SRL CE pins). This also covers
H44's original VCC-vs-real-WE DRAM crash — the lutram_s_map.v techmap is now
belt-and-braces and could be retired in a later experiment.

container30.bit (= v29 flow + patched yosys 0.68 + WE-aware placer, SEED=5):
cpuclock 32.05 MHz PASS at 20, pixelclock 69.06 MHz FAIL at 81 (flash-safe
band, v17..v29 all shipped there). Expected on hardware: crisp glyphs (H42),
NO REJECT row, monitor text back up one row (H45).

## v31 BUILT (2026-08-19): techmap retired, WE-check validated on full flow
container31.bit = v30 flow minus lutram_s_map.v techmap (Makefile e9d):
router2 setup clean (0 WEMUX errors on the netlist class that crashed 100%
pre-fix), routes to 0 overused, SEED=5: cpuclock 30.30 MHz PASS at 20,
pixelclock 67.49 MHz FAIL@81 (flash-safe band). skip_bytes still on FDREs.
Preferred flash candidate; container30.bit (techmap) is the fallback rung,
container29.bit the pre-H45 bisect rung.

## BOARD RESULTS 2026-08-19 evening: v30 GOLDEN, v31 fails (H46), OSK issues (H47)
- container30: BOOTS, matrix mode PERFECT — H42 (crisp glyphs) and H45 (no
  REJECT row, text aligned) both hardware-confirmed. NEW GOLDEN BUILD.
- container31 (identical flow minus lutram_s_map techmap): hangs with
  expansionram-busy LED lit (LED0=busy, LED1=stuck, active-low-lit;
  wukong.vhdl:687) and NO video — DDR3/expansionram never comes ready.
  H46: no techmap-less build was EVER hardware-tested (v28 built, never
  flashed; techmap in every good build v27/v29/v30) → himbaechel's native
  RAM128/256X1S packing is functionally broken on hardware despite clean
  routing. Techmap RESTORED in Makefile as REQUIRED; H46 = upstream hunt
  (fasm/config of native S-variants vs the RAM128X1D mapping).
- H47 (NEW): OSK on v30 oscillates vertically ~half char height during
  slide-in; disable/re-enable stops the oscillation but the keyboard sits
  at the WRONG position (partly below screen bottom). Split: dynamic
  hunting in the live feedback loop (last_y_used -> osk_rasters_used ->
  skip_rows/skip_bytes -> rendering) + a static offset in the final
  position. Now that H45 made skip_bytes work, this path runs for the
  first time on this port. Plan: extend rainleaf harness with
  visual_keyboard to sim both symptoms.
- MATH UNIT VERIFIED ON HARDWARE (serial monitor, v30): MULTOUT
  0x12345678*0x9ABCDEF0 = 0x0B00EA4E242D2080 exact; DIVOUT 100/7 =
  whole 0xE frac 0x49249249 exact. CPU multiplier + fd0 fast-divide
  DSP48E1s all correct -> DSP reset audit hardware-confirmed for cpu0.
  (Monitor quirk: use 8-digit addresses, 'm0FFD3770'; 7-digit parse
  landed elsewhere.)

## H48 (2026-08-19 evening, NEW): DDR3 attic readable but byte-unstable on v30
Serial-monitor test of attic at 28-bit $8000000 (live v30): writes mostly land,
but every 16-byte read shows 1-3 corrupt bytes at VARYING positions across
repeated reads of unchanged memory — including neighbor-duplication (byte N
returning byte N-1's value). Stored data appears mostly intact; read path
unstable (marginal read timing / CDC in ddr3 controller <-> CPU bus, or
monitor slow-device access artifacts). Untouched regions show 01/02 fill
patterns (calibration remnants?). DISAMBIGUATE NEXT: CPU-side POKE/PEEK
loop from BASIC (rules the serial monitor in or out) before hunting in
ddr3_controller/sdram_controller_wukong. Note "boots with attic" never
exercised data integrity — hyppo does not stress the attic.

## H46/H48 UPDATE (2026-08-19 late): v28 attic probe — no hang, two conclusions
User flashed container28 (no techmap, yosys 0.66): boots to BASIC, busy LED
lit. Monitor read of $8000000 does NOT hang and returns the literal
"ExtraRAM" placeholder that slow_devices.vhdl:568-584 serves when
expansionram_eternally_busy='1' — PROOF that in no-techmap builds the DDR3
controller never completes calibration and is declared eternally busy, while
the rest of the machine runs normally (v28 boots; v31's no-video = same root,
worse netlist/placement luck). H46 scope = the DDR3/expansionram cone only.
BONUS for H48: the placeholder is CONSTANT data, yet the 16-byte read came
back with 5 bytes corrupted to 01 (bytes 1-5) — so the varying-byte
corruption seen on v30's attic is most likely a serial-monitor slow-device
read-pacing artifact (stale bus value), NOT DDR3 corruption. v30 attic may be
healthy; CPU-side BASIC PEEK/POKE loop is the deciding test.

## H46 REFRAMED (2026-08-19 late): native S packing EXONERATED; placement-luck theory
Netlist forensics: the DDR3/sdramctrl/slow_devices cone contains ZERO
distributed RAM/SRL cells (only pin-locked PHY primitives, identical 101
cells v30 vs v31); the ONLY native-S sites in no-techmap builds are termmem
(128x RAM256X1S) and hdmi0.buf.0 (27x RAM128X1S); clock270 passes post-route
timing in BOTH v30 and v31. Board evidence on v28 (no techmap, yosys 0.66,
predates renderer fix — built 22:23 vs rewrite commit 23:14, so its zigzag +
H45 shift are expected): matrix text READABLE and video WORKS → both native-S
sites are functional on hardware. Therefore the techmap never fixed anything
functionally — it reshuffled placement. H46 is now: DDR3 calibration
succeeds/fails with placement luck; prime suspect = the controller's
clock81/270/324 cross-domain paths, which nextpnr does not time AT ALL (H40
lesson). Techmap: keep or drop becomes irrelevant once this is understood;
the flow needs either CDC-path constraints, placement pinning for the DDR3
fabric logic, or nextpnr inter-domain timing.
TEST IN FLIGHT: container32 = v31 netlist + SEED=6. If it calibrates,
placement-luck is proven.

## H46 CONFIRMED (2026-08-19 23:15, board): DDR3 calibration = placement roulette
container32 (IDENTICAL netlist to v31, SEED=6): BOOTS TO BASIC, busy LED
UNLIT — DDR3 calibration completes. Same netlist, seed 5 = eternal busy;
seed 6 = works. QED: no functional bug in the no-techmap netlist; native
RAM128/256X1S packing fully exonerated; the lutram_s_map techmap was a
placebo all along (its only effect was placement reshuffling). H46 final
form: DDR3 calibration succeeds or fails with placement, prime suspect the
clock81/270/324 cross-domain paths that nextpnr never times (H40 class), or
coarse intra-domain modeling at 270/324. Practical flow consequence: EVERY
build needs the busy-LED check after flash until the paths are constrained
or nextpnr grows inter-domain timing; seed is part of the recipe. Techmap
decision now cosmetic — keeping it in the Makefile is harmless but no
longer load-bearing. Upstream angle: strengthens the case for the H40
inter-domain timing gap issue (concrete hardware casualty: DDR3 calibration
flipping with seed).

## H48 CONFIRMED REAL (2026-08-19 23:30, board, v32): attic read path unstable, CPU-side
BASIC-side test on container32 (typed via new vk_type.py virtual-key injector;
$ was first mistyped as 4 — shift needs a two-phase chord, hold shift one
poke before the key; fill went to decimal 48000000 harmlessly, redone with
decimal 134217728 = $8000000):
- fill 0..255, verify count of mismatches: run1 F=76, run2 F=165 (same
  memory, no rewrites) -> READ path unstable, not writes.
- PRINT PEEK of bytes 0,1,2 (expect 0,1,2): all three return 122 — fast
  back-to-back reads serve one stale value.
NOT a serial-monitor artifact (that was the H48 demotion theory — dead).
Signature = marginal ready/latch handshake in the DDR3 controller <-> CPU
bus CDC; same untimed-CDC class as H46, one level down: calibration passing
does not mean the data path is sound. Attic has likely been marginal in
EVERY build (v30 monitor flakiness now reinterpreted); placement sets
severity. NEXT HUNT: sdram_controller_wukong.vhdl / slow_devices CDC audit
(synchronizers on ready toggle + rdata latch enable), then constrain or fix.
Until then: attic is NOT usable for real data.
Board tools added: vk_type.py (virtual-key typing incl. shift chords),
screendump.py (80x25 screen-code dump to text).

## H48 evidence addendum (user manual test, v32): read path WEDGES
User-side loop (PRINT I,PEEK($8000000+I)): first run showed some correct
values; second and all further runs returned the CONSTANT 8 for every
address. Combined with F=76 -> F=165 degradation and the 122,122,122
triple-read: the attic read path progressively DESYNCS and then wedges,
serving one stale rdata value forever. Prime suspect narrowed: the
request/ready TOGGLE handshake in the slow_devices <-> sdram_controller
CDC — one dropped/doubled toggle edge permanently offsets the protocol
(classic toggle-desync wedge). Likely reproducible in a two-clock sim of
the controller glue; hunt there before touching timing.

## H48 ROOT CAUSE FOUND + FIXED (2026-08-20, atticsim differential harness)
The wedge is NOT the slow_devices<->sdram_controller toggle CDC (both run
on pixelclock — there is no clock crossing there), and NOT untimed-CDC at
all: it is a Wishbone-pipelined handshake protocol bug introduced by the
v25 register slice, plus two accomplices.

Mechanism (proven in sim, himbaechel-wukong/atticsim/):
1. sdram_controller_wukong pulses wb_stb for ONE cycle. UberDDR3 accepts a
   request only if o_wb_stall=0 in that same cycle (ddr3_controller.v:3795)
   and raises stall SPONTANEOUSLY when a refresh sequence starts
   (ddr3_controller.v:803) — a stb pulse into a rising stall is silently
   dropped.
2. The v25 register slice changed the FSM's stall checks from raw wb_stall
   to wb_stall_r (one cycle stale). The *_CHECK_STALL states sample stall
   one cycle after presenting stb — with RAW stall that is exactly the
   acceptance cycle (the original design was correct); with wb_stall_r the
   FSM misjudges acceptance by one cycle:
   - stall rises on the stb cycle  -> request dropped, FSM thinks accepted,
     parks in WAIT_ACK forever -> busy stuck high -> WEDGE;
   - stall falls on the stb cycle  -> request accepted, FSM thinks stalled,
     re-issues -> double transaction -> stray ack can serve a later read
     with the previous read's data (the 1-3 corrupt bytes / neighbor
     duplication seen on the board pre-wedge).
3. Accomplice A (upstream 42d32707c): slow_devices' ExpansionRAMReadWait
   timeout was disabled (decrement now only in CartridgePort states), so a
   missing data_ready strobe waits forever.
4. Accomplice B (our H26 CPU watchdog): gs4510 times out after 1024 cycles
   and consumes whatever stale slow_access_rdata holds -> every PEEK
   returns one constant forever. All board symptoms explained; with
   refresh every ~630 cycles at 81MHz the per-read drop probability makes
   a wedge near-certain within a few hundred PEEKs.

Sim proof: atticsim harness (real slow_devices + real sdram_controller RTL,
behavioral UberDDR3 wishbone model with drop-on-stall semantics, gs4510-
faithful CPU driver incl. H26 timeout). Directed 1-cycle stall pulse swept
over issue offsets: k=2 -> drop, WAIT_ACK wedge, busy stuck (exact
prediction); k=1 -> accepts+2 double-issue. Randomized refresh soak
wedged the same way.

FIX (sdram_controller_wukong.vhdl): the six stb/stall handshake decisions
(IDLE read+write issue, READ/WRITE_WAIT_STALL, READ/WRITE_CHECK_STALL)
reverted to RAW wb_stall; the register slice stays on the heavy returns
(wb_ack_r/wb_rdata_r/debug_r pair — must stay together, ack qualifies
rdata). After fix: all 16 sweep offsets pass (genuine drop at k=2 detected
via CHECK_STALL and re-issued), soak 617/8 + aggressive 97/5: 12954
transactions, 61 refresh drops all transparently retried, 0 mismatches,
0 timeouts.

BONUS BUG (found by the harness, fixed): the write_burst_data/select
process was sensitive to wdata only (upstream bug) — stale byte-offset on
consecutive same-data writes corrupts the write-cache adoption path in
SIMULATION (synthesis unaffected). Added address to the sensitivity list.

Board verdict pending v33. Upstream candidates: the stall-handshake
correctness note (upstream original is correct; keep as documentation),
the sensitivity-list fix, and the slow_devices ReadWait timeout removal
(report to mega65-core with this analysis).

## Attic read-line cache (2026-08-20, perf step 1, v34 candidate)
sdram_controller_wukong now keeps the last 128-bit line returned by a DDR3
read (previously served 1 byte, discarded 15) and serves same-line reads
from the IDLE fast path without a wishbone round trip. Coherence: write
cache is checked first on reads (newer bytes shadowed via select bits);
the write-miss flush invalidates a matching read line (the one staleness
hazard — dropping the select shadowing). atticsim P4: in-line reads 5.0 ->
2.0 cpu cycles (sequential scans ~2.3x); P5 coherence torture + P2 fresh-
line stall sweep + locality-biased soak all clean. Next steps if wanted:
next-line prefetch (silent_read plumbing exists), then the full upstream
current_cache_line/slow_prefetched fast path.

## H48 part 2 (2026-08-20 board v33 + atticsim): request-bus CDC race found + fixed
Board v33: wedge GONE (F improves run-over-run, protocol fix holds), but
fill/verify still corrupt: F=76 on run1 (EXACTLY matching v32 run1 across
different placements!), F=45 on run2. CPU-side PEEK forensics: transient
neighbor-duplication (byte n returns byte n-1's value, heals on re-read)
+ persistent zeros (bytes never written, heal on rewrite). Mechanism:
gs4510 launches slow_access address/wdata/write AND the request toggle on
the same cpuclock edge; slow_devices samples on pixel edges 12-24ns later;
nextpnr leaves cpuclock->pixelclock UNTIMED (H40) -> fast 1-bit toggle +
slow multi-bit bus = slow_devices services a STALE ADDRESS: reads return
the previous byte, writes land on the previous address. Phase-of-issue
dependent -> deterministic per interpreter cycle stream -> identical F=76
for identical program history across builds (the smoking-gun coincidence).
Also explains v28's corrupted placeholder reads (address-muxed constant)
and monitor-path corruption (same gs4510 slow bus machinery).
REPRO: atticsim P6 with 26ns transport skew on the request bus: 8/8 ops
corrupted against pre-fix slow_devices.
FIX (slow_devices.vhdl, CPU semantics preserved; the alternative — gs4510
launching data one cpu cycle before the toggle — was prototyped but
rejected to avoid touching CPU bus timing): 3-stage synchronizer on
slow_access_request_toggle; request detection + last-toggle bookkeeping
use sync3. Bus gets >=36ns settle before triage, 48ns before the address
is latched for the DDR3 issue; metastability handled. Validated: P6
clean at 26/34ns skew, soaks clean with 26ns skew permanently applied,
latency cost = 2 pixel cycles (miss 5.0->6.0 cpu cycles, cache hit 2.0).
Upstream candidate for mega65-core (helps any flow without cross-clock
constraints; harmless under Vivado). gs4510 shadowram has a related
"address a cycle early" trick (gs4510.vhdl ~4383) — different path.

## H48 part 3 (2026-08-20 board v34): return-direction rdata race under DMA pacing
v34 board: BASIC fill/verify F=0 TWICE (parts 1+2 hw-confirmed) — but
hyperramtest's size probe (lpeek/lpoke = DMAgic) hit "$8000000 corrupted
!= $BD (saw $A8, re-read yields $BD)". $A8 = $AA AND $BD — the previous
transaction's byte ($AA) mixed with the new one: the rdata bus was
sampled MID-FLIGHT. Correction to part-2 analysis: gs4510's
read_data_copy samples slow_access_rdata at the cpu edge that DETECTS
the ready toggle (12-36ns after publish depending on phase), NOT one
cycle later as earlier claimed. BASIC PEEKs passed via phase/routing
luck; DMA's fixed tight phasing and op volume exposed it.
REPRO: atticsim P6c (transport skew on rdata toward the CPU, ready
fast): 8/8 stale at 25/37ns skew against the pre-fix slow_devices.
FIX (slow_devices.vhdl): flag-late publish — all internal completion
sites drive slow_access_ready_toggle_int; the port gets it TWO pixel
cycles later while slow_access_rdata is driven immediately. Every
consumer (CPU load, DMAgic, monitor) then has 24ns+ of settled rdata
before the flag can be observed, regardless of its sampling edge.
Validated: P6c 0/8 at 13/25/37ns, request-direction P6 still clean,
soaks clean. Latency: miss 6.0->7.0 cpu cycles, cache hit 2.0->3.0.
The three H48 defects together: (1) wishbone stall misjudgment (v25
register slice, wedge), (2) request-direction stale address (3FF sync),
(3) return-direction stale data (flag-late). All one upstream story:
nextpnr does not time cpu<->pixel crossings (H40); see
nextpnr related-clocks plan for the tool-side fix.
