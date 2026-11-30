 _       ___    ____  ____    ___    ___   __  _ 
| |     /   \  /    ||    \  /   \  /   \ |  |/ ]
| |    |     ||   __||  o  )|     ||     ||  ' / 
| |___ |  O  ||  |  ||     ||  O  ||  O  ||    \ 
|     ||     ||  |_ ||  O  ||     ||     ||     \
|     ||     ||     ||     ||     ||     ||  .  |
|_____| \___/ |___,_||_____| \___/  \___/ |__|\_|


# 1/11/26 & 2/11/26 — Initial Architecture & Design

Defined required inputs as 5-bit letters (26 letters), 3-bit rotor selections (3 of 5), 5-bit initial positions per rotor, and 10-bit plugboard links (up to 10 pairs), structured into 32-bit configuration words (Rotors + Positions, Notch positions + plugboard, and remaining plugboard pairs with config/concatenate bits).

State Machine: Mapped the Enigma pipeline as input letter -> plugboard -> Rotor 1->2->3 -> reflector -> reverse rotor order 3->2->1 -> plugboard -> output.

First Iteration Scope: Create rotors LUT (forward only) and rotor selection configuration only to measure baseline area before expanding.

# 6/11/26 — First Testbench & Synthesis Attempt

[Good] Created a testbench to verify rotor logic, configuration loading, outputs, and storage flops.

[Bad] Ran synthesis using LibreLane and encountered build issues requiring further investigation.

# 11/11/26 — Initialisation Fixes, Reflector & Rotor Stepping (flagged for future area optimisation) 

[Good] (Area: ~40%} Fixed LibreLane synthesis issues by initialising wire values; incorrect wire lables for Vulkos; synthesis reported area utilisation around 40%.

[Bad] (Timing/Slew) Noticed slew errors during synthesis; non-blocking for programming, noted for future cleanup.

LUT Implementation: Implemented the reflector and separate inverse rotor LUTs for easier visualisation and coding and updated the testbench to check intermediate values for rotor and inverse rotor.

Rotor Stepping: Designed single-step rotor indexing per keypress using $$Index_{fwd} = (input + pos)$$ and $$Index_{inv} = (LUT(Index_{fwd}) - pos)$$ (implemented, still needs verification).

# 14/11/26 — Simulation Verification, Rollover & Space/Pin Limits

[Good] (Simulation & Bug Fixes) Verified the indexing equations in simulation and fixed binary typos from the previous iteration.

Added modulo-26 rollover add/subtract functions (rolling back to 25), notch rotation for rotors 2 and 3 (including double-stepping), and an input guard check (<= 26) (similar to N-bit counter logic)

[Bad] (Area: >100%) Hit a space limitation that blocked synthesis; try to reuse forward LUTs for inverse lookups, to allow for more space.

[Bad] Hit an upload/build error because ui_in and uio_in are restricted to 8 bits each.

# 15/11/26 — Multi-Cycle Input Loading & LUT Iteration Attempt

[Good] Input Width Fix: Resolved the 8-bit pin limit by adding a register that loads the 24-bit configuration over 3 clock cycles (15 bits for initial rotor positions + 9 bits for rotor selection), this implementation needs bit concatination.

[Bad] (Area: 103% -> 127%) Attempted to remove redundant inverse LUTs by iterating over existing forward LUTs to find target letters, which somehow increased area utilisation from 103% to 127%.

# 16/11/26 — Clocked Architecture & Major Area Reduction

[Good] (Area: 127% → 59% (-48%))(Improved Timing) Identified that unclocked functions were rebuilding LUTs on every call; replaced them with a clocked sequence stepping through each rotor, improved clock distribution, lowered critical path time, and cut area to 59%.

[Good] Updated the testbench to match the new multi-cycle clock timings.

[Bad] New testbench, showed issues with design modification, needs to be investigated.

# 23/11/26 — Code Refactor, Control FSM & Expanded Testing

