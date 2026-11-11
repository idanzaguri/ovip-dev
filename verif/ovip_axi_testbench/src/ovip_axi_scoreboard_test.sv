`ifndef OVIP_AXI_SCOREBOARD_TEST__SV
`define OVIP_AXI_SCOREBOARD_TEST__SV

// ovip_axi_scoreboard on the two monitors of the testbench, once in each
// role. Both monitors publish a transaction when it completes, in the same
// time step, and which of the two is first is the simulator's choice. So the
// scoreboard must pair an expected item with its actual one in either
// arrival order:
//   sb_master_exp  expected from the master's monitor, actual from the slave's
//   sb_slave_exp   expected from the slave's monitor, actual from the master's
// The traffic is writes and reads with their own IDs (the simple burst
// sequences) and byte streams of several bursts under one ID. At the end
// both scoreboards have matched every transaction and nothing is left.
//
// A third scoreboard, sb_by_hand, gets items from the test: a pair in each
// arrival order (two matches), a pair that differs in its data (a mismatch),
// an expected item alone (AXI_SB/ORPHAN at check_phase) and an actual item
// alone (AXI_SB/UNEXPECTED at check_phase).

class ovip_axi_scoreboard_test extends ovip_axi_base_test;

	ovip_axi_scoreboard sb_master_exp;
	ovip_axi_scoreboard sb_slave_exp;
	ovip_axi_scoreboard sb_by_hand;
	int num_trans = 0;   // the transactions the test sent
	int checks = 0;

	`uvm_component_utils(ovip_axi_scoreboard_test)

	function new(string name = "ovip_axi_scoreboard_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI4;
		// the slave answers out of order, so the transactions of different IDs
		// complete in another order than they started
		slave_cfg.wr_resp_out_of_order_depth = 4;
		slave_cfg.rd_out_of_order_depth      = 4;
		master_cfg.wr_resp_out_of_order_depth = 4;
		master_cfg.rd_out_of_order_depth      = 4;
		sb_master_exp = ovip_axi_scoreboard::type_id::create("sb_master_exp", this);
		sb_slave_exp  = ovip_axi_scoreboard::type_id::create("sb_slave_exp", this);
		sb_by_hand    = ovip_axi_scoreboard::type_id::create("sb_by_hand", this);
	endfunction : build_phase

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		master_agent.mon.analysis_port.connect(sb_master_exp.exp_ap);
		slave_agent.mon.analysis_port.connect(sb_master_exp.act_ap);
		slave_agent.mon.analysis_port.connect(sb_slave_exp.exp_ap);
		master_agent.mon.analysis_port.connect(sb_slave_exp.act_ap);
	endfunction : connect_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("SB_TEST", what)
	endfunction : expect_ok

	task traffic();
		ovip_axi_simple_wr_bursts_seq wr = ovip_axi_simple_wr_bursts_seq::type_id::create("wr");
		ovip_axi_simple_rd_bursts_seq rd = ovip_axi_simple_rd_bursts_seq::type_id::create("rd");
		ovip_axi_bytestream_sequence  bs_wr = ovip_axi_bytestream_sequence::type_id::create("bs_wr");
		ovip_axi_bytestream_sequence  bs_rd = ovip_axi_bytestream_sequence::type_id::create("bs_rd");

		wr.num_trans = 12;
		rd.num_trans = 12;
		for(int ii = 0; ii < 12; ii++)
		begin
			wr.addr.push_back('h1000 + ii * 'h40);
			rd.addr.push_back('h1000 + ii * 'h40);
		end
		wr.max_burst_len = 3;
		rd.max_burst_len = 3;
		wr.start(master_agent.sqr);
		rd.start(master_agent.sqr);
		num_trans += 24;

		repeat(300) bs_wr.data.push_back($urandom);
		bs_wr.addr = 'h4003;
		bs_wr.max_len = 3;
		bs_wr.id = 5;
		bs_wr.start(master_agent.sqr);
		bs_rd.tr_type = OVIP_AXI_READ_TRANS;
		bs_rd.addr = 'h4003;
		bs_rd.max_len = 3;
		bs_rd.id = 5;
		bs_rd.read_size = 300;
		bs_rd.start(master_agent.sqr);
		num_trans += bs_wr.trans.size() + bs_rd.trans.size();
	endtask : traffic

	function ovip_axi_trans new_item(string name, ovip_axi_transaction_type_t tr_type, int id, int data);
		ovip_axi_trans tr = ovip_axi_trans::type_id::create(name);
		tr.tr_type = tr_type;
		tr.id      = id;
		tr.addr    = 'h100;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.data_beats.push_back(data);
		if(tr_type == OVIP_AXI_WRITE_TRANS) tr.strb_beats.push_back('hff);
		return tr;
	endfunction : new_item

	function void by_hand();
		custom_report_server.in_order = 0;
		// expected first, then actual
		sb_by_hand.write_exp(new_item("e0", OVIP_AXI_WRITE_TRANS, 1, 'h11));
		sb_by_hand.write_act(new_item("a0", OVIP_AXI_WRITE_TRANS, 1, 'h11));
		// actual first, then expected
		sb_by_hand.write_act(new_item("a1", OVIP_AXI_READ_TRANS, 1, 'h22));
		sb_by_hand.write_exp(new_item("e1", OVIP_AXI_READ_TRANS, 1, 'h22));
		expect_ok(sb_by_hand.matched == 2 && sb_by_hand.mismatches == 0,
			$sformatf("by hand: two equal pairs give matched=%0d mismatches=%0d", sb_by_hand.matched, sb_by_hand.mismatches));
		// actual first, then an expected item with other data
		custom_report_server.expected_errors.push_back("AXI_SB/MISMATCH.*trans mismatch");
		sb_by_hand.write_act(new_item("a2", OVIP_AXI_WRITE_TRANS, 2, 'h33));
		sb_by_hand.write_exp(new_item("e2", OVIP_AXI_WRITE_TRANS, 2, 'h34));
		expect_ok(sb_by_hand.matched == 2 && sb_by_hand.mismatches == 1,
			$sformatf("by hand: a pair with other data gives matched=%0d mismatches=%0d", sb_by_hand.matched, sb_by_hand.mismatches));
		// an expected item alone and an actual item alone: reported at check_phase
		custom_report_server.expected_errors.push_back("AXI_SB/ORPHAN.*expected RD never arrived");
		custom_report_server.expected_errors.push_back("AXI_SB/UNEXPECTED.*WR id=4 arrived with no expected match");
		sb_by_hand.write_exp(new_item("e3", OVIP_AXI_READ_TRANS, 3, 'h44));
		sb_by_hand.write_act(new_item("a4", OVIP_AXI_WRITE_TRANS, 4, 'h55));
	endfunction : by_hand

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		traffic();
		#100ns;
		expect_ok(sb_master_exp.matched == num_trans && sb_master_exp.mismatches == 0,
			$sformatf("expected from the master's monitor: matched=%0d mismatches=%0d of %0d transactions", sb_master_exp.matched, sb_master_exp.mismatches, num_trans));
		expect_ok(sb_slave_exp.matched == num_trans && sb_slave_exp.mismatches == 0,
			$sformatf("expected from the slave's monitor: matched=%0d mismatches=%0d of %0d transactions", sb_slave_exp.matched, sb_slave_exp.mismatches, num_trans));
		by_hand();

		phase.drop_objection(this);
	endtask : main_phase

	// After check_phase: nothing is left in the two scoreboards on the
	// monitors, and one item on each side of the one fed by hand
	function void report_phase(uvm_phase phase);
		super.report_phase(phase);
		expect_ok(sb_master_exp.unexpected == 0 && sb_master_exp.orphans == 0,
			$sformatf("expected from the master's monitor: unexpected=%0d orphans=%0d", sb_master_exp.unexpected, sb_master_exp.orphans));
		expect_ok(sb_slave_exp.unexpected == 0 && sb_slave_exp.orphans == 0,
			$sformatf("expected from the slave's monitor: unexpected=%0d orphans=%0d", sb_slave_exp.unexpected, sb_slave_exp.orphans));
		expect_ok(sb_by_hand.unexpected == 1 && sb_by_hand.orphans == 1,
			$sformatf("by hand: unexpected=%0d orphans=%0d", sb_by_hand.unexpected, sb_by_hand.orphans));
		`uvm_info("SB_TEST", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
	endfunction : report_phase

endclass : ovip_axi_scoreboard_test

`endif
