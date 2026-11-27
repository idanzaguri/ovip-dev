`ifndef OVIP_ACE_SNOOP_CHECKS_TEST__SV
`define OVIP_ACE_SNOOP_CHECKS_TEST__SV

// Snoop channel orderings and protocol checks in ovip_ace_monitor (passive):
//   1. Legal snoops: DVMComplete, DVMMessage (DT=0), and all three legal D3.9
//      CR/CD orderings (CD before CR, CD same edge as CR, CD after CR with
//      pre-asserted ACREADY): 0 errors.
//   2. Reserved ACSNOOP (0b0100):                 ACE_MON/ACSNOOP_RESERVED
//   3. DataTransfer=1 on DVMMessage (8 CD beats): ACE_MON/CRRESP_DVM_DATA
//   4. PassDirty=1 with DataTransfer=0:           ACE_MON/CRRESP_PASS_DIRTY
//   5. Wrong CD beat count (4 instead of 8):      ACE_MON/CD_BEATS
//   6. CD beat before CR when CR has DT=0:        ACE_MON/CD_BEATS + monitor_error=1
//   7. Orphan 2-beat CD burst after CR(DT=0):     ACE_MON/CD_BEATS (reported once)
//   8. Open snoop left at end of test:            ACE_MON/INCOMPLETE_SNOOP

