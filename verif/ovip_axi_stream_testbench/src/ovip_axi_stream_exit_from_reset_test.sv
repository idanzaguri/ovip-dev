`ifndef OVIP_AXI_STREAM_EXIT_FROM_RESET_TEST__SV
`define OVIP_AXI_STREAM_EXIT_FROM_RESET_TEST__SV

// The monitor's exit-from-reset check (spec section 2.8.2). The transmitter
// agent is passive and the test drives TVALID.
//   1. tb.sv holds ARESETn HIGH from time 0 and pulses it LOW after two clock
//      edges. TVALID is HIGH in those first cycles. No reset was seen yet,
//      so the first edge with ARESETn HIGH is not an exit from reset: no
//      error.
//   2. A reset with TVALID undriven (Z) from its second cycle and on the edge
//      where ARESETn is first sampled HIGH. Z is not "TVALID asserted": no
//      error. (On Verilator, which has no Z, the wire reads 0 there.)
//   3. A reset with TVALID HIGH on the edge where ARESETn is first sampled
//      HIGH: AXIS_MON/VALID_AT_RESET_EXIT from both monitors.
//   4. A reset with TVALID undriven (Z) on the edge where ARESETn is first
//      sampled LOW. The reset ends the X/Z check on that edge: no
//      AXIS_MON/XZ_CHECK, whatever the order of the monitor's threads.
class ovip_axi_stream_exit_from_reset_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_exit_from_reset_test)

	function new(string name = "ovip_axi_stream_exit_from_reset_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_PASSIVE;
	endfunction

	// 1. TVALID HIGH from time 0, and LOW again before the second cycle of the
	//    reset of tb.sv
	task run_phase(uvm_phase phase);
		wire_idle();
		tx_vif.master_cb.tvalid <= 1'b1;
		#1100ps;
		wire_idle();
	endtask

	task set_aresetn(bit level);
		if(!uvm_hdl_force("tb.aresetn", level))
			`uvm_fatal("EXIT_RST_TEST", "uvm_hdl_force(tb.aresetn) failed: adjust the HDL path for your testbench")
	endtask

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		custom_report_server.in_order = 0;
		repeat(4) @(tx_vif.master_cb);

		// 2. TVALID is Z during the reset, from its second cycle, and on the
		//    exit edge
		set_aresetn(0);
		@(posedge tx_vif.aclk);   // the monitors sample ARESETn LOW here
		if(!uvm_hdl_force("tb.axis_if.tvalid", 1'bz))
			`uvm_fatal("EXIT_RST_TEST", "uvm_hdl_force(tb.axis_if.tvalid) failed")
		repeat(4) @(posedge tx_vif.aclk);
		set_aresetn(1);
		@(posedge tx_vif.aclk);   // the monitors sample ARESETn HIGH and TVALID Z here
		if(!uvm_hdl_release("tb.axis_if.tvalid"))
			`uvm_fatal("EXIT_RST_TEST", "uvm_hdl_release(tb.axis_if.tvalid) failed")
		repeat(4) @(tx_vif.master_cb);

		// 3. TVALID is HIGH on the exit edge
		repeat(2) custom_report_server.expected_errors.push_back("AXIS_MON/VALID_AT_RESET_EXIT.*ARESETn was first sampled HIGH");
		set_aresetn(0);
		repeat(4) @(tx_vif.master_cb);
		set_aresetn(1);
		tx_vif.master_cb.tvalid <= 1'b1;
		@(tx_vif.master_cb);      // the monitors sample ARESETn HIGH and TVALID HIGH here
		wire_idle();
		repeat(6) @(tx_vif.master_cb);

		// 4. TVALID is Z on the edge where ARESETn is first sampled LOW
		if(!uvm_hdl_force("tb.axis_if.tvalid", 1'bz))
			`uvm_fatal("EXIT_RST_TEST", "uvm_hdl_force(tb.axis_if.tvalid) failed")
		set_aresetn(0);
		@(posedge tx_vif.aclk);   // the monitors sample ARESETn LOW and TVALID Z here
		if(!uvm_hdl_release("tb.axis_if.tvalid"))
			`uvm_fatal("EXIT_RST_TEST", "uvm_hdl_release(tb.axis_if.tvalid) failed")
		repeat(4) @(tx_vif.master_cb);
		set_aresetn(1);
		repeat(6) @(tx_vif.master_cb);

		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_exit_from_reset_test

`endif
