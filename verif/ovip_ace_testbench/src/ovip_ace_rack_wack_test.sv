`ifndef OVIP_ACE_RACK_WACK_TEST__SV
`define OVIP_ACE_RACK_WACK_TEST__SV

// RACK / WACK accounting in ovip_ace_monitor (both agents UVM_PASSIVE):
//   1. Legal single-cycle RACK/WACK and back-to-back completions acknowledged
//      by RACK/WACK held HIGH for 2 cycles: 0 errors.
//   2. Spurious RACK and WACK while idle:               ACE_MON/RACK, ACE_MON/WACK.
//   3. Double RACK / double WACK after one completion:  ACE_MON/RACK, ACE_MON/WACK.
//   4. Same-cycle RACK on RLAST edge and WACK on B edge: ACE_MON/RACK, ACE_MON/WACK.
//   5. Spurious B handshake with no open write:         AXI_MON/BRESP only, and
//      owed_wack stays 0 (no false WACK_MISSING).
//   6. Unacknowledged read and write at end of test:    ACE_MON/RACK_MISSING and
//      ACE_MON/WACK_MISSING in report_phase.

class ovip_ace_rack_wack_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_rack_wack_test)

	function new(string name = "ovip_ace_rack_wack_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		@(master_vif.master_cb);

		// 1a. Legal single read + RACK and single write + WACK
		passive_read('h00, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, 1, 0);
		passive_write('h40, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		              OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 0, 1, 0);

		// 1b. Two reads completed before RACK, then RACK held HIGH for 2 cycles
		passive_read('h80, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, 0, 1);
		passive_read('h88, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, 0, 2);
		master_vif.master_cb.rack <= 1'b1;
		repeat(2) @(master_vif.master_cb);
		master_vif.master_cb.rack <= 1'b0;
		@(master_vif.master_cb);

		// 2. Spurious RACK and WACK while idle
		expect_errors(2, "ACE_MON/RACK.*no completed read");
		expect_errors(2, "ACE_MON/WACK.*no completed write");
		master_vif.master_cb.rack <= 1'b1;
		master_vif.master_cb.wack <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.rack <= 1'b0;
		master_vif.master_cb.wack <= 1'b0;
		@(master_vif.master_cb);

		// 3. Double RACK / double WACK (1st cycle legal, 2nd cycle error)
		passive_read('h100, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, 1, 3);
		expect_errors(2, "ACE_MON/RACK.*no completed read");
		master_vif.master_cb.rack <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.rack <= 1'b0;

		passive_write('h140, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		              OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 0, 1, 3);
		expect_errors(2, "ACE_MON/WACK.*no completed write");
		master_vif.master_cb.wack <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.wack <= 1'b0;
		@(master_vif.master_cb);

		// 4a. Same-cycle RACK asserted on the RLAST handshake edge (illegal),
		//     followed by next-cycle RACK so owed_rack returns to 0.
		expect_errors(2, "ACE_MON/RACK.*no completed read");
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.arid     <= 4;
		master_vif.master_cb.araddr   <= 'h180;
		master_vif.master_cb.arlen    <= 0;
		master_vif.master_cb.arsize   <= OVIP_AXI_SIZE_8B;
		master_vif.master_cb.arburst  <= OVIP_AXI_BURST_INCR;
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		slave_vif.slave_cb.arready    <= 1'b0;

		slave_vif.slave_cb.rvalid     <= 1'b1;
		slave_vif.slave_cb.rid        <= 4;
		slave_vif.slave_cb.rlast      <= 1'b1;
		master_vif.master_cb.rready   <= 1'b1;
		master_vif.master_cb.rack     <= 1'b1; // illegal same-cycle RACK
		@(master_vif.master_cb);
		slave_vif.slave_cb.rvalid     <= 1'b0;
		slave_vif.slave_cb.rlast      <= 1'b0;
		master_vif.master_cb.rready   <= 1'b0;
		// Keep rack=1 one more cycle to acknowledge the read legally
		@(master_vif.master_cb);
		master_vif.master_cb.rack     <= 1'b0;
		@(master_vif.master_cb);

		// 4b. Same-cycle WACK asserted on the B handshake edge (illegal),
		//     followed by next-cycle WACK so owed_wack returns to 0.
		expect_errors(2, "ACE_MON/WACK.*no completed write");
		master_vif.master_cb.awvalid  <= 1'b1;
		master_vif.master_cb.awid     <= 5;
		master_vif.master_cb.awaddr   <= 'h1C0;
		master_vif.master_cb.awlen    <= 0;
		master_vif.master_cb.awsize   <= OVIP_AXI_SIZE_8B;
		master_vif.master_cb.awburst  <= OVIP_AXI_BURST_INCR;
		slave_vif.slave_cb.awready    <= 1'b1;
		master_vif.master_cb.wvalid   <= 1'b1;
		master_vif.master_cb.wstrb    <= 'hFF;
		master_vif.master_cb.wlast    <= 1'b1;
		slave_vif.slave_cb.wready     <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.awvalid  <= 1'b0;
		slave_vif.slave_cb.awready    <= 1'b0;
		master_vif.master_cb.wvalid   <= 1'b0;
		master_vif.master_cb.wlast    <= 1'b0;
		slave_vif.slave_cb.wready     <= 1'b0;

		slave_vif.slave_cb.bvalid     <= 1'b1;
		slave_vif.slave_cb.bid        <= 5;
		master_vif.master_cb.bready   <= 1'b1;
		master_vif.master_cb.wack     <= 1'b1; // illegal same-cycle WACK
		@(master_vif.master_cb);
		slave_vif.slave_cb.bvalid     <= 1'b0;
		master_vif.master_cb.bready   <= 1'b0;
		@(master_vif.master_cb);
		master_vif.master_cb.wack     <= 1'b0;
		@(master_vif.master_cb);

		// 5. Spurious B handshake with no open write must NOT increment owed_wack
		//    (so step 6 reports "1 completed write", not 2!).
		expect_errors(2, "AXI_MON/BRESP");
		slave_vif.slave_cb.bvalid   <= 1'b1;
		slave_vif.slave_cb.bid      <= 9;
		master_vif.master_cb.bready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.bvalid   <= 1'b0;
		master_vif.master_cb.bready <= 1'b0;
		@(master_vif.master_cb);

		// 6. Leave 1 read and 1 write unacknowledged -> RACK_MISSING(1) & WACK_MISSING(1)
		expect_errors(2, "ACE_MON/RACK_MISSING.*1 completed read");
		expect_errors(2, "ACE_MON/WACK_MISSING.*1 completed write");
		passive_read('h200, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, 0, 6);
		passive_write('h240, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		              OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 0, 0, 6);

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_rack_wack_test

`endif
