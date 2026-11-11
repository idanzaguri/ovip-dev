`ifndef OVIP_AXI_STREAM_COMPARE_TEST__SV
`define OVIP_AXI_STREAM_COMPARE_TEST__SV

// ovip_axi_stream_trans::compare() and diff() with a per-beat queue that one
// side did not fill. The monitor fills keep_beats, strb_beats and user_beats
// only for a signal that is on the interface, and a sequence may fill a
// queue or leave it out.
//   1. On the bus: TKEEP and TSTRB absent, TUSER present, on both agents.
//      ovip_axi_stream_simple_packet_seq fills keep_beats and strb_beats and
//      no user_beats. The monitor's packets have it the other way round. The
//      scoreboard must match them.
//   2. Directly: a queue that is empty on one side is not compared, and a
//      queue that both sides filled still is.
class ovip_axi_stream_compare_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_compare_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_compare_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.tkeep_en = 0;  tx_cfg.tstrb_en = 0;  tx_cfg.tuser_en = 1;  tx_cfg.tuser_bits_per_byte = 1;
		rx_cfg.tkeep_en = 0;  rx_cfg.tstrb_en = 0;  rx_cfg.tuser_en = 1;  rx_cfg.tuser_bits_per_byte = 1;
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	// compare() of a and b gives `equal`, in both directions, and diff()
	// names a field exactly when they differ
	function void check_compare(string what, ovip_axi_stream_trans a, ovip_axi_stream_trans b, bit equal);
		if(a.compare(b) != equal || b.compare(a) != equal)
			`uvm_error("COMPARE_TEST", $sformatf("%s: compare() gives %0b and %0b, expected %0b", what, a.compare(b), b.compare(a), equal))
		if((a.diff(b) == "") != equal || (b.diff(a) == "") != equal)
			`uvm_error("COMPARE_TEST", $sformatf("%s: diff() gives \"%s\", expected %s", what, a.diff(b), equal ? "nothing" : "a field"))
	endfunction

	task main_phase(uvm_phase phase);
		ovip_axi_stream_simple_packet_seq seq = ovip_axi_stream_simple_packet_seq::type_id::create("seq");
		ovip_axi_stream_trans a = ovip_axi_stream_trans::type_id::create("a");
		ovip_axi_stream_trans b = ovip_axi_stream_trans::type_id::create("b");
		super.main_phase(phase);
		phase.raise_objection(this);

		// 1. on the bus
		seq.tdata_width = 4;
		seq.num_packets = 3;
		seq.lens        = '{2, 3, 1};
		seq.ids         = '{1, 2, 3};
		seq.sb_ref      = sb;
		seq.start(tx_agent.master_sqr);
		repeat(10) @(posedge tx_vif.aclk);
		if(sb.matched != 3)
			`uvm_error("COMPARE_TEST", $sformatf("the scoreboard matched %0d packets, 3 sent", sb.matched))

		// 2. directly
		a.data_beats = '{32'h1, 32'h2};
		b.data_beats = '{32'h1, 32'h2};
		check_compare("no queue on either side", a, b, 1);
		a.keep_beats = '{4'hF, 4'h3};
		check_compare("keep_beats on one side", a, b, 1);
		b.keep_beats = '{4'hF, 4'h3};
		check_compare("the same keep_beats", a, b, 1);
		b.keep_beats = '{4'hF, 4'h1};
		check_compare("other keep_beats", a, b, 0);
		b.keep_beats = a.keep_beats;
		a.strb_beats = '{4'hF, 4'h3};
		check_compare("strb_beats on one side", a, b, 1);
		b.strb_beats = '{4'hF, 4'h1};
		check_compare("other strb_beats", a, b, 0);
		b.strb_beats = a.strb_beats;
		b.user_beats = '{4'h5, 4'hA};
		check_compare("user_beats on one side", a, b, 1);
		a.user_beats = '{4'h5, 4'hB};
		check_compare("other user_beats", a, b, 0);
		a.user_beats = b.user_beats;
		check_compare("every queue the same", a, b, 1);
		b.data_beats = '{32'h1, 32'h3};
		check_compare("other data_beats", a, b, 0);

		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_compare_test

`endif
