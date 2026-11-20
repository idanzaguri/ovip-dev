`ifndef OVIP_APB_CHECK_REPORTS_TEST__SV
`define OVIP_APB_CHECK_REPORTS_TEST__SV

// cfg.set_check_severity() reaches a check that a sequence reports. The base
// slave sequence reports an unaligned PADDR as the UVM_WARNING
// APB_SLAVE_SEQ/UNALIGNED_PADDR, through the sequencer of the completer agent.
// The completer config sets that check to UVM_INFO.
//
// A write to 0x42 and a read from 0x41 on a 4-byte bus. Both go to the bus
// word at 0x40, so the read returns the data of the write. The run has two
// UVM_INFO lines with that ID and no UVM_WARNING.
class ovip_apb_check_reports_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_check_reports_seq)

	function new(string name = "ovip_apb_check_reports_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_apb_data_t rdata;
		bit slverr;

		apb_write('h42, 32'hC0DE_F00D, 4'hF, , slverr);
		if(slverr) `uvm_error("CHECK_REPORTS", "SLVERR on the write to 0x42")

		apb_read('h41, rdata, slverr);
		if(slverr)
			`uvm_error("CHECK_REPORTS", "SLVERR on the read from 0x41")
		else if(rdata !== 32'hC0DE_F00D)
			`uvm_error("CHECK_REPORTS", $sformatf("the read from 0x41 returned 0x%0h, 0xc0def00d expected", rdata))
	endtask
endclass


class ovip_apb_check_reports_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_check_reports_test)

	function new(string name = "ovip_apb_check_reports_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		comp_cfg.set_check_severity("APB_SLAVE_SEQ/UNALIGNED_PADDR", UVM_INFO);
	endfunction : configure_agents

	task main_phase(uvm_phase phase);
		ovip_apb_check_reports_seq seq = ovip_apb_check_reports_seq::type_id::create("seq");
		int n;
		super.main_phase(phase);
		phase.raise_objection(this);
		seq.start(req_agent.master_sqr);
		#200ns;

		n = custom_report_server.get_id_count("APB_SLAVE_SEQ/UNALIGNED_PADDR");
		if(n != 2)
			`uvm_error("CHECK_REPORTS", $sformatf("%0d report(s) with the ID APB_SLAVE_SEQ/UNALIGNED_PADDR, 2 expected", n))
		n = custom_report_server.get_severity_count(UVM_WARNING);
		if(n != 0)
			`uvm_error("CHECK_REPORTS", $sformatf("%0d UVM_WARNING(s), 0 expected", n))

		phase.drop_objection(this);
	endtask
endclass

`endif
