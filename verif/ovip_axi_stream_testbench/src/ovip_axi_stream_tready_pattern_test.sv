`ifndef OVIP_AXI_STREAM_TREADY_PATTERN_TEST__SV
`define OVIP_AXI_STREAM_TREADY_PATTERN_TEST__SV

// TREADY patterns given with put_tready_pattern.
//   Patterns whose counts sum to 0, '{0, 0} with loop and '{0}: the driver
//   reports AXIS_DRV/TREADY_PATTERN, plays always ready, and the packets
//   sent after it arrive.
class ovip_axi_stream_tready_pattern_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_tready_pattern_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_tready_pattern_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	// TREADY held HIGH, as a one-shot pattern, for a few cycles
	task hold_ready();
		rx_agent.slave_drv.put_tready_pattern('{0, 1}, 0);
		repeat(4) @(tx_vif.master_cb);
	endtask

	task main_phase(uvm_phase phase);
		ovip_axi_stream_simple_packet_seq seq     = ovip_axi_stream_simple_packet_seq::type_id::create("seq");
		ovip_axi_stream_id_catcher        catcher = new("catcher", "AXIS_DRV/TREADY_PATTERN");
		super.main_phase(phase);
		phase.raise_objection(this);

		// patterns with no cycle at all
		hold_ready();
		uvm_report_cb::add(null, catcher);
		rx_agent.slave_drv.put_tready_pattern('{0, 0}, 1);
		repeat(4) @(tx_vif.master_cb);
		if(catcher.caught != 1)
			`uvm_error("TREADY_PAT_TEST", $sformatf("'{0, 0} with loop gave %0d AXIS_DRV/TREADY_PATTERN warnings, 1 expected", catcher.caught))
		rx_agent.slave_drv.put_tready_pattern('{0}, 0);
		repeat(4) @(tx_vif.master_cb);
		if(catcher.caught != 2)
			`uvm_error("TREADY_PAT_TEST", $sformatf("'{0, 0} with loop and '{0} gave %0d AXIS_DRV/TREADY_PATTERN warnings, 2 expected", catcher.caught))
		uvm_report_cb::delete(null, catcher);
		if(tx_vif.tready !== 1'b1)
			`uvm_error("TREADY_PAT_TEST", "TREADY is not HIGH after a pattern whose counts sum to 0")

		seq.tdata_width = 4;
		seq.num_packets = 2;
		seq.lens        = '{2, 3};
		seq.ids         = '{1, 2};
		seq.sb_ref      = sb;
		seq.start(tx_agent.master_sqr);
		repeat(4) @(posedge tx_vif.aclk);
		if(sb.matched != 2)
			`uvm_error("TREADY_PAT_TEST", $sformatf("the scoreboard matched %0d packets, 2 sent", sb.matched))

		// Pre-reset patterns waiting in tready_pattern_mb are flushed on reset
		// so the receiver returns to cfg.default_tready_pattern (always HIGH).
		@(rx_vif.slave_cb);
		rx_agent.slave_drv.put_tready_pattern('{10, 1}, 0);
		rx_agent.slave_drv.put_tready_pattern('{10, 1}, 0);
		if(!uvm_hdl_force("tb.aresetn", 1'b0))
			`uvm_fatal("TREADY_PAT_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(3) @(rx_vif.slave_cb);
		if(!uvm_hdl_force("tb.aresetn", 1'b1))
			`uvm_fatal("TREADY_PAT_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(2) @(rx_vif.slave_cb);
		if(rx_vif.monitor_cb.tready !== 1'b1)
			`uvm_error("TREADY_PAT_TEST", "a pre-reset pattern survived reset instead of returning to default_tready_pattern")

		// A pattern given with put_tready_pattern during reset is played after
		// the release (README Reset section).
		if(!uvm_hdl_force("tb.aresetn", 1'b0))
			`uvm_fatal("TREADY_PAT_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(2) @(rx_vif.slave_cb);
		rx_agent.slave_drv.put_tready_pattern('{4, 1}, 0);
		@(rx_vif.slave_cb);
		if(!uvm_hdl_force("tb.aresetn", 1'b1))
			`uvm_fatal("TREADY_PAT_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(2) @(rx_vif.slave_cb);
		if(rx_vif.monitor_cb.tready !== 1'b0)
			`uvm_error("TREADY_PAT_TEST", "a pattern given during reset did not hold TREADY LOW after release")
		repeat(4) @(rx_vif.slave_cb);
		if(rx_vif.monitor_cb.tready !== 1'b1)
			`uvm_error("TREADY_PAT_TEST", "the pattern given during reset did not reach its HIGH phase")

		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_tready_pattern_test

`endif
