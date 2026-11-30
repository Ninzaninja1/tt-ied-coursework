// =============================================================================
//  tb.v - self-checking testbench for tt_um_ninzaninja1_ied_coursework
//
// * An independent behavioural Enigma model (m_* regs, model_load/model_enc)
//   is run in lock-step with the DUT. Every letter is compared against it.
// * Rotor wiring/notches are re-typed here from the standard Enigma I-V and
//   reflector B, so a typo in rotor_luts.vh shows up as a mismatch.
// * On RTL sim the DUT's internal pos1..3 / slotN_sel are also compared
//   (helps find WHICH part broke). All peeks are under `ifndef GL_TEST`.
//
//  PIN MAP:  ui_in[4:0]=letter  ui_in[7]=strobe  uio_in=config byte
//            uo_out = {valid, 0, config_error, result[4:0]}
//
//  TIMING (N = clock edge that samples the strobe high):
//    N+1 go (rotors step, valid->0) ... N+LAT valid->1 (LAT=9 by default)
//    invalid letter (>=26): valid=1 and result=letter already after N+1.
//    A 2nd strobe sampled at N+P is accepted only if P >= LAT.
//
//  DEBUGGING: failures print  [ERR] t=<time> test=<name> ctx=<loop var> : msg
//  followed by expected/got values. Waves: tb.vcd. Comment a test out in the
//  main `initial` block at the bottom to isolate.
// =============================================================================

// Things I want checked in the testbench: 3 categories (Functionality, Response to signals, Boundary Conditions).

// Functionality:tests Enigma encryption behavior across rotors I–V, reflector B, plugboard cable swaps, mechanical rotor stepping (including notch carry, double-stepping, and '25 -> 0' rollovers), 8-cycle valid-letter latency, reciprocity ('encrypt(encrypt(x)) = x'), and known-answer vectors.

// Response: tests how the design responds to power-up and sync resets of different lengths, resets  at mid-config or mid-encryption (and check for remnants), strobe pulse widths and spacing, 'ena' held low or toggled across 'E0/E1'/mid-encryption/config loading, and unused plugboard values

// Boundary Conditions: This testbench tests out-of-range and unused values across inputs, including rotor positions 27 to 31, invalid rotor selects 5 to 7  (expected fallback to rotor I), unused plugboard endpoint codes (26 to 31) on single or both ends, invalid letter codes (26 to 31) (echoed without stepping), and reserved/junk bits on `ui_in[6:5]` and plug config bytes `uio_in[7:5]`.

`timescale 1ns/1ps

module tb;
  parameter LAT     = 9;
  parameter VERBOSE = 0;

  // ---------------------------------------------------------------- DUT hookup
  reg clk = 0, rst_n = 0, ena = 1;
  reg [7:0] ui_in = 0, uio_in = 0;
  wire [7:0] uo_out, uio_out, uio_oe;

  tt_um_ninzaninja1_ied_coursework dut (
`ifdef GL_TEST
    .VPWR(1'b1), .VGND(1'b0),
