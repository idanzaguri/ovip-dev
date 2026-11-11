`ifndef OVIP_AXI_STREAM_NO_TREADY_TEST__SV
`define OVIP_AXI_STREAM_NO_TREADY_TEST__SV

// TREADY absent on both agents (tready_en = 0, spec section 3.1.1). Nothing
// drives the wire: the receiver driver must leave it alone. The transmitter
// and both monitors take TREADY as HIGH, so the packets go out one beat per
// cycle, both monitors publish them and the scoreboard matches them.
class ovip_axi_stream_no_tready_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_no_tready_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_no_tready_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.tready_en = 0;
		rx_cfg.tready_en = 0;
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	task main_phase(uvm_phase phase);
		ovip_axi_stream_simple_packet_seq seq = ovip_axi_stream_simple_packet_seq::type_id::create("seq");
		bit done;
		bit tready_driven;
		super.main_phase(phase);
		phase.raise_objection(this);

		seq.tdata_width = 4;
		seq.num_packets = 3;
		seq.lens        = '{2, 5, 1};
		seq.ids         = '{1, 2, 3};
		seq.sb_ref      = sb;
		fork
			begin
				seq.start(tx_agent.master_sqr);
				done = 1;
			end
			forever
			begin
				@(posedge tx_vif.aclk);
`ifndef VERILATOR
				if(tx_vif.tready !== 1'bz) tready_driven = 1;
`else
				// 2-state: an undriven wire reads 0
				if(tx_vif.tready === 1'b1) tready_driven = 1;
`endif
			end
		join_none
		repeat(100) @(posedge tx_vif.aclk);

		if(!done)
			`uvm_error("NO_TREADY_TEST", "the sequence did not end in 100 cycles: the transmitter waits for TREADY")
		if(tready_driven)
			`uvm_error("NO_TREADY_TEST", "the receiver drove TREADY with tready_en = 0")
		if(tx_log.q.size() != 3 || rx_log.q.size() != 3)
			`uvm_error("NO_TREADY_TEST", $sformatf("the transmitter's monitor published %0d packets and the receiver's %0d, 3 sent", tx_log.q.size(), rx_log.q.size()))
		if(sb.matched != 3)
			`uvm_error("NO_TREADY_TEST", $sformatf("the scoreboard matched %0d packets, 3 sent", sb.matched))
		disable fork;
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_no_tready_test

`endif
