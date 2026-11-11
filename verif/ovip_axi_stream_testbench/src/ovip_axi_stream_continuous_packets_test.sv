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
//   3. A null byte in a transfer with TLAST LOW: AXIS_MON/NULL_BYTE.
//   4. A null byte below a data byte in a transfer with TLAST HIGH:
//      AXIS_MON/NULL_BYTE.
//   5. Null bytes above all the data bytes of a transfer with TLAST HIGH,
//      and a last transfer of null bytes only: no error.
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

	// the expected packet of a stream whose beats have these TKEEP values
	function void expect_packet(ovip_axi_stream_id_t tid, ovip_axi_stream_data_t beats[$], ovip_axi_stream_keep_t keeps[$]);
		ovip_axi_stream_trans exp = wire_packet(tid, 0, beats);
		exp.keep_beats = keeps;
		sb.exp_ap.write(exp);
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

		// 3. byte 3 is a null byte and TLAST is LOW: seen by both monitors
		repeat(2) custom_report_server.expected_errors.push_back("AXIS_MON/NULL_BYTE.*TKEEP=0x7 with TLAST LOW");
		expect_packet(3, '{32'h31, 32'h32}, '{4'b0111, 4'b1111});
		wire_transfer(3, 0, 32'h31, 0, 4'b0111);
		wire_transfer(3, 0, 32'h32, 1, 4'b1111);

		// 4. byte 2 is a null byte below the data byte 3, and TLAST is HIGH
		repeat(2) custom_report_server.expected_errors.push_back("AXIS_MON/NULL_BYTE.*TKEEP=0xb with TLAST HIGH");
		expect_packet(4, '{32'h41}, '{4'b1011});
		wire_transfer(4, 0, 32'h41, 1, 4'b1011);

		// 5. null bytes above the data bytes of the last transfer, and a last
		//    transfer with no data byte
		expect_packet(5, '{32'h51, 32'h52}, '{4'b1111, 4'b0011});
		expect_packet(6, '{32'h61}, '{4'b0000});
		wire_transfer(5, 0, 32'h51, 0, 4'b1111);
		wire_transfer(5, 0, 32'h52, 1, 4'b0011);
		wire_transfer(6, 0, 32'h61, 1, 4'b0000);

		repeat(10) @(tx_vif.master_cb);
		if(sb.matched != 8)
			`uvm_error("CONT_PKT_TEST", $sformatf("the scoreboard matched %0d packets, 8 sent", sb.matched))
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_continuous_packets_test

`endif
