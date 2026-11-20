`ifndef OVIP_AXI_STREAM_CHECK_REPORTS_TEST__SV
`define OVIP_AXI_STREAM_CHECK_REPORTS_TEST__SV

// cfg.set_check_severity() and cfg.set_check_action() change the report of
// one check of one agent. The transmitter agent is passive and the test
// drives TVALID, as ovip_axi_stream_exit_from_reset_test does.
//
// A reset with TVALID HIGH on the edge where ARESETn is first sampled HIGH.
// The transmitter agent reports AXIS_MON/VALID_AT_RESET_EXIT as UVM_INFO and
// the receiver agent gives it UVM_NO_ACTION: no UVM_ERROR, one UVM_INFO line
// of the transmitter monitor, nothing from the receiver monitor.
class ovip_axi_stream_check_reports_test extends ovip_axi_stream_exit_from_reset_test;
	`uvm_component_utils(ovip_axi_stream_check_reports_test)

	function new(string name = "ovip_axi_stream_check_reports_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.agent_tag = "TX";
		rx_cfg.agent_tag = "RX";
		tx_cfg.set_check_severity("AXIS_MON/VALID_AT_RESET_EXIT", UVM_INFO);
		rx_cfg.set_check_action("AXIS_MON/VALID_AT_RESET_EXIT", UVM_NO_ACTION);
	endfunction : build_phase

	// The number of reports with the message ID `id` must be `n`.
	function void expect_id_count(string id, int n);
		int got = custom_report_server.get_id_count(id);
		if(got != n)
			`uvm_error("CHECK_REPORTS", $sformatf("%0d report(s) with the ID %s, %0d expected", got, id, n))
	endfunction : expect_id_count

	task main_phase(uvm_phase phase);
		phase.raise_objection(this);
		repeat(4) @(tx_vif.master_cb);

		set_aresetn(0);
		repeat(4) @(tx_vif.master_cb);
		set_aresetn(1);
		tx_vif.master_cb.tvalid <= 1'b1;
		@(tx_vif.master_cb);      // the monitors sample ARESETn HIGH and TVALID HIGH here
		wire_idle();
		repeat(6) @(tx_vif.master_cb);

		expect_id_count("TX/AXIS_MON/VALID_AT_RESET_EXIT", 1);
		expect_id_count("RX/AXIS_MON/VALID_AT_RESET_EXIT", 0);

		phase.drop_objection(this);
	endtask
endclass

`endif
