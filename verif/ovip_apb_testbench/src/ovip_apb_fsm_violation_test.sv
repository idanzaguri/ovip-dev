`ifndef OVIP_APB_FSM_VIOLATION_TEST__SV
`define OVIP_APB_FSM_VIOLATION_TEST__SV

// Requester violations of the operating states (spec section 4.1). The test
// drives the reads that carry them through master_cb itself, while the
// master driver is idle between sequences:
//   1. PENABLE LOW on the cycle after SETUP, so SETUP lasts two cycles, then
//      ACCESS. Run with 0, 1, 2 and 3 wait states.
//   2. An ACCESS cut short while PREADY is LOW, followed at once by the
//      SETUP cycle of a read of another address.
//   3. An ACCESS cut short while PREADY is LOW, followed by one IDLE cycle
//      and a read of another address.
//   4. PSEL and PENABLE HIGH for three cycles from IDLE, with no SETUP
//      cycle. It is one report, and the completer does not answer.
//   5. PSEL and PENABLE left HIGH for three cycles after a completion. It is
//      one report too, the one for PENABLE on the cycle after a completion.
//   6. PENABLE X on the SETUP cycle. Not on Verilator, which is 2-state.
// Both monitors report each violation. The completer must stay in step with
// the requests its monitor forwards: the read that follows the violation
// completes with the data of its own address, and so does the legal traffic
// after it.
class ovip_apb_fsm_violation_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_fsm_violation_test)

	virtual ovip_apb_agent_if vif;

	function new(string name = "ovip_apb_fsm_violation_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	// One cycle of a read request on the wires, from this clock edge to the
	// next one.
	task drive_cycle(bit psel, logic penable, ovip_apb_addr_t addr);
		vif.master_cb.psel    <= psel;
		vif.master_cb.penable <= penable;
		vif.master_cb.paddr   <= addr;
		vif.master_cb.pwrite  <= 1'b0;
		@(vif.master_cb);
	endtask

	// ACCESS cycles until PREADY, then IDLE. Ends the test when PREADY has
	// not come after 20 cycles: the completer lost the transfer.
	task access_until_pready(string what, ovip_apb_addr_t addr, output ovip_apb_data_t rdata);
		repeat(20)
		begin
			drive_cycle(1, 1, addr);
			if(vif.master_cb.pready === 1'b1)
			begin
				rdata = vif.master_cb.prdata;
				vif.master_cb.psel    <= 1'b0;
				vif.master_cb.penable <= 1'b0;
				vif.master_cb.paddr   <= '0;
				return;
			end
		end
		`uvm_fatal("FSM_TEST", $sformatf("%s: no PREADY in 20 ACCESS cycles of the read of 0x%0h", what, addr))
	endtask

	// The read came back with the word of its address, then 8 writes and
	// their read-backs from the master driver, checked by the sequence.
	task check_read_and_run_legal_traffic(string what, ovip_apb_addr_t addr, ovip_apb_data_t rdata, ovip_apb_data_t word);
		ovip_apb_simple_rw_seq rw = ovip_apb_simple_rw_seq::type_id::create("rw");
		if(rdata !== word)
			`uvm_error("FSM_TEST", $sformatf("%s: the read of 0x%0h returned 0x%0h, expected 0x%0h", what, addr, rdata, word))
		rw.num_transfers = 8;
		rw.data_width    = req_cfg.data_width;
		rw.base_addr     = 'h100;
		rw.start(req_agent.master_sqr);
		`uvm_info("FSM_TEST", $sformatf("%s: the read and the legal traffic after it are done", what), UVM_LOW)
	endtask

	task main_phase(uvm_phase phase);
		ovip_apb_data_t rdata;
		string          what;
		super.main_phase(phase);
		phase.raise_objection(this);
		vif = req_agent.mon.vif;

		// the words the reads must return
		for(int ii = 0; ii < 8; ii++)
			mem.write('h40 + 4*ii, 32'hC0DE_0040 + 4*ii);

		// the agents leave reset one clock edge after PRESETn rises
		repeat(4) @(vif.master_cb);

		// 1. SETUP lasts two cycles
		for(int ws = 0; ws <= 3; ws++)
		begin
			what = $sformatf("a two-cycle SETUP, %0d wait state(s)", ws);
			slave_seq.set_wait_states(ws, ws);
			repeat(2) custom_report_server.expected_errors.push_back("APB_MON/FSM_SETUP_LENGTH\\] PENABLE not asserted on the cycle after SETUP");
			@(vif.master_cb);
			drive_cycle(1, 0, 'h40);
			drive_cycle(1, 0, 'h40);
			access_until_pready(what, 'h40, rdata);
			check_read_and_run_legal_traffic(what, 'h40, rdata, 32'hC0DE_0040);
		end

		// 2. the ACCESS of a read of 0x44 cut short after one cycle, by the
		// SETUP cycle of a read of 0x48
		what = "an ACCESS cut short by a new SETUP";
		slave_seq.set_wait_states(3, 3);
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/FSM_ACCESS_ABORTED\\] PSEL/PENABLE deasserted while PREADY was LOW");
		@(vif.master_cb);
		drive_cycle(1, 0, 'h44);
		drive_cycle(1, 1, 'h44);
		drive_cycle(1, 0, 'h48);
		access_until_pready(what, 'h48, rdata);
		check_read_and_run_legal_traffic(what, 'h48, rdata, 32'hC0DE_0048);

		// 3. the ACCESS of a read of 0x4C cut short after one cycle, by one
		// IDLE cycle, then a read of 0x50
		what = "an ACCESS cut short by IDLE";
		slave_seq.set_wait_states(3, 3);
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/FSM_ACCESS_ABORTED\\] PSEL/PENABLE deasserted while PREADY was LOW");
		@(vif.master_cb);
		drive_cycle(1, 0, 'h4C);
		drive_cycle(1, 1, 'h4C);
		drive_cycle(0, 0, '0);
		drive_cycle(1, 0, 'h50);
		access_until_pready(what, 'h50, rdata);
		check_read_and_run_legal_traffic(what, 'h50, rdata, 32'hC0DE_0050);

		// 4. PSEL and PENABLE HIGH for three cycles from IDLE, then one IDLE
		// cycle and a read of 0x58
		what = "an ACCESS with no SETUP";
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/FSM_ACCESS_NO_SETUP\\] PSEL and PENABLE HIGH with no transfer in progress");
		@(vif.master_cb);
		repeat(3)
		begin
			drive_cycle(1, 1, 'h58);
			if(vif.master_cb.pready === 1'b1)
				`uvm_error("FSM_TEST", $sformatf("%s: the completer answered it with PREADY", what))
		end
		drive_cycle(0, 0, '0);
		drive_cycle(1, 0, 'h58);
		access_until_pready(what, 'h58, rdata);
		check_read_and_run_legal_traffic(what, 'h58, rdata, 32'hC0DE_0058);

		// 5. a read of 0x5C, then PSEL and PENABLE left HIGH for three cycles
		// after its completion
		what = "PSEL and PENABLE HIGH after a completion";
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/FSM_PENABLE_HELD\\] PENABLE still asserted on the cycle after the transfer completed");
		@(vif.master_cb);
		drive_cycle(1, 0, 'h5C);
		access_until_pready(what, 'h5C, rdata);
		repeat(3) drive_cycle(1, 1, 'h5C);
		drive_cycle(0, 0, '0);
		check_read_and_run_legal_traffic(what, 'h5C, rdata, 32'hC0DE_005C);

`ifndef VERILATOR
		// 6. PENABLE X on the SETUP cycle
		what = "PENABLE X on the SETUP cycle";
		repeat(2) custom_report_server.expected_errors.push_back("APB_MON/XZ_CHECK.*Signal penable contains X");
		@(vif.master_cb);
		drive_cycle(1, 1'bx, 'h54);
		access_until_pready(what, 'h54, rdata);
		check_read_and_run_legal_traffic(what, 'h54, rdata, 32'hC0DE_0054);
`endif

		#200ns;
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_fsm_violation_test

`endif
