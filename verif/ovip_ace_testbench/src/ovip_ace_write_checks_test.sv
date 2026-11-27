`ifndef OVIP_ACE_WRITE_CHECKS_TEST__SV
`define OVIP_ACE_WRITE_CHECKS_TEST__SV

// Write-address protocol checks in ovip_ace_monitor (Tables D3-8, D3-9, D2.1.2):
//   master_cfg has supports_write_evict = 1 (tag "M"), slave_cfg has
//   supports_write_evict = 0 (tag "S").
//   1. Legal writes: WriteNoSnoop (NSH, SYS), WriteUnique (ISH, OSH),
//      WriteLineUnique (ISH, OSH), WriteClean (awunique=0, NSH/ISH),
//      WriteBack (awunique=0 and 1, NSH/OSH), Evict (ISH): 0 errors.
//   2. WriteEvict (awunique=1, ISH): legal on M, fires S/ACE_MON/WRITE_EVICT_UNSUPPORTED.
//   3. Reserved AWSNOOP (110, 111):                  ACE_MON/AWSNOOP_RESERVED.
//   4. Illegal AWDOMAIN per Table D3-8:              ACE_MON/AXDOMAIN.
//   5. WriteEvict(awunique=0) / WriteClean(awunique=1): ACE_MON/AWUNIQUE.

class ovip_ace_write_checks_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_write_checks_test)

	function new(string name = "ovip_ace_write_checks_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.agent_tag            = "M";
		slave_cfg.agent_tag             = "S";
		master_cfg.supports_write_evict = 1;
		slave_cfg.supports_write_evict  = 0;
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		@(master_vif.master_cb);

		// 1. Legal writes on both monitors
		passive_write('h00, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 0);
		passive_write('h08, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,          OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 1);
		passive_write('h10, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, 0);
		passive_write('h40, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE, 0);
		passive_write('h80, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_ACE_AWSNOOP_WRITE_CLEAN, 0);
		passive_write('hC0, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_ACE_AWSNOOP_WRITE_BACK, 0);
		passive_write('h100, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_BACK, 1);
		passive_write('h140, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_EVICT, 0);

		foreach(master_log.q[i])
			expect_ok(!master_log.q[i].monitor_error && !slave_log.q[i].monitor_error,
				$sformatf("legal write %0d must have monitor_error=0", i));

		// 2. WriteEvict (awunique=1, ISH): M passes, S reports WRITE_EVICT_UNSUPPORTED
		expect_errors(1, "S/ACE_MON/WRITE_EVICT_UNSUPPORTED");
		passive_write('h180, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_EVICT, 1);
		expect_ok(!master_log.q[$].monitor_error && slave_log.q[$].monitor_error,
			"WriteEvict must pass on M and set monitor_error=1 on S");

		// 3. Reserved AWSNOOP 3'b110 and 3'b111
		expect_errors(2, "ACE_MON/AWSNOOP_RESERVED.*0b110");
		passive_write('h1C0, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, 3'b110, 0);
		expect_errors(2, "ACE_MON/AWSNOOP_RESERVED.*0b111");
		passive_write('h1C8, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, 3'b111, 0);

		// 4. Illegal AWDOMAIN (Table D3-8)
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_write('h200, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE, 0);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_write('h240, 0, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_AWSNOOP_EVICT, 0);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_write('h280, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_AWSNOOP_WRITE_CLEAN, 0);
		expect_errors(2, "ACE_MON/AXDOMAIN");
		passive_write('h2C0, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_SYSTEM,        OVIP_ACE_AWSNOOP_WRITE_BACK, 0);

		// 5. AWUNIQUE violations (Table D3-9)
		expect_errors(2, "ACE_MON/AWUNIQUE.*WriteEvict must assert AWUNIQUE");
		expect_errors(1, "S/ACE_MON/WRITE_EVICT_UNSUPPORTED");
		passive_write('h300, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_EVICT, 0);

		expect_errors(2, "ACE_MON/AWUNIQUE.*WriteClean must deassert AWUNIQUE");
		passive_write('h340, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_ACE_AWSNOOP_WRITE_CLEAN, 1);

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_write_checks_test

`endif
