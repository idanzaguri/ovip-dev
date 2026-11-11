`ifndef OVIP_AXI_STREAM_CONTINUOUS_PACKETS_TEST__SV
`define OVIP_AXI_STREAM_CONTINUOUS_PACKETS_TEST__SV

// cfg.continuous_packets = 1 on both agents (spec section 3.3). The
// transmitter agent is passive and the test drives the transfers.
//   1. Two packets, one after the other: no error.
//   2. Two packets interleaved, TID 1, TID 2, TID 1 with TLAST, TID 2 with
//      TLAST: each monitor reports AXIS_MON/PKT_SCOPE at the second and the
//      third transfer, where TID changes after a transfer with TLAST LOW. The
//      fourth transfer follows a transfer with TLAST HIGH. The packets are
//      still collected per stream.
class ovip_axi_stream_continuous_packets_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_continuous_packets_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_continuous_packets_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		// the profile has no TSTRB
		tx_cfg.continuous_packets = 1;  tx_cfg.tstrb_en = 0;
		rx_cfg.continuous_packets = 1;  rx_cfg.tstrb_en = 0;
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		custom_report_server.in_order = 0;
		repeat(3) @(tx_vif.master_cb);   // TVALID stays LOW over the exit from reset

		// 1. continuous packets
		sb.exp_ap.write(wire_packet(1, 0, '{32'h11, 32'h12}));
		sb.exp_ap.write(wire_packet(2, 0, '{32'h21, 32'h22}));
		wire_transfer(1, 0, 32'h11, 0);
		wire_transfer(1, 0, 32'h12, 1);
		wire_transfer(2, 0, 32'h21, 0);
		wire_transfer(2, 0, 32'h22, 1);

		// 2. interleaved packets: two transfers in error, seen by both monitors
		repeat(4) custom_report_server.expected_errors.push_back("AXIS_MON/PKT_SCOPE.*TID changed while TLAST was LOW");
		sb.exp_ap.write(wire_packet(1, 0, '{32'h13, 32'h14}));
		sb.exp_ap.write(wire_packet(2, 0, '{32'h23, 32'h24}));
		wire_transfer(1, 0, 32'h13, 0);
		wire_transfer(2, 0, 32'h23, 0);
		wire_transfer(1, 0, 32'h14, 1);
		wire_transfer(2, 0, 32'h24, 1);

		repeat(10) @(tx_vif.master_cb);
		if(sb.matched != 4)
			`uvm_error("CONT_PKT_TEST", $sformatf("the scoreboard matched %0d packets, 4 sent", sb.matched))
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_continuous_packets_test

`endif
