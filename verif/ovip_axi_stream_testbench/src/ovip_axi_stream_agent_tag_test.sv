`ifndef OVIP_AXI_STREAM_AGENT_TAG_TEST__SV
`define OVIP_AXI_STREAM_AGENT_TAG_TEST__SV

// cfg.agent_tag is the prefix of the message ID of every monitor report of an
// agent. The agents here have the tags "tx" and "rx". The transmitter agent
// is passive and the test drives the wires.
//   1. A byte with the reserved TKEEP=0 TSTRB=1 combination:
//      tx/AXIS_MON/BYTE_QUAL and rx/AXIS_MON/BYTE_QUAL.
//   2. X on TLAST while TVALID is HIGH: tx/AXIS_MON/XZ_CHECK and
//      rx/AXIS_MON/XZ_CHECK. It needs X on a wire, so Verilator leaves it
//      out.
class ovip_axi_stream_agent_tag_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_agent_tag_test)

	function new(string name = "ovip_axi_stream_agent_tag_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.agent_tag = "tx";
		rx_cfg.agent_tag = "rx";
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		custom_report_server.in_order = 0;
		repeat(3) @(tx_vif.master_cb);   // TVALID stays LOW over the exit from reset

		// 1. byte 1 is reserved
		custom_report_server.expected_errors.push_back("tx/AXIS_MON/BYTE_QUAL");
		custom_report_server.expected_errors.push_back("rx/AXIS_MON/BYTE_QUAL");
		wire_transfer(0, 0, 32'h0000_BEEF, 1, 4'b0001, 4'b0011);
		repeat(2) @(tx_vif.master_cb);

`ifndef VERILATOR
		// 2. one transfer with TLAST X, then a transfer that ends the packet
		custom_report_server.expected_errors.push_back("tx/AXIS_MON/XZ_CHECK.*Signal tlast");
		custom_report_server.expected_errors.push_back("rx/AXIS_MON/XZ_CHECK.*Signal tlast");
		tx_vif.master_cb.tvalid <= 1'b1;
		tx_vif.master_cb.tkeep  <= 4'hF;
		tx_vif.master_cb.tstrb  <= 4'hF;
		tx_vif.master_cb.tlast  <= 1'bx;
		@(tx_vif.master_cb);
		wire_idle();
		wire_transfer(0, 0, 32'h0000_0002, 1);
`endif

		repeat(4) @(tx_vif.master_cb);
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_agent_tag_test

`endif