`endif
    .ui_in(ui_in), .uo_out(uo_out), .uio_in(uio_in), .uio_out(uio_out),
    .uio_oe(uio_oe), .ena(ena), .clk(clk), .rst_n(rst_n));

  always #5 clk = ~clk;

  // ------------------------------------------------------------ bookkeeping
  integer errors = 0, tests_run = 0, fail_tests = 0, test_err0 = 0;
  integer ctx = 0;                       // loop variable shown in error messages
  integer seed = 32'hC0FFEE;
  reg [8*44-1:0] tname;
  reg [4:0] last_l;                      // last letter sent by enc()
  reg [4:0] g_out;                       // last result captured by enc()

  task begin_test(input [8*44-1:0] n);
    begin
      tname = n; test_err0 = errors; tests_run = tests_run + 1; ctx = 0;
      if (VERBOSE) $display("[....] %0s", tname);
    end
  endtask

  task end_test;
    begin
      if (errors == test_err0) $display("[PASS] %0s", tname);
      else begin fail_tests = fail_tests + 1;
        $display("[FAIL] %0s (%0d errors)", tname, errors - test_err0); end
    end
  endtask

  task err_msg(input [8*48-1:0] m);
    begin
      errors = errors + 1;
      $display("  [ERR] t=%0t test=%0s ctx=%0d : %0s | uo_out=%b", $time, tname, ctx, m, uo_out);
    end
  endtask

  // ------------------------------------------------------- reference model
  reg [4:0] rw   [0:129];   // forward wiring  [rotor*26 + in]
  reg [4:0] rinv [0:129];   // inverse wiring
  reg [4:0] refl [0:25];
  reg [4:0] nt   [0:4];     // notch positions I..V = Q,E,V,J,Z
  reg [4:0] m_plug [0:25];
  reg [2:0] m_s1, m_s2, m_s3;
  reg [4:0] m_p1, m_p2, m_p3, m_out, m_res;
  reg       m_err = 0, m_valid = 0;
  reg [7:0] cfg [0:22];

  task init_wiring;
    integer r, i; reg [8*26-1:0] s; reg [7:0] ch;
    begin
      for (r = 0; r < 5; r = r + 1) begin
        case (r)
          0: s = "EKMFLGDQVZNTOWYHXUSPAIBRCJ";
          1: s = "AJDKSIRUXBLHWTMCQGZNPYFVOE";
          2: s = "BDFHJLCPRTXVZNYEIWGAKMUSQO";
          3: s = "ESOVPZJAYQUIRHXLNFTGKDCMWB";
          default: s = "VZBRGITYUPSDNHLXAWMJQOFECK";
        endcase
        for (i = 0; i < 26; i = i + 1) begin
          ch = s[8*(25-i) +: 8];
          rw[r*26+i] = ch - 8'd65;
        end
        for (i = 0; i < 26; i = i + 1) rinv[r*26 + rw[r*26+i]] = i;
      end
      s = "YRUHQSLDPXNGOKMIEBFZCWVJAT";
      for (i = 0; i < 26; i = i + 1) begin ch = s[8*(25-i) +: 8]; refl[i] = ch - 8'd65; end
      nt[0] = 16; nt[1] = 4; nt[2] = 21; nt[3] = 9; nt[4] = 25;
    end
  endtask

  function [4:0] mfwd; input [2:0] sel; input [4:0] pos; input [4:0] x;
    integer t, o;
    begin t = (x + pos) % 26; o = rw[sel*26 + t]; mfwd = (o + 26 - pos) % 26; end
  endfunction
  function [4:0] minv; input [2:0] sel; input [4:0] pos; input [4:0] x;
    integer t, o;
    begin t = (x + pos) % 26; o = rinv[sel*26 + t]; minv = (o + 26 - pos) % 26; end
  endfunction

  // Parse cfg[] exactly as the documented stream says.
  task model_load;
    integer i; reg [7:0] b0, b1, b2, ba, bb; reg [4:0] a, b; reg [2:0] t3;
    begin
      b0 = cfg[0]; b1 = cfg[1]; b2 = cfg[2]; m_err = 0;
      m_s1 = b0[2:0]; m_s2 = b0[5:3]; t3 = {b1[0], b0[7:6]};
      if (m_s1 >= 5) begin m_s1 = 0; m_err = 1; end
      if (m_s2 >= 5) begin m_s2 = 0; m_err = 1; end
      if (t3   >= 5) begin t3   = 0; m_err = 1; end
      m_s3 = t3;
      m_p1 = b1[5:1];            if (m_p1 >= 26) m_p1 = 0;
      m_p2 = {b2[2:0], b1[7:6]}; if (m_p2 >= 26) m_p2 = 0;
      m_p3 = b2[7:3];            if (m_p3 >= 26) m_p3 = 0;
      for (i = 0; i < 26; i = i + 1) m_plug[i] = i;
      for (i = 0; i < 10; i = i + 1) begin   // applied sequentially, like the DUT
        ba = cfg[3+2*i]; bb = cfg[4+2*i]; a = ba[4:0]; b = bb[4:0];
        if (a < 26 && b < 26) begin m_plug[a] = b; m_plug[b] = a; end
      end
      m_valid = 0; m_res = 0;
    end
  endtask

  task model_enc(input [4:0] l);
    reg n1, n2; reg [4:0] x;
    begin
      if (l >= 26) m_out = l;
      else begin
        n1 = (m_p1 == nt[m_s1]); n2 = (m_p2 == nt[m_s2]);
        m_p1 = (m_p1 == 25) ? 0 : m_p1 + 1;
        if (n1 | n2) m_p2 = (m_p2 == 25) ? 0 : m_p2 + 1;
        if (n2)      m_p3 = (m_p3 == 25) ? 0 : m_p3 + 1;
        x = m_plug[l];
        x = mfwd(m_s1, m_p1, x); x = mfwd(m_s2, m_p2, x); x = mfwd(m_s3, m_p3, x);
        x = refl[x];
        x = minv(m_s3, m_p3, x); x = minv(m_s2, m_p2, x); x = minv(m_s1, m_p1, x);
        m_out = m_plug[x];
      end
      m_res = m_out; m_valid = 1;
    end
  endtask

  // ------------------------------------------------------ DUT peek helpers
  reg [4:0] d_p1, d_p2, d_p3;
  task get_dpos;
    begin
`ifndef GL_TEST
      d_p1 = dut.pos1; d_p2 = dut.pos2; d_p3 = dut.pos3;
