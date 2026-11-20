`ifndef OVIP_AXI_CHECK_REPORTS_TEST__SV
`define OVIP_AXI_CHECK_REPORTS_TEST__SV

// cfg.set_check_severity() and cfg.set_check_action() change the report of
// one check of one agent. Both agents are passive and the test drives the
// wires, as ovip_axi_monitor_checks_test does.
//
//   1. Reserved AxCACHE. The master agent reports AXI_MON/AXCACHE_RESERVED as
//      UVM_INFO and the slave agent gives it UVM_NO_ACTION. A write with a
//      reserved AWCACHE and a read with a reserved ARCACHE: no UVM_ERROR, two
//      UVM_INFO lines of the master monitor, nothing from the slave monitor.
//   2. A burst that crosses a 4K boundary. The master agent reports
//      AXI_MON/BOUNDARY_4K as UVM_INFO and the slave agent is left as it is:
//      one UVM_INFO line of the master monitor, one UVM_ERROR of the slave
//      monitor.
//   3. A write with WLAST one beat late. No agent changed
//      AXI_MON/XLAST_MISSING or AXI_MON/XLAST_POSITION, so both monitors
//      report both as UVM_ERROR.
class ovip_axi_check_reports_test extends ovip_axi_monitor_checks_base_test;

	`uvm_component_utils(ovip_axi_check_reports_test)

	function new(string name = "ovip_axi_check_reports_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.set_check_severity("AXI_MON/AXCACHE_RESERVED", UVM_INFO);
		master_cfg.set_check_severity("AXI_MON/BOUNDARY_4K", UVM_INFO);
		slave_cfg.set_check_action("AXI_MON/AXCACHE_RESERVED", UVM_NO_ACTION);
	endfunction : build_phase

	// The number of reports with the message ID `id` so far must be `n`.
	function void expect_id_count(string id, int n);
		int got = custom_report_server.get_id_count(id);
		if(got != n)
			`uvm_error("CHECK_REPORTS", $sformatf("%0d report(s) with the ID %s, %0d expected", got, id, n))
	endfunction : expect_id_count

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		cyc(10); // past the reset of tb.sv

		// 1. reserved AxCACHE
		master_vif.master_cb.awcache <= 4'b0100;
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		master_vif.master_cb.arcache <= 4'b1001;
		ar(2, 'h100);
		r(2, 'h1, 1);
		master_vif.master_cb.awcache <= 4'b0000;
		master_vif.master_cb.arcache <= 4'b0000;
		scenario_end("reserved AxCACHE");
		expect_id_count("M/AXI_MON/AXCACHE_RESERVED", 2);
		expect_id_count("S/AXI_MON/AXCACHE_RESERVED", 0);

		// 2. two beats of 8 bytes from 0xFF8: the second beat is in the next 4K page
		custom_report_server.expected_errors.push_back("\\[S/AXI_MON/BOUNDARY_4K\\] Write: 4K boundary crossing");
		aw(1, 'hFF8, 1);
		w(1, 'h1, 'hFF, 0);
		w(1, 'h2, 'hFF, 1);
		b(1);
		scenario_end("4K boundary crossing");
		expect_id_count("M/AXI_MON/BOUNDARY_4K", 1);

		// 3. an AWLEN of 1 and three beats, WLAST on the third
		expect_error("AXI_MON/XLAST_MISSING\\] Write: Missing xLAST");
		expect_error("AXI_MON/XLAST_POSITION\\] Write: xLAST was asserted on transfer #3");
		aw(1, 'h100, 1);
		w(1, 'h1, 'hFF, 0);
		w(1, 'h2, 'hFF, 0);
		w(1, 'h3, 'hFF, 1);
		b(1);
		scenario_end("WLAST one beat late");

		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_check_reports_test

`endif
