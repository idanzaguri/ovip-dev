`ifndef OVIP_AXI_STREAM_INTERLEAVE_TEST__SV
`define OVIP_AXI_STREAM_INTERLEAVE_TEST__SV

// Streams interleaved transfer by transfer (spec sections 2.7 and 4.1). A
// stream is a TID and TDEST pair, and the monitor must collect one packet per
// stream with no error:
//   1. TID 1, TID 2, TID 1 with TLAST, TID 2 with TLAST: two packets,
//      {beat 1, beat 3} and {beat 2, beat 4}.
//   2. The same with one TID and two TDEST values.
//   3. A packet of TID 5 that stays open across two whole packets of TID 6,
//      and a second packet of TID 5 after its TLAST.
//   4. A reset while a packet of TID 1 and a packet of TID 2 are open. Both
//      are dropped: the packets of the same streams after the release hold
//      only the beats sent after it.
// The master driver sends one item as one packet, so it cannot interleave.
// The transmitter agent is passive and the test drives the transfers.
class ovip_axi_stream_interleave_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_interleave_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_interleave_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		repeat(3) @(tx_vif.master_cb);   // TVALID stays LOW over the exit from reset

		// 1. two TID values
		sb.exp_ap.write(wire_packet(1, 0, '{32'h11, 32'h12}));
		sb.exp_ap.write(wire_packet(2, 0, '{32'h21, 32'h22}));
		wire_transfer(1, 0, 32'h11, 0);
		wire_transfer(2, 0, 32'h21, 0);
		wire_transfer(1, 0, 32'h12, 1);
		wire_transfer(2, 0, 32'h22, 1);

		// 2. one TID, two TDEST values (both completion orders)
		sb.exp_ap.write(wire_packet(3, 1, '{32'h31, 32'h32}));
		sb.exp_ap.write(wire_packet(3, 2, '{32'h41, 32'h42}));
		wire_transfer(3, 1, 32'h31, 0);
		wire_transfer(3, 2, 32'h41, 0);
		wire_transfer(3, 1, 32'h32, 1);
		wire_transfer(3, 2, 32'h42, 1);

		sb.exp_ap.write(wire_packet(3, 1, '{32'h33, 32'h34}));
		sb.exp_ap.write(wire_packet(3, 2, '{32'h43, 32'h44}));
		wire_transfer(3, 1, 32'h33, 0);
		wire_transfer(3, 2, 32'h43, 0);
		wire_transfer(3, 2, 32'h44, 1);   // TDEST 2 completes before TDEST 1
		wire_transfer(3, 1, 32'h34, 1);

		// 3. TID 5 open across two packets of TID 6, then TID 5 again
		sb.exp_ap.write(wire_packet(5, 0, '{32'h51, 32'h52}));
		sb.exp_ap.write(wire_packet(5, 0, '{32'h53}));
		sb.exp_ap.write(wire_packet(6, 0, '{32'h61}));
		sb.exp_ap.write(wire_packet(6, 0, '{32'h62}));
		wire_transfer(5, 0, 32'h51, 0);
		wire_transfer(6, 0, 32'h61, 1);
		wire_transfer(6, 0, 32'h62, 1);
		wire_transfer(5, 0, 32'h52, 1);
		wire_transfer(5, 0, 32'h53, 1);

		// 4. a reset with two packets open
		wire_transfer(1, 0, 32'h71, 0);
		wire_transfer(2, 0, 32'h81, 0);
		#200ps;
		if(!uvm_hdl_force("tb.aresetn", 1'b0))
			`uvm_fatal("INTERLEAVE_TEST", "uvm_hdl_force(tb.aresetn) failed: adjust the HDL path for your testbench")
		repeat(4) @(posedge tx_vif.aclk);
		if(!uvm_hdl_force("tb.aresetn", 1'b1))
			`uvm_fatal("INTERLEAVE_TEST", "uvm_hdl_force(tb.aresetn) failed")
		repeat(3) @(tx_vif.master_cb);   // TVALID stays LOW over the exit from reset
		sb.exp_ap.write(wire_packet(1, 0, '{32'h72, 32'h73}));
		sb.exp_ap.write(wire_packet(2, 0, '{32'h82, 32'h83}));
		wire_transfer(1, 0, 32'h72, 0);
		wire_transfer(2, 0, 32'h82, 0);
		wire_transfer(1, 0, 32'h73, 1);
		wire_transfer(2, 0, 32'h83, 1);

		// 5. actual arrives on act_ap before expected is written to exp_ap
		wire_transfer(7, 1, 32'h91, 0);
		wire_transfer(7, 1, 32'h92, 1);
		repeat(2) @(tx_vif.master_cb);
		sb.exp_ap.write(wire_packet(7, 1, '{32'h91, 32'h92}));

		repeat(10) @(tx_vif.master_cb);
		if(sb.matched != 13)
			`uvm_error("INTERLEAVE_TEST", $sformatf("the scoreboard matched %0d packets, 13 sent", sb.matched))
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_interleave_test

`endif