class ovip_ace_snoop_checks_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_snoop_checks_test)

	function new(string name = "ovip_ace_snoop_checks_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	task send_ac(ovip_ace_acaddr_t addr, bit [3:0] code, bit preassert_acready = 0);
		if(preassert_acready)
		begin
			master_vif.master_cb.acready <= 1'b1;
			@(master_vif.master_cb);
		end
		slave_vif.slave_cb.acvalid   <= 1'b1;
		slave_vif.slave_cb.acaddr    <= addr;
		slave_vif.slave_cb.acsnoop   <= code;
		slave_vif.slave_cb.acprot    <= 3'b001;
		master_vif.master_cb.acready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.acvalid   <= 1'b0;
		master_vif.master_cb.acready <= 1'b0;
	endtask

	task send_cr(bit [4:0] resp);
		master_vif.master_cb.crvalid <= 1'b1;
		master_vif.master_cb.crresp  <= resp;
		slave_vif.slave_cb.crready   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.crvalid <= 1'b0;
		slave_vif.slave_cb.crready   <= 1'b0;
	endtask

	task send_cd_beats(int n, bit [63:0] base = 64'hC000, bit with_cr = 0, bit [4:0] cr_resp = 5'b10101);
		for(int i = 0; i < n; i++)
		begin
			master_vif.master_cb.cdvalid <= 1'b1;
			master_vif.master_cb.cddata  <= ovip_ace_cddata_t'(base + i);
			master_vif.master_cb.cdlast  <= (i == n - 1);
			slave_vif.slave_cb.cdready   <= 1'b1;
			if(with_cr)
			begin
				master_vif.master_cb.crvalid <= (i == 0);
				master_vif.master_cb.crresp  <= cr_resp;
				slave_vif.slave_cb.crready   <= (i == 0);
			end
			@(master_vif.master_cb);
		end
		master_vif.master_cb.cdvalid <= 1'b0;
		master_vif.master_cb.cdlast  <= 1'b0;
		slave_vif.slave_cb.cdready   <= 1'b0;
		if(with_cr)
		begin
			master_vif.master_cb.crvalid <= 1'b0;
			slave_vif.slave_cb.crready   <= 1'b0;
		end
	endtask

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		@(master_vif.master_cb);

		// 1a. Legal DVMComplete and DVMMessage snoops with DataTransfer=0
		send_ac('h00, OVIP_ACE_ACSNOOP_DVM_COMPLETE);
		send_cr(5'b00000);
		send_ac('h40, OVIP_ACE_ACSNOOP_DVM_MESSAGE);
		send_cr(5'b00000);

		// 1b. Legal D3.9 orderings: CD before CR, CD same edge as CR, CD after CR (+ preasserted ACREADY)
		send_ac('h400, OVIP_ACE_ACSNOOP_READ_UNIQUE);
		send_cd_beats(8, 64'hD000);
		send_cr(5'b01001);

		send_ac('h440, OVIP_ACE_ACSNOOP_READ_SHARED);
		send_cd_beats(8, 64'hE000, 1, 5'b10101);

		send_ac('h480, OVIP_ACE_ACSNOOP_READ_CLEAN, 1);
		send_cr(5'b01001);
		send_cd_beats(8, 64'hF000);
		@(master_vif.master_cb);

		expect_ok(master_snoop_log.q.size() == 5, "5 legal snoops must complete");
		expect_ok(master_snoop_log.q[2].snoop_data_beats.size() == 8 &&
		          master_snoop_log.q[2].snoop_data_beats[0] == 'hD000,
			"CD-before-CR snoop must reconstruct 8 CD beats");
		expect_ok(master_snoop_log.q[3].snoop_data_beats.size() == 8 &&
		          master_snoop_log.q[3].snoop_resp.was_unique == 1,
			"CD-with-CR snoop must reconstruct CRRESP and 8 CD beats");
		expect_ok(master_snoop_log.q[4].snoop_data_beats.size() == 8 &&
		          master_snoop_log.q[4].snoop_data_beats[7] == 'hF007,
			"CD-after-CR snoop with preasserted ACREADY must reconstruct 8 CD beats");

		// 2. Reserved ACSNOOP 0b0100
		expect_errors(2, "ACE_MON/ACSNOOP_RESERVED.*0b0100");
		send_ac('h80, 4'b0100);
		send_cr(5'b00000);
		@(master_vif.master_cb);
		expect_ok(master_snoop_log.q[5].monitor_error == 1, "reserved ACSNOOP must set monitor_error=1");

		// 3. DataTransfer=1 on DVMMessage (with 8 CD beats)
		expect_errors(2, "ACE_MON/CRRESP_DVM_DATA");
		send_ac('hC0, OVIP_ACE_ACSNOOP_DVM_MESSAGE);
		send_cr(5'b00001);
		send_cd_beats(8);
		@(master_vif.master_cb);
		expect_ok(master_snoop_log.q[6].monitor_error == 1, "CRRESP_DVM_DATA must set monitor_error=1");

		// 4. PassDirty=1 without DataTransfer
		expect_errors(2, "ACE_MON/CRRESP_PASS_DIRTY");
		send_ac('h100, OVIP_ACE_ACSNOOP_READ_SHARED);
		send_cr(5'b00100); // PD=1, DT=0
		@(master_vif.master_cb);
		expect_ok(master_snoop_log.q[7].monitor_error == 1, "CRRESP_PASS_DIRTY must set monitor_error=1");

		// 5. DataTransfer=1 with 4 CD beats instead of 8
		expect_errors(2, "ACE_MON/CD_BEATS.*transferred 4 CD beat");
		send_ac('h140, OVIP_ACE_ACSNOOP_READ_UNIQUE);
		send_cr(5'b00001);
		send_cd_beats(4);
		@(master_vif.master_cb);
		expect_ok(master_snoop_log.q[8].monitor_error == 1, "short CD_BEATS must set monitor_error=1");

		// 6. CD beat before CR when CR has DataTransfer=0
		expect_errors(2, "ACE_MON/CD_BEATS.*transferred 1 CD beat.*expected 0");
		send_ac('h180, OVIP_ACE_ACSNOOP_READ_ONCE);
		send_cd_beats(1);
		send_cr(5'b00000);
		@(master_vif.master_cb);
		expect_ok(master_snoop_log.q[9].monitor_error == 1, "CD before CR(DT=0) must set monitor_error=1");

		// 7. Orphan 2-beat CD burst with no open snoop -> reported once per monitor
		expect_errors(2, "ACE_MON/CD_BEATS.*no open snoop");
		send_cd_beats(2);
		@(master_vif.master_cb);

		// 8. Leave one snoop open at end of test -> ACE_MON/INCOMPLETE_SNOOP in report_phase
		expect_errors(2, "ACE_MON/INCOMPLETE_SNOOP");
		send_ac('h1C0, OVIP_ACE_ACSNOOP_CLEAN_SHARED);
		repeat(3) @(master_vif.master_cb);

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_snoop_checks_test

`endif