[Good] (Area: 59% -> 54.7%) Refactored code into src/rotor_luts.vh for constant LUTs, and easier code readability, fixed stage indexing to start at 0 instead of 1, and added a read-once trigger `(wire go = trig & ena & config_loaded & (state == IDLE);)` with IDLE and ROT states, reducing area to 54.7%.

[Good] Expanded Testbench: Added standardised Enigma tests across varied rotor configurations and initial positions, checking intermediate rotor values, A ↔ Z modulo rollovers, and double-notch stepping.

# 26/11/26 — Pin Mapping, Slew Tuning & Initial Plugboard

[Good] Configured pins properly in info.yaml, allowing the GitHub Actions runs to pass.

[Bad] (Area: 54.7% -> 53%) (Timing/Slew: Worse) Combined forward and reverse rotor tables into a single case statement; reverted because it only saved 1% area while increasing slew errors by large margin.

[Timing / Compute Limit] Split the rotor function into 2 phases (address phase + lookup phase) to buffer values and improve clock timings; hit the weekly compute limit while testing buffer/configuration iterations.

Plugboard: Added a 2-pair plugboard to measure area impact before scaling to all 10 pairs.

# 27/11/26 — Testbench Rewrite & Full 10-Pair Plugboard Expansion

Migrated to iverilog and GitHub actions (due to compute limitation), rewriting the testbench into block checks using $$R^{-1}(R(x)) = x$$ and $$P(P(x)) = x$$.

[Good] (Area: ~61%) Synthesised with the 2-pair plugboard at ~61% utilisation, hence room for expansion.

Full Plugboard: Expanded the design to all 10 plugboard pairs (requiring 20 bytes of configuration at 5 bits per letter across 8-bit input words) (and checking for violations of matching letter in different pair, or letter value being over 25)

# 28/11/26 — 10-Pair Synthesis Failure & XOR Optimisation

[Bad] (Area: 61% → 144.1%) Github actions increased to 144.1%. Area to optmise: duplicate plugboard instances (plug_in and plug_out, doubling 20 comparisons and range checks) and using a 100-bit plug storage register.

[Good] Single Plugboard & XOR Logic: Single shared plugboard instance and replaced the N-to-1 mux with XOR-based comparisons.

# 29/11/26 — Validation Flags & Iterative Area Optimisations

[Good] Input Validation: Added configuration error checking and an output valid bit to flag invalid letters or rotor selections.

[Bad] (Area: 144.1% → 95% Placement Failed) Area dropped to 95%, but LibreLane detailed placement still failed due to CTS.

Changing Density did not change output and Detailed Placement still failed, reverted back to the default 60%

[Bad] (Area: 99.4% Density) Changed rotor_luts.vh default cases to don't-care (x), but still over maximum limit and leaving no room for CTS buffers.

[Good] (Area: 95% -> 93%) Replaced the 100-bit register with a LUT mapping unswapped letters to themselves, lowering area to 93%, though placement still needed more headroom.

[Bad] (Area: 93% ->  101.6%) Shared mod26_add/mod26_sub logic and fixed a Yosys multi-driver error on pending_a, but area climbed back to 101.6% and failed the build.

[Bad] (Area: 108% -> 110%) Optimised modulo arithmetic and shared forward/inverse lookup selection, but area reached 108% (even after removing 2 plugs) and ~110% after splitting storage into multiple flops.

# 30/11/26 — Plugboard Scaling Isolation

[Good] Root-Cause Isolation: Reverted to 2 plugboard slots using multiple registers, confirming the large 10-pair plugboard loops were the issue and that separate registers are cleaner than a single 100-bit register.

[Bad] (Area: 115%) Increasing to 4 plugboard pairs pushed area back to 115%; next step is retrying the plugboard LUT approach.

[Good] (Area: 70%) After reverting to 2 pairs and switching to try the LUT implementation again.

[Bad] (Area: 144%) Increasing these to 10 pairs again increased the placement area to well over 100% limit. Need to revert back to 2 pairs 

[Good] (Area: 77%) Passed Detailed routing, revert back to previous commit 