`ifndef OVIP_ACE_READ_CHECKS_TEST__SV
`define OVIP_ACE_READ_CHECKS_TEST__SV

// Read-address protocol checks in ovip_ace_monitor (Tables D3-7 and D3-10):
//   1. Legal combinations: ReadNoSnoop (NSH, SYS), ReadOnce (ISH, OSH),
//      coherent reads (INCR @ aligned, WRAP @ beat-aligned), cache maintenance
//      (CleanShared/CleanInvalid/MakeInvalid in NSH, ISH, OSH), and DVM
//      (DVMComplete/DVMMessage in ISH, OSH): 0 errors.
//   2. Reserved ARSNOOP encodings (0100, 0101, 0110, 1010): ACE_MON/ARSNOOP_RESERVED.
//   3. Illegal ARDOMAIN per Table D3-7:                     ACE_MON/AXDOMAIN.
//   4. Cache-line FIXED burst:                              ACE_MON/CACHE_LINE_BURST.
//   5. Cache-line wrong transfer size (32B != 64B):         ACE_MON/CACHE_LINE_SIZE.
//   6. Cache-line INCR unaligned start address (0x10):      ACE_MON/CACHE_LINE_ADDR.

class ovip_ace_read_checks_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_read_checks_test)

	function new(string name = "ovip_ace_read_checks_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	task main_phase(uvm_phase phase);
		bit [3:0] reserved_codes[4] = '{4'b0100, 4'b0101, 4'b0110, 4'b1010};
		super.main_phase(phase);
		phase.raise_objection(this);
		@(master_vif.master_cb);

		// 1. Legal reads
		passive_read('h00, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE);
		passive_read('h08, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,          OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE);
		passive_read('h10, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE);
		passive_read('h18, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE);

		passive_read('h40, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_SHARED);
		passive_read('h58, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_WRAP, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_UNIQUE);
		passive_read('h80, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_CLEAN_UNIQUE);
		passive_read('hC0, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_ARSNOOP_MAKE_UNIQUE);

		passive_read('h100, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_ACE_ARSNOOP_CLEAN_SHARED);
		passive_read('h140, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_CLEAN_INVALID);
		passive_read('h180, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_ARSNOOP_MAKE_INVALID);

		passive_read('h1C0, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_DVM_COMPLETE);
		passive_read('h1C8, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_ARSNOOP_DVM_MESSAGE);

		foreach(master_log.q[i])
			expect_ok(!master_log.q[i].monitor_error, $sformatf("legal read %0d must have monitor_error=0", i));

		// 2. Reserved ARSNOOP encodings
		foreach(reserved_codes[i])
		begin
			expect_errors(2, "ACE_MON/ARSNOOP_RESERVED");
			passive_read('h200, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, reserved_codes[i]);
			expect_ok(master_log.q[$].monitor_error == 1, "ARSNOOP_RESERVED must set monitor_error=1");
		end

		// 3. Illegal ARDOMAIN combinations (Table D3-7)
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h240, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_SHARED);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h280, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_ARSNOOP_READ_UNIQUE);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h2C0, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_DVM_MESSAGE);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h300, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_ARSNOOP_CLEAN_SHARED);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h340, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_ARSNOOP_CLEAN_INVALID);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_read('h380, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_ARSNOOP_MAKE_INVALID);

		// 4. Cache-line FIXED burst
		expect_errors(2, "ACE_MON/CACHE_LINE_BURST");
		passive_read('h400, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_FIXED, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_SHARED);
		expect_ok(master_log.q[$].monitor_error == 1, "CACHE_LINE_BURST must set monitor_error=1");

		// 5. Cache-line wrong byte count (4 beats * 8B = 32B != 64B)
		expect_errors(2, "ACE_MON/CACHE_LINE_SIZE");
		passive_read('h440, 3, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_READ_CLEAN);
		expect_ok(master_log.q[$].monitor_error == 1, "CACHE_LINE_SIZE must set monitor_error=1");

		// 6. Cache-line INCR unaligned start address (0x410 is 8B-aligned, not 64B-aligned)
		expect_errors(2, "ACE_MON/CACHE_LINE_ADDR");
		passive_read('h410, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_ARSNOOP_CLEAN_SHARED);
		expect_ok(master_log.q[$].monitor_error == 1, "CACHE_LINE_ADDR must set monitor_error=1");

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_read_checks_test

`endif
