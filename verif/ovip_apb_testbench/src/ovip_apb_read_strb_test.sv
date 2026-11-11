`ifndef OVIP_APB_READ_STRB_TEST__SV
`define OVIP_APB_READ_STRB_TEST__SV

// PSTRB during a read (spec section 3.2: PSTRB must not be active during a
// read transfer). The master driver never sets PSTRB on a read, so the test
// drives the reads on the wires through master_cb itself, while the master
// driver is idle.
//   1. PSTRB active on the SETUP cycle. Both monitors report
//      APB_MON/READ_STRB, and the base slave sequence answers the request
//      the monitor flagged with PSLVERR and read data 0. A legal read of
//      the same address after it is answered OKAY with the data.
//   2. PSTRB LOW on the SETUP cycle and active on the three ACCESS cycles
//      of a read with two wait states. Both monitors report
//      APB_MON/READ_STRB on each of the three cycles.
class ovip_apb_read_strb_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_read_strb_test)

	virtual ovip_apb_agent_if vif;

	function new(string name = "ovip_apb_read_strb_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	// One read of `addr` on the wires, with `setup_strb` on PSTRB in the
	// SETUP cycle and `access_strb` in the ACCESS cycles. Returns PRDATA and
	// PSLVERR of the completion.
	task drive_read(ovip_apb_addr_t addr, ovip_apb_strb_t setup_strb, ovip_apb_strb_t access_strb,
	                output ovip_apb_data_t rdata, output bit slverr);
		@(vif.master_cb);
		vif.master_cb.psel    <= 1'b1;
		vif.master_cb.penable <= 1'b0;
		vif.master_cb.paddr   <= addr;
		vif.master_cb.pwrite  <= 1'b0;
		vif.master_cb.pstrb   <= setup_strb;
		@(vif.master_cb);
		vif.master_cb.penable <= 1'b1;
		vif.master_cb.pstrb   <= access_strb;
		repeat(20)
		begin
			@(vif.master_cb);
			if(vif.master_cb.pready === 1'b1)
			begin
				rdata  = vif.master_cb.prdata;
				slverr = (vif.master_cb.pslverr === 1'b1);
				vif.master_cb.psel    <= 1'b0;
				vif.master_cb.penable <= 1'b0;
				vif.master_cb.paddr   <= '0;
				vif.master_cb.pstrb   <= '0;
				return;
			end
		end
		`uvm_fatal("READ_STRB_TEST", $sformatf("no PREADY in 20 ACCESS cycles of the read of 0x%0h", addr))
	endtask

	task main_phase(uvm_phase phase);
		ovip_apb_data_t rdata;
		bit             slverr;
		super.main_phase(phase);
		phase.raise_objection(this);
		vif = req_agent.mon.vif;
		mem.write('h40, 32'hC0DE_0040);

		// the agents leave reset one clock edge after PRESETn rises
		repeat(4) @(vif.master_cb);

		// 1. PSTRB active on the SETUP cycle
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/READ_STRB.*PSTRB is active during a read transfer");
		drive_read('h40, 4'hF, 4'h0, rdata, slverr);
		if(!slverr || rdata !== 0)
			`uvm_error("READ_STRB_TEST", $sformatf("the read with PSTRB active on SETUP was answered slverr=%0b, rdata=0x%0h, expected PSLVERR and 0", slverr, rdata))
		drive_read('h40, 4'h0, 4'h0, rdata, slverr);
		if(slverr || rdata !== 32'hC0DE_0040)
			`uvm_error("READ_STRB_TEST", $sformatf("the legal read after it was answered slverr=%0b, rdata=0x%0h, expected OKAY and 0xC0DE0040", slverr, rdata))

		// 2. PSTRB active on the ACCESS cycles
		slave_seq.set_wait_states(2, 2);
		repeat(6) custom_report_server.expected_errors.push_back("APB_MON/READ_STRB.*PSTRB is active during a read transfer");
		drive_read('h40, 4'h0, 4'hF, rdata, slverr);
		if(rdata !== 32'hC0DE_0040)
			`uvm_error("READ_STRB_TEST", $sformatf("the read with PSTRB active in ACCESS returned 0x%0h, expected 0xC0DE0040", rdata))

		#200ns;
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_read_strb_test

`endif