`else
      d_p1 = m_p1; d_p2 = m_p2; d_p3 = m_p3;
`endif
    end
  endtask

  task chk_pos;
    begin
      get_dpos;
      if ({d_p1,d_p2,d_p3} !== {m_p1,m_p2,m_p3}) begin
        err_msg("rotor position mismatch");
        $display("        positions (right,mid,left)  DUT=%0d,%0d,%0d  model=%0d,%0d,%0d",
                 d_p1, d_p2, d_p3, m_p1, m_p2, m_p3);
      end
    end
  endtask

  // Hard-coded expected positions (checks the model AND the DUT)
  task exp_pos(input [4:0] a, b, c);
    begin
      if ({m_p1,m_p2,m_p3} !== {a,b,c}) err_msg("MODEL pos != hand-computed pos");
      get_dpos;
      if ({d_p1,d_p2,d_p3} !== {a,b,c}) begin
        err_msg("DUT pos != hand-computed pos");
        $display("        expected %0d,%0d,%0d  DUT=%0d,%0d,%0d", a, b, c, d_p1, d_p2, d_p3);
      end
    end
  endtask

  task chk_cfg_internal;
    begin
`ifndef GL_TEST
      if (dut.config_loaded !== 1'b1) err_msg("config_loaded not set after 23 bytes");
      if ({dut.slot1_sel,dut.slot2_sel,dut.slot3_sel} !== {m_s1,m_s2,m_s3}) begin
        err_msg("rotor select mismatch after config");
        $display("        DUT sel (1,2,3)=%0d,%0d,%0d model=%0d,%0d,%0d",
                 dut.slot1_sel, dut.slot2_sel, dut.slot3_sel, m_s1, m_s2, m_s3);
      end
`endif
      chk_pos;
    end
  endtask

  task chk_io;   // static outputs
    begin
      if (uo_out[6] !== 1'b0)  err_msg("uo_out[6] should be 0");
      if (uo_out[5] !== m_err) err_msg("config_error (uo_out[5]) wrong");
      if (uio_oe !== 8'h00 || uio_out !== 8'h00) err_msg("uio_oe/uio_out should be 0");
    end
  endtask

  // Compare uo_out with the model's expected valid/result + positions
  task chk_final;
    begin
      if (uo_out[7] !== m_valid || uo_out[4:0] !== m_res) begin
        err_msg("valid/result mismatch");
        $display("        letter=%0d('%c')  expected valid=%b result=%0d('%c')  got valid=%b result=%0d('%c')",
          last_l, (last_l<26)?(8'd65+last_l):8'd63, m_valid, m_res, (m_res<26)?(8'd65+m_res):8'd63,
          uo_out[7], uo_out[4:0], (uo_out[4:0]<26)?(8'd65+uo_out[4:0]):8'd63);
      end
      chk_io; chk_pos;
    end
  endtask

  // ------------------------------------------------------- stimulus tasks
  reg junk_en = 0;                 // when 1: ui_in[6:5]=11 and uio_in random
  integer cfg_stb_at = -1;         // -1 none, k = strobe sampled with config byte k, -2 = held high
  reg [4:0] cfg_stb_letter = 5'd5;
  always @(negedge clk) if (junk_en) uio_in = $random(seed);

  task do_reset(input integer len);   // assert rst_n low for len clock edges, leave it low
    begin
      @(negedge clk); rst_n = 0; uio_in = 0;
      ui_in = (cfg_stb_at == -2) ? 8'h80 : 8'h00;
      repeat (len) @(posedge clk);
      #1;
      if (uo_out !== 8'h00) err_msg("outputs not 0 after reset");
    end
  endtask

  // Send first n config bytes (n=23 = full). Releases reset with byte 0.
  task send_cfg_n(input integer n);
    integer k, last;
    begin
      last = (n >= 23) ? 23 : n - 1;
      for (k = 0; k <= last; k = k + 1) begin
        @(negedge clk);
        if (k == 0) rst_n = 1'b1;
        uio_in = (k < 23) ? cfg[k] : 8'h00;
        ui_in  = (cfg_stb_at == -2 || k == cfg_stb_at) ? {1'b1,2'b00,cfg_stb_letter} : 8'h00;
      end
      cfg_stb_at = -1;
    end
  endtask

  task load_only;   // model + stream config (no new reset)
    begin
      model_load; send_cfg_n(23); chk_cfg_internal;
      if (uo_out !== {1'b0,1'b0,m_err,5'd0}) err_msg("outputs wrong after config load");
    end
  endtask
  task fresh_len(input integer len); begin do_reset(len); load_only; end endtask
  task fresh; begin fresh_len(2); end endtask

  // cfg builders: s=3-bit rotor select, p=5-bit position (raw, may be invalid)
  task setc(input [2:0] s1, s2, s3, input [4:0] p1, p2, p3);
    integer i;
    begin
      cfg[0] = {s3[1:0], s2, s1};
      cfg[1] = {p2[1:0], p1, s3[2]};
      cfg[2] = {p3, p2[4:2]};
      for (i = 3; i < 23; i = i + 1) cfg[i] = 8'h1F;   // unused cable
    end
  endtask
  task cable(input integer n, input [7:0] a, b);   // n = 1..10
    begin cfg[3+2*(n-1)] = a; cfg[4+2*(n-1)] = b; end
  endtask
  task std_cables;   // 10 cables: (A B)(C D)...(S T)
    integer i; begin for (i = 1; i <= 10; i = i + 1) cable(i, 2*(i-1), 2*(i-1)+1); end
  endtask

  // one-cycle strobe pulse; returns at the negedge after sampling edge N
  task raw_pulse(input [4:0] l);
    begin
      @(negedge clk); ui_in = {1'b1, junk_en ? 2'b11 : 2'b00, l};
      @(negedge clk); ui_in = {1'b0, junk_en ? 2'b11 : 2'b00, l};
    end
  endtask

  // full checked encryption: latency, valid timing, result, positions
  task enc(input [4:0] l);
    integer i; reg early;
    begin
      last_l = l; early = 0;
      model_enc(l);
      raw_pulse(l);
      if (l < 26)
        for (i = 1; i < LAT; i = i + 1) begin
          @(posedge clk); #1;
          if (uo_out[7] !== 1'b0 && !early) begin
            early = 1; err_msg("valid early / not cleared at go");
            $display("        seen at N+%0d, expected 0 until N+%0d", i, LAT);
          end
        end
      @(posedge clk); #1;      // N+LAT (valid letters) or N+1 (invalid letters)
      g_out = uo_out[4:0];
      chk_final;
    end
  endtask

  integer ii, rv;
  task rl; begin rv = {$random(seed)} % 26; end endtask
  task enc_all; begin for (ii = 0; ii < 26; ii = ii + 1) enc(ii); end endtask
  task enc_n(input integer n); integer k; begin for (k = 0; k < n; k = k + 1) begin rl; enc(rv); end end endtask

  task enc_str(input [8*16-1:0] msg, input integer n, input [8*16-1:0] expct);
    integer k; reg [7:0] c, e;
    begin
      for (k = 0; k < n; k = k + 1) begin
        c = msg[8*(n-1-k) +: 8]; e = expct[8*(n-1-k) +: 8];
        enc(c - 8'd65);
        if (g_out + 8'd65 !== e) begin
          err_msg("known-answer mismatch");
          $display("        char %0d: in '%c' expected '%c' got '%c'", k, c, e, 8'd65 + g_out);
        end
      end
    end
  endtask

  // =========================================================== FUNCTIONALITY
  task t_kat;
    begin
      begin_test("F: known-answer vectors (I-II-III, AAA)");
      setc(2,1,0, 0,0,0); fresh; enc_str("AAAAA", 5, "BDZGO");
      setc(2,1,0, 0,0,0); fresh; enc_str("HELLOWORLD", 10, "ILBDAAMTAZ");
      end_test;
    end
  endtask

  task t_rotors;   // every rotor I-V in every slot
    integer r, s, a, b;
    begin
      begin_test("F: rotors I-V in each slot");
      for (r = 0; r < 5; r = r + 1) for (s = 0; s < 3; s = s + 1) begin
        a = (r+1) % 5; b = (r+2) % 5; ctx = r*10 + s;     // ctx = rotor*10+slot(0=right)
        case (s) 0: setc(r,a,b, 3,7,11); 1: setc(a,r,b, 3,7,11); default: setc(a,b,r, 3,7,11); endcase
        fresh; enc_n(8);
      end
      end_test;
    end
  endtask

  task t_plug;
    begin
      begin_test("F: plugboard cables");
      ctx = 1; setc(2,1,0, 4,9,14); cable(1,0,1);        fresh; enc_all;   // single A<->B
      ctx = 2; setc(2,1,0, 4,9,14); std_cables;          fresh; enc_all;   // 10 cables
      ctx = 3; setc(2,1,0, 4,9,14); cable(1,3,3);        fresh; enc_all;   // self cable = no-op
      ctx = 4; setc(2,1,0, 4,9,14); cable(1,24,25); cable(2,0,25); fresh; enc_all; // Z boundary
      end_test;
    end
  endtask

  task t_stepping;
    integer r;
    begin
      begin_test("F: stepping, notch carry, double step, rollover");
      // plain stepping
      setc(0,0,0, 0,0,0); fresh; enc(0); enc(0); enc(0); enc(0); enc(0); exp_pos(5,0,0);
      // notch carry out of right rotor I (notch Q=16): 15 ->16 (no carry) ->17 (carry) ->18
      setc(0,1,2, 15,0,0); fresh; enc(1); exp_pos(16,0,0); enc(1); exp_pos(17,1,0); enc(1); exp_pos(18,1,0);
      // carry out of every rotor type in the right slot
      for (r = 0; r < 5; r = r + 1) begin ctx = r; setc(r,1,2, (nt[r] + 25) % 26, 2, 3); fresh; enc_n(4); end
      // mid rotor at its notch pushes the left rotor (and itself) every type
      for (r = 0; r < 5; r = r + 1) begin ctx = 10+r; setc(0,r,2, 0, nt[r], 3); fresh; enc_n(4); end
      // classic double-step: right III, mid II, left I : A D U -> A D V -> A E W -> B F X
      ctx = 20; setc(2,1,0, 20,3,0); fresh;
      enc(0); exp_pos(21,3,0); enc(0); exp_pos(22,4,0); enc(0); exp_pos(23,5,1); enc_n(4);
      // rollovers 25 -> 0
      ctx = 21; setc(4,4,4, 25,25,25); fresh; enc(0); exp_pos(0,0,0);   // all three wrap at once (rotor V notch=Z)
      ctx = 22; setc(0,0,0, 25,3,5);   fresh; enc(0); exp_pos(0,3,5);   // right wraps, no carry
      ctx = 23; setc(0,0,0, 0,16,25);  fresh; enc(0); exp_pos(1,17,0);  // left wraps via mid notch carry
      // long odometer run through many carries and double-steps
      ctx = 24; setc(2,1,0, 0,0,0); fresh; enc_n(702);
      end_test;
    end
  endtask

  reg [4:0] msg [0:63];
  reg [4:0] ciph [0:63];
  task recip(input integer n);
    integer i;
    begin
      fresh;
      for (i = 0; i < n; i = i + 1) begin
        rl; msg[i] = rv; enc(rv); ciph[i] = g_out;
        if (ciph[i] == msg[i]) err_msg("letter encrypted to itself");
      end
      fresh;
      for (i = 0; i < n; i = i + 1) begin
        enc(ciph[i]);
        if (g_out !== msg[i]) begin
          err_msg("reciprocity broken"); $display("        i=%0d msg=%0d ciph=%0d back=%0d", i, msg[i], ciph[i], g_out);
        end
      end
    end
  endtask

  task t_recip;
    begin
      begin_test("F: reciprocity enc(enc(x))=x");
      ctx = 1; setc(0,1,2, 5,10,15);  std_cables; recip(40);
      ctx = 2; setc(4,3,2, 25,25,25); recip(40);
      ctx = 3; setc(1,0,4, 20,3,0);   cable(1,0,1); cable(2,5,9); cable(3,24,25); recip(40);
      end_test;
    end
  endtask

  task t_hold;   // valid/result stay put while idle
    integer k;
    begin
      begin_test("F: result held while idle");
      setc(2,1,0, 1,2,3); fresh; enc(7);
      for (k = 0; k < 20; k = k + 1) begin @(posedge clk); #1; chk_final; end
      end_test;
    end
  endtask

  // ================================================================ RESPONSE
  task t_powerup;
    begin
      begin_test("R: power-up reset, outputs clean");
      repeat (2) @(posedge clk); #1;          // rst_n has been low since t=0
      if (uo_out !== 8'h00) err_msg("outputs not 0 / X after power-up reset");
      if (uio_oe !== 8'h00 || uio_out !== 8'h00) err_msg("uio_oe/out not 0 at power-up");
      end_test;
    end
  endtask

  task t_reset_len;
    integer k;
    integer lens [0:4];
    begin
      begin_test("R: reset lengths 1,2,3,10,50");
      lens[0] = 1; lens[1] = 2; lens[2] = 3; lens[3] = 10; lens[4] = 50;
      for (k = 0; k < 5; k = k + 1) begin
        ctx = lens[k]; setc(2,1,0, 5,6,7); std_cables; fresh_len(lens[k]); enc_n(6);
      end
      // same config reloaded after use must replay identically (positions restored)
      ctx = 99; setc(1,2,3, 10,11,12); cable(1,0,1); fresh; enc_n(12); fresh; enc_n(12);
      end_test;
    end
  endtask

  task t_reset_midconfig;
    integer k; integer nb [0:6];
    begin
      begin_test("R: reset mid-config, no remnants");
      nb[0]=1; nb[1]=2; nb[2]=3; nb[3]=4; nb[4]=8; nb[5]=12; nb[6]=22;
      for (k = 0; k < 7; k = k + 1) begin
        ctx = nb[k];
        setc(7,2,1, 11,12,13); std_cables; model_load;     // dirty config (invalid sel -> error flag)
        do_reset(2); send_cfg_n(nb[k]);
        do_reset(1);                                        // reset under test (checks outputs==0)
        setc(0,1,2, 3,4,5);                                 // new: NO cables, valid
        load_only; enc_all;                                 // any stale cable/error/counter shows here
      end
      end_test;
    end
  endtask

  task t_reset_midenc;
    integer i;
    begin
      begin_test("R: reset mid-encryption, no remnants");
      for (i = 0; i <= 9; i = i + 1) begin
        ctx = i;     // reset hits edge N+i+1
        setc(2,1,0, 20,3,0); cable(1,0,1); cable(2,2,3); fresh;
        raw_pulse(7); repeat (i) @(posedge clk);
        do_reset(1);
        setc(0,2,4, 1,2,3);                                 // different, no cables
        load_only;                                          // also proves no stray valid during load
        enc_n(10);
      end
      end_test;
    end
  endtask

  task t_strobe_width;
    integer w; integer ws [0:5];
    begin
      begin_test("R: strobe pulse widths (1 enc each)");
      ws[0]=1; ws[1]=2; ws[2]=5; ws[3]=9; ws[4]=12; ws[5]=40;
      for (w = 0; w < 6; w = w + 1) begin
        ctx = ws[w]; setc(2,1,0, 3,4,5); cable(1,0,1); fresh;
        last_l = 6; model_enc(6);
        @(negedge clk); ui_in = {1'b1,2'b00,5'd6};
        repeat (ws[w]-1) begin @(negedge clk); ui_in = {1'b1,2'b00,5'd7}; end   // letter changes while held
        @(negedge clk); ui_in = 8'h00;
        repeat (LAT + 3) @(posedge clk); #1; chk_final;     // exactly one step, letter 6 only
        repeat (3) begin last_l = 9; enc(9); end
      end
      end_test;
    end
  endtask

  task t_pair(input [4:0] a, b, input integer P);   // 2nd strobe sampled P edges after 1st
    begin
      model_enc(a); raw_pulse(a);
      repeat (P-2) @(negedge clk);
      if (P >= LAT) model_enc(b);                    // else: dropped (DUT still busy)
      raw_pulse(b);
      repeat (LAT + 4) @(posedge clk); #1; chk_final;
    end
  endtask

  task t_strobe_spacing;
    integer k; integer ps [0:6];
    begin
      begin_test("R: strobe spacing (accepted iff P>=LAT)");
      ps[0]=2; ps[1]=3; ps[2]=5; ps[3]=LAT-1; ps[4]=LAT; ps[5]=LAT+1; ps[6]=20;
      for (k = 0; k < 7; k = k + 1) begin
        ctx = ps[k]; setc(2,1,0, 21,4,0); cable(1,3,4); fresh;
        t_pair(3, 11, ps[k]);
        enc(5); enc(25);                                  // not wedged afterwards
      end
      end_test;
    end
  endtask

  task t_strobe_in_config;
    begin
      begin_test("R: strobe during/after config load");
      ctx = 21; setc(2,1,0, 1,2,3); cable(1,0,1); cfg_stb_at = 21; cfg_stb_letter = 5;
      fresh; chk_final; enc(5);                           // strobe on byte 21 must be ignored
      ctx = 22; setc(2,1,0, 1,2,3); cable(1,0,1); cfg_stb_at = 22; cfg_stb_letter = 5;
      do_reset(2); model_load; send_cfg_n(23); model_enc(5);    // strobe on last byte IS accepted
      repeat (LAT) @(posedge clk); #1; chk_final;
      ctx = 0; setc(2,1,0, 1,2,3); cfg_stb_at = -2;       // strobe held high through reset+config
      do_reset(2); load_only; repeat (15) @(posedge clk);
      #1; chk_final;                                      // no edge -> no encryption
      ui_in = 8'h00; enc(4);
      end_test;
    end
  endtask

  task t_ena;
    begin
      begin_test("R: ena low / toggled");
      setc(2,1,0, 5,6,7); cable(1,0,1); fresh;
      // a) ena low for the whole strobe: ignored
      @(negedge clk) ena = 0; raw_pulse(3); repeat (LAT+3) @(posedge clk); #1; chk_final;
      @(negedge clk) ena = 1; enc(3);
      // b) ena low only on the go edge (N+1): ignored
      raw_pulse(4); ena = 0; @(negedge clk) ena = 1; repeat (LAT+3) @(posedge clk); #1; chk_final;
      // c) ena low only on the strobe-sample edge (N), high on N+1: accepted
      @(negedge clk) begin ui_in = {1'b1,2'b00,5'd9}; ena = 0; end
      @(negedge clk) begin ui_in = 8'h09; ena = 1; end
      model_enc(9); repeat (LAT+3) @(posedge clk); #1; chk_final;
      // d) ena dropped right after go, held low through completion: encryption must finish on time
      model_enc(10); raw_pulse(10); ena = 0; repeat (LAT) @(posedge clk); #1; chk_final;
      @(negedge clk) ena = 1;
      // e) ena low during config load: expected to still load (ena only gates strobe)
      ena = 0; setc(1,0,4, 8,9,10); cable(1,5,6); fresh; ena = 1; enc_n(8);
      // f) ena low for several strobes, then high
      ena = 0; raw_pulse(1); repeat (4) @(posedge clk); raw_pulse(2); repeat (LAT) @(posedge clk); #1; chk_final;
      ena = 1; enc_n(4);
      end_test;
    end
  endtask

  task t_unused_pins;
    begin
      begin_test("R: ui_in[6:5] and uio_in ignored after config");
      setc(2,1,0, 5,6,7); std_cables; fresh;
      junk_en = 1; enc_n(15); junk_en = 0;
      end_test;
    end
  endtask

  // ====================================================== BOUNDARY CONDITIONS
  task t_pos_range;
    integer v, f;
    begin
      begin_test("B: rotor positions 26..31 -> 0");
      for (v = 26; v <= 31; v = v + 1) for (f = 0; f < 3; f = f + 1) begin
        ctx = v*10 + f;                     // value*10 + field (0=pos1,1=pos2,2=pos3)
        setc(2,1,0, (f==0)?v:3, (f==1)?v:4, (f==2)?v:5);
        fresh; enc_n(6);
      end
      end_test;
    end
  endtask

  task t_bad_rotor;
    integer v, f;
    begin
      begin_test("B: rotor select 5..7 -> rotor I + error flag");
      for (v = 5; v <= 7; v = v + 1) for (f = 0; f < 3; f = f + 1) begin
        ctx = v*10 + f;                     // value*10 + slot(0=right)
        setc((f==0)?v:1, (f==1)?v:2, (f==2)?v:3, 4,5,6);
        fresh; enc_n(6);                    // chk_io requires uo_out[5]==1 throughout
        do_reset(1);                        // reset outputs check => error cleared
      end
      ctx = 777; setc(7,7,7, 1,2,3); fresh; enc_n(4);
      ctx = 0;   setc(4,4,4, 1,2,3); fresh; enc_n(4);       // all-valid: no error
      end_test;
    end
  endtask

  task t_bad_plug;
    integer v;
    begin
      begin_test("B: plugboard codes 26..31 / odd cables");
      for (v = 26; v <= 31; v = v + 1) begin
        ctx = v*10 + 1; setc(2,1,0, 3,4,5); cable(1,v,5); cable(2,7,8);  fresh; enc_all;  // A end bad
        ctx = v*10 + 2; setc(2,1,0, 3,4,5); cable(1,5,v); cable(2,7,8);  fresh; enc_all;  // B end bad
        ctx = v*10 + 3; setc(2,1,0, 3,4,5); cable(1,v,v); cable(2,7,8);  fresh; enc_all;  // both bad
      end
      ctx = 1; setc(2,1,0, 3,4,5); cable(1,8'hE1,8'hE2); fresh; enc_all;   // upper 3 bits ignored
      ctx = 2; setc(2,1,0, 3,4,5); cable(1,0,1); cable(2,0,2);   fresh; enc_all; // letter reused (non-involution; model = last-writer-wins)
      ctx = 3; setc(2,1,0, 3,4,5); cable(1,0,1); cable(2,1,2);   fresh; enc_all; // chained
      ctx = 4; setc(2,1,0, 3,4,5); cable(1,0,1); cable(2,0,1);   fresh; enc_all; // duplicate cable
      end_test;
    end
  endtask

  task t_bad_letter;
    integer v;
    begin
      begin_test("B: letter codes 26..31 echo, no step");
      setc(2,1,0, 3,7,11); cable(1,0,1); fresh;
      for (v = 26; v <= 31; v = v + 1) begin ctx = v; enc(v); enc(0); enc(v); enc(25); end
      ctx = 100; setc(2,1,0, 21,4,0); fresh;             // invalid letters at notch positions must not step
      enc(27); enc(27); exp_pos(21,4,0);
      ctx = 101;                                          // back-to-back (P=2) invalid then valid
      last_l = 5; model_enc(28); raw_pulse(28); model_enc(5); raw_pulse(5);
      repeat (LAT + 3) @(posedge clk); #1; chk_final;
      end_test;
    end
  endtask

  task t_cfg_extremes;
    integer i;
    begin
      begin_test("B: config bytes all 0xFF / all 0x00");
      ctx = 1; for (i = 0; i < 23; i = i + 1) cfg[i] = 8'hFF; fresh; enc_n(20);
      ctx = 2; for (i = 0; i < 23; i = i + 1) cfg[i] = 8'h00; fresh; enc_n(20);
      end_test;
    end
  endtask

  // ------------------------------------------------------------------ main
  initial begin
    $dumpfile("tb.vcd"); $dumpvars(0, tb);
    init_wiring;
    t_powerup;
    // --- Functionality
    t_kat; t_rotors; t_plug; t_stepping; t_recip; t_hold;
    // --- Response
    t_reset_len; t_reset_midconfig; t_reset_midenc;
    t_strobe_width; t_strobe_spacing; t_strobe_in_config;
    t_ena; t_unused_pins;
    // --- Boundary
    t_pos_range; t_bad_rotor; t_bad_plug; t_bad_letter; t_cfg_extremes;

    $display("==== %0d tests, %0d failed, %0d total errors ====", tests_run, fail_tests, errors);
    if (errors == 0) $display("ALL TESTS PASSED"); else $display("SOME TESTS FAILED");
    $finish;
  end

  initial begin #200_000_000; $display("[TIMEOUT] testbench hung"); $finish; end
endmodule