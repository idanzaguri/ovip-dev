`ifndef OVIP_ACE_RAND_COMPARE_TEST__SV
`define OVIP_ACE_RAND_COMPARE_TEST__SV

// Randomization constraints (Tables D3-7, D3-8, D3-9) and object methods
// (do_copy / clone / compare / diff / transaction_name / convert2string) of
// ovip_ace_trans, plus active execution of cache-line transactions.
// Local Questa Altera Starter FPGA Edition has no svverification license for
// randomize() (vsim-7099), so randomize() calls run on Verilator locally and
// on VCS / Xcelium (OVIP_EDA_PLAYGROUND).

`ifndef MODEL_TECH
	`define OVIP_ACE_HAS_RANDOMIZE
`elsif OVIP_EDA_PLAYGROUND
	`define OVIP_ACE_HAS_RANDOMIZE
`endif

class ovip_ace_rand_seq extends ovip_ace_base_master_sequence;
	int num_items = 6;
	`uvm_object_utils(ovip_ace_rand_seq)

	function new(string name = "ovip_ace_rand_seq");
		super.new(name);
	endfunction

	virtual task body();
		for(int i = 0; i < num_items; i++)
		begin
			ovip_ace_trans tr = ovip_ace_trans::type_id::create($sformatf("rand_tr_%0d", i));
			ovip_axi_transaction_type_t want_type = i[0] ? OVIP_AXI_READ_TRANS : OVIP_AXI_WRITE_TRANS;
`ifdef OVIP_ACE_HAS_RANDOMIZE
			// Verilator evaluates data_beats.size() and strb_beats.size() before
			// solving, so pre-size both queues to len + 1 on writes.
			if(want_type == OVIP_AXI_WRITE_TRANS)
			begin
				repeat(8)
				begin
					tr.data_beats.push_back('0);
					tr.strb_beats.push_back('0);
				end
			end
			if(!tr.randomize() with {
				direction == OVIP_ACE_INITIATING;
				tr_type   == want_type;
				size      == OVIP_AXI_SIZE_8B;
				len       == 7;
				burst     == OVIP_AXI_BURST_INCR;
				(addr & 63) == 0;
				addr      < 32'h1000;
				id        < 8;
				awuser    == 0;
				wuser     == 0;
				aruser    == 0;
				!(snoop inside {4'b1110, 4'b1111}); // DVM uses 1 beat, cache-line uses 8
				(tr_type == OVIP_AXI_WRITE_TRANS) -> (snoop[2:0] != 3'b100); // Evict has no data in spec
				foreach(data_beats[b]) (data_beats[b] >> 64) == 0;
				foreach(strb_beats[b]) strb_beats[b] == 8'hFF;
				addr_phase_delay <= 2;
				bresp_delay      <= 2;
				delay_until_next_addr <= 2;
				delay_until_next_data <= 2;
				foreach(data_delay[b]) data_delay[b] <= 2;
			})
				`uvm_fatal("ACE_RAND", "constrained randomize() failed")
`else
			tr.direction = OVIP_ACE_INITIATING;
			tr.tr_type   = want_type;
			tr.size      = OVIP_AXI_SIZE_8B;
			tr.len       = 7;
			tr.burst     = OVIP_AXI_BURST_INCR;
			tr.addr      = ($urandom_range(15, 0)) * 'h40;
			tr.id        = i[2:0];
			tr.domain    = OVIP_ACE_DOMAIN_INNER_SHAREABLE;
			tr.snoop     = (tr.tr_type == OVIP_AXI_READ_TRANS)
				? OVIP_ACE_ARSNOOP_READ_SHARED
				: {1'b0, OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE};
			if(tr.tr_type == OVIP_AXI_WRITE_TRANS)
			begin
				for(int b = 0; b < 8; b++)
				begin
					tr.data_beats.push_back(ovip_axi_data_t'($urandom));
					tr.strb_beats.push_back(8'hFF);
				end
			end
`endif
			send(tr);
		end
		wait_for_responses();
	endtask
endclass : ovip_ace_rand_seq


class ovip_ace_rand_compare_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_rand_compare_test)

	function new(string name = "ovip_ace_rand_compare_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.supports_write_evict = 1;
		slave_cfg.supports_write_evict  = 1;
	endfunction

	function void check_random_constraints();
`ifdef OVIP_ACE_HAS_RANDOMIZE
		ovip_ace_trans tr = ovip_ace_trans::type_id::create("tr");

		// Unconstrained-snoop random draws across reads and writes
		for(int i = 0; i < 24; i++)
		begin
			ovip_ace_arsnoop_t ars;
			ovip_ace_awsnoop_t aws;
			expect_ok(tr.randomize() with { len <= 3; }, "bare bounded randomize() must succeed");
			expect_ok(tr.direction == OVIP_ACE_INITIATING, "c_direction_default keeps INITIATING");
			expect_ok(tr.bar == OVIP_ACE_BAR_NORMAL_RESPECT, "c_no_barriers keeps 2'b00");
			if(tr.tr_type == OVIP_AXI_READ_TRANS)
			begin
				expect_ok($cast(ars, tr.snoop), $sformatf("randomized ARSNOOP 0b%4b must be legal", tr.snoop));
				if(tr.snoop inside {4'b0001, 4'b0010, 4'b0011, 4'b0111, 4'b1011, 4'b1100, 4'b1110, 4'b1111})
					expect_ok(tr.domain inside {OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_DOMAIN_OUTER_SHAREABLE},
						"coherent/DVM read domain must be ISH/OSH");
				if(tr.snoop inside {4'b1000, 4'b1001, 4'b1101})
					expect_ok(tr.domain != OVIP_ACE_DOMAIN_SYSTEM, "cache maintenance read domain != SYSTEM");
			end
			else
			begin
				expect_ok(tr.snoop[3] == 0 && $cast(aws, tr.snoop[2:0]),
					$sformatf("randomized AWSNOOP 0b%4b must be legal", tr.snoop));
				if(tr.snoop[2:0] == 3'b101) expect_ok(tr.awunique == 1, "WriteEvict must set awunique=1");
				if(tr.snoop[2:0] == 3'b010) expect_ok(tr.awunique == 0, "WriteClean must set awunique=0");
			end
		end

		// Targeted positive draws for each constrained transaction class.
		// Pin burst == INCR alongside len == 0 (ovip_axi_trans solves burst
		// before len), and pre-size data_beats / strb_beats for Verilator.
		tr.data_beats.delete();
		tr.strb_beats.delete();
		expect_ok(tr.randomize() with { tr_type == OVIP_AXI_READ_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == OVIP_ACE_ARSNOOP_READ_SHARED; len == 0; } &&
		          (tr.domain inside {OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_DOMAIN_OUTER_SHAREABLE}),
			"pinned ReadShared must solve to ISH/OSH");
		expect_ok(tr.randomize() with { tr_type == OVIP_AXI_READ_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == OVIP_ACE_ARSNOOP_CLEAN_INVALID; len == 0; } &&
		          (tr.domain != OVIP_ACE_DOMAIN_SYSTEM),
			"pinned CleanInvalid must solve away from SYSTEM");

		tr.data_beats = '{'0};
		tr.strb_beats = '{'0};
		expect_ok(tr.randomize() with { tr_type == OVIP_AXI_WRITE_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == {1'b0, OVIP_ACE_AWSNOOP_WRITE_EVICT}; len == 0; } &&
		          tr.awunique == 1 && tr.domain != OVIP_ACE_DOMAIN_SYSTEM,
			"pinned WriteEvict must solve awunique=1 and domain != SYSTEM");
		expect_ok(tr.randomize() with { tr_type == OVIP_AXI_WRITE_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == {1'b0, OVIP_ACE_AWSNOOP_WRITE_CLEAN}; len == 0; } &&
		          tr.awunique == 0 && tr.domain != OVIP_ACE_DOMAIN_SYSTEM,
			"pinned WriteClean must solve awunique=0 and domain != SYSTEM");

		tr.snoop_data_beats.delete();
		repeat(8) tr.snoop_data_beats.push_back('0);
		expect_ok(tr.randomize() with { direction == OVIP_ACE_SNOOP; tr_type == OVIP_AXI_WRITE_TRANS; burst == OVIP_AXI_BURST_INCR; len == 0; },
			"randomize() with direction == OVIP_ACE_SNOOP must succeed");
		expect_ok(tr.direction == OVIP_ACE_SNOOP, "snoop direction override works");

`ifdef VERILATOR
		// Unsatisfiable inline constraints emit tool-level Error-[CNST-CIF] on
		// VCS and *W,SVRNDF on Xcelium; run them on Verilator, which returns 0
		// quietly.
		tr.data_beats.delete();
		tr.strb_beats.delete();
		expect_ok(!tr.randomize() with { tr_type == OVIP_AXI_READ_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == 4'b0100; len == 0; },
			"reserved ARSNOOP 0100 must fail randomize()");
		expect_ok(!tr.randomize() with { tr_type == OVIP_AXI_READ_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == OVIP_ACE_ARSNOOP_READ_SHARED; domain == OVIP_ACE_DOMAIN_NON_SHAREABLE; len == 0; },
			"ReadShared + NON_SHAREABLE must fail randomize()");
		expect_ok(!tr.randomize() with { tr_type == OVIP_AXI_READ_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == OVIP_ACE_ARSNOOP_CLEAN_INVALID; domain == OVIP_ACE_DOMAIN_SYSTEM; len == 0; },
			"CleanInvalid + SYSTEM must fail randomize()");
		tr.data_beats = '{'0};
		tr.strb_beats = '{'0};
		expect_ok(!tr.randomize() with { tr_type == OVIP_AXI_WRITE_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == {1'b0, OVIP_ACE_AWSNOOP_WRITE_EVICT}; awunique == 0; len == 0; },
			"WriteEvict + awunique=0 must fail randomize()");
		expect_ok(!tr.randomize() with { tr_type == OVIP_AXI_WRITE_TRANS; burst == OVIP_AXI_BURST_INCR; snoop == {1'b0, OVIP_ACE_AWSNOOP_WRITE_CLEAN}; awunique == 1; len == 0; },
			"WriteClean + awunique=1 must fail randomize()");
`endif
`endif
	endfunction : check_random_constraints

	function void check_copy_compare_diff();
		ovip_ace_trans a = ovip_ace_trans::type_id::create("a");
		ovip_ace_trans b;
		ovip_axi_trans axi = ovip_axi_trans::type_id::create("axi");
		uvm_comparer   no_type_cmp = new;
		no_type_cmp.check_type = 0;

		a.tr_type    = OVIP_AXI_READ_TRANS;
		a.direction  = OVIP_ACE_INITIATING;
		a.addr       = 'h40;
		a.len        = 0;
		a.size       = OVIP_AXI_SIZE_8B;
		a.burst      = OVIP_AXI_BURST_INCR;
		a.domain     = OVIP_ACE_DOMAIN_INNER_SHAREABLE;
		a.snoop      = OVIP_ACE_ARSNOOP_READ_SHARED;
		a.is_shared  = 1;
		a.pass_dirty = 1;
		a.data_beats = '{ovip_axi_data_t'(64'hABCD)};

		expect_ok($cast(b, a.clone()) && a.compare(b) && a.diff(b) == "",
			"cloned initiating read must compare equal with empty diff");
		b.pass_dirty = 0;
		expect_ok(!a.compare(b) && uvm_re_match("pass_dirty", a.diff(b)) == 0,
			"pass_dirty mismatch must fail compare() and show in diff()");

		// Order and check_type behavior with base ovip_axi_trans
		axi.copy(a);
		expect_ok(!axi.compare(a) && !a.compare(axi),
			"default check_type=1 rejects mismatched dynamic types in both orders");
		expect_ok(axi.compare(a, no_type_cmp) && !a.compare(axi, no_type_cmp),
			"with check_type=0, axi.compare(ace) is 1 while ace.compare(axi) is 0");
		expect_ok(uvm_re_match("actual is not an ovip_ace_trans", a.diff(axi)) == 0,
			"ace.diff(axi) must report type mismatch");

		// Write compare & diff
		a.tr_type    = OVIP_AXI_WRITE_TRANS;
		a.snoop      = {1'b0, OVIP_ACE_AWSNOOP_WRITE_EVICT};
		a.awunique   = 1;
		a.strb_beats = '{8'hFF};
		expect_ok($cast(b, a.clone()) && a.compare(b) && a.diff(b) == "",
			"cloned initiating write must compare equal with empty diff");
		b.awunique = 0;
		expect_ok(!a.compare(b) && uvm_re_match("awunique", a.diff(b)) == 0,
			"awunique mismatch must fail compare() and show in diff()");

		// Snoop compare & diff
		a.direction        = OVIP_ACE_SNOOP;
		a.snoop_addr       = 'h100;
		a.acsnoop_code     = OVIP_ACE_ACSNOOP_READ_UNIQUE;
		a.acprot           = 3'b010;
		a.snoop_resp       = '{was_unique:1, is_shared:0, pass_dirty:1, error:0, data_transfer:1};
		a.snoop_data_beats = '{ovip_ace_cddata_t'(64'h11), ovip_ace_cddata_t'(64'h22)};
		expect_ok($cast(b, a.clone()) && a.compare(b) && a.diff(b) == "",
			"cloned snoop must compare equal with empty diff");
		b.snoop_addr = 'h140;
		expect_ok(!a.compare(b) && uvm_re_match("snoop_addr", a.diff(b)) == 0,
			"snoop_addr mismatch must fail compare() and show in diff()");
	endfunction : check_copy_compare_diff

	task main_phase(uvm_phase phase);
		ovip_ace_rand_seq seq = ovip_ace_rand_seq::type_id::create("seq");
		super.main_phase(phase);
		phase.raise_objection(this);

		check_random_constraints();
		check_copy_compare_diff();

		seq.start(master_agent.sqr);
		repeat(5) @(master_vif.monitor_cb);
		expect_ok(master_log.q.size() == seq.num_items,
			$sformatf("all %0d ACE transactions must complete cleanly", seq.num_items));

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_rand_compare_test

`undef OVIP_ACE_HAS_RANDOMIZE

`endif
