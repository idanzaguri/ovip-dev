`ifndef OVIP_AXI_STREAM_WAKEUP_RESET_TEST__SV
`define OVIP_AXI_STREAM_WAKEUP_RESET_TEST__SV

// AXI5-Stream agents with TWAKEUP. A beat waits for TREADY with TWAKEUP HIGH,
// and a reset comes with TVALID and TWAKEUP dropped with it, as an
// asynchronously reset transmitter does. The monitors must take the reset as
// the end of the beat, not as "TWAKEUP deasserted before TREADY". Which of
// the wake-up check and rst_monitor wakes first on that edge is the
// simulator's choice, so the test may pass without the monitor's reset guard.
// After the release a packet with TWAKEUP HIGH must arrive whole.
class ovip_axi_stream_wakeup_reset_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_wakeup_reset_test)

	function new(string name = "ovip_axi_stream_wakeup_reset_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.protocol_type = OVIP_AXI_STREAM_PROTOCOL_AXI5S;  tx_cfg.twakeup_en = 1;
		rx_cfg.protocol_type = OVIP_AXI_STREAM_PROTOCOL_AXI5S;  rx_cfg.twakeup_en = 1;
		rx_cfg.default_tready_pattern = '{cycles:'{6, 1}, loop:1};
	endfunction

	// a packet of n beats with TWAKEUP HIGH
	function ovip_axi_stream_trans wakeup_packet(string name, int n);
		ovip_axi_stream_trans tr = ovip_axi_stream_trans::type_id::create(name);
		tr.wakeup = 1;
		for(int ii = 0; ii < n; ii++) tr.data_beats.push_back(32'hC0DE_0000 | ii);
		return tr;
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		fork send_items('{wakeup_packet("cut", 3)}); join_none
		@(posedge tx_vif.aclk iff (tx_vif.tvalid === 1'b1 && tx_vif.twakeup === 1'b1 && tx_vif.tready === 1'b0));
		#200ps;
		`uvm_info("WAKEUP_RST_TEST", "=== reset under a waiting beat, TVALID and TWAKEUP dropped with it ===", UVM_LOW)
		disable fork;
		if(!uvm_hdl_force("tb.aresetn", 1'b0) || !uvm_hdl_force("tb.axis_if.tvalid", 1'b0) || !uvm_hdl_force("tb.axis_if.twakeup", 1'b0))
			`uvm_fatal("WAKEUP_RST_TEST", "uvm_hdl_force failed: adjust the HDL paths for your testbench")
		repeat(4) @(posedge tx_vif.aclk);
		if(!uvm_hdl_release("tb.axis_if.tvalid") || !uvm_hdl_release("tb.axis_if.twakeup"))
			`uvm_fatal("WAKEUP_RST_TEST", "uvm_hdl_release failed")
		tx_agent.master_sqr.stop_sequences();
		repeat(4) @(posedge tx_vif.aclk);
		if(!uvm_hdl_force("tb.aresetn", 1'b1))
			`uvm_fatal("WAKEUP_RST_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(4) @(posedge tx_vif.aclk);

		send_items('{wakeup_packet("after", 2)});
		repeat(10) @(posedge tx_vif.aclk);
		if(rx_log.q.size() != 1)
			`uvm_error("WAKEUP_RST_TEST", $sformatf("the receiver's monitor published %0d packets, 1 sent after the release", rx_log.q.size()))
		else if(rx_log.q[0].wakeup != 1 || rx_log.q[0].data_beats.size() != 2)
			`uvm_error("WAKEUP_RST_TEST", $sformatf("the packet after the release has %0d beats and wakeup=%0b, 2 beats with wakeup=1 sent", rx_log.q[0].data_beats.size(), rx_log.q[0].wakeup))
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_wakeup_reset_test

`endif
