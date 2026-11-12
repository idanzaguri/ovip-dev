`ifndef OVIP_APB_UNDEFINED_DATA_LANES_TEST__SV
`define OVIP_APB_UNDEFINED_DATA_LANES_TEST__SV

// The lanes of PWDATA that the monitor checks for X/Z and for stability.
// The test drives writes on the wires through master_cb itself, while the
// master driver is idle: PSTRB 4'b0011, one wait state, and on PWDATA an X
// or a change between the SETUP cycle and the ACCESS cycles.
//   - cfg.check_undefined_data_lanes = 0 (the default): an X that stays, and
//     a change, on the lanes whose PSTRB bit is LOW are no error. The same
//     on a lane whose PSTRB bit is HIGH is reported.
//   - cfg.check_undefined_data_lanes = 1: both are reported on every lane.
//     An X that stays is APB_MON/XZ_CHECK only, not a change.
//   - An X that stays on PADDR, and on PSTRB with cfg.pstrb_en, is
//     APB_MON/XZ_CHECK only, not a change, with either setting.
// The writes with X are not run on Verilator, which is 2-state.
class ovip_apb_undefined_data_lanes_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_undefined_data_lanes_test)

	virtual ovip_apb_agent_if vif;

	function new(string name = "ovip_apb_undefined_data_lanes_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	// One write on the wires: the SETUP cycle with `setup_data` on PWDATA,
	// then ACCESS cycles with `access_data` until PREADY, then IDLE.
	task drive_write(logic [`OVIP_APB_MAX_ADDR_WIDTH-1:0] addr, logic [`OVIP_APB_MAX_STRB_WIDTH-1:0] strb, logic [31:0] setup_data, logic [31:0] access_data);
		@(vif.master_cb);
		vif.master_cb.psel    <= 1'b1;
		vif.master_cb.penable <= 1'b0;
		vif.master_cb.paddr   <= addr;
		vif.master_cb.pwrite  <= 1'b1;
		vif.master_cb.pstrb   <= strb;
		vif.master_cb.pwdata  <= setup_data;
		@(vif.master_cb);
		vif.master_cb.penable <= 1'b1;
		vif.master_cb.pwdata  <= access_data;
		repeat(20)
		begin
			@(vif.master_cb);
			if(vif.master_cb.pready === 1'b1)
			begin
				vif.master_cb.psel    <= 1'b0;
				vif.master_cb.penable <= 1'b0;
				vif.master_cb.paddr   <= '0;
				vif.master_cb.pwrite  <= 1'b0;
				vif.master_cb.pstrb   <= '0;
				vif.master_cb.pwdata  <= '0;
				return;
			end
		end
		`uvm_fatal("LANES_TEST", $sformatf("no PREADY in 20 ACCESS cycles of the write to 0x%0h", addr))
	endtask

	// `n` reports of each monitor that match `re`
	function void expect_errors(int n, string re);
		repeat(2*n) custom_report_server.expected_errors.push_back(re);
	endfunction

	// The four writes of one setting. With one wait state a write has three
	// cycles: an X is reported on each of them, a change on the two ACCESS
	// cycles.
	task run_writes(bit low_lanes_checked);
		string xz     = "APB_MON/XZ_CHECK.*PWDATA contains X";
		string change = "APB_MON/STABILITY.*PWDATA changed during a write transfer";
		string what   = $sformatf("check_undefined_data_lanes=%0b", req_cfg.check_undefined_data_lanes);

`ifndef VERILATOR
		// an X that stays on the lanes whose PSTRB bit is LOW
		mem.write('h40, 32'h1234_5678);
		if(low_lanes_checked) expect_errors(3, xz);
		drive_write('h40, 4'b0011, 32'hxxxx_BEEF, 32'hxxxx_BEEF);
		if(req_cfg.pstrb_en && mem.read('h40) !== 32'h1234_BEEF)
			`uvm_error("LANES_TEST", $sformatf("%s: the memory at 0x40 is 0x%0h after a write of 0xBEEF to its two low bytes, expected 0x1234BEEF", what, mem.read('h40)))

		// an X that stays on a lane whose PSTRB bit is HIGH
		expect_errors(3, xz);
		drive_write('h44, 4'b0011, 32'h0000_xxEF, 32'h0000_xxEF);

		// an X that stays on PADDR, and on PSTRB: no change
		expect_errors(3, "APB_MON/XZ_CHECK.*PADDR contains X");
		drive_write('h0000_0x50, 4'b1111, 32'h1234_5678, 32'h1234_5678);
		if(req_cfg.pstrb_en) expect_errors(3, "APB_MON/XZ_CHECK.*PSTRB contains X");
		drive_write('h54, 4'b00x1, 32'h1234_5678, 32'h1234_5678);
`endif

		// a change on the lanes whose PSTRB bit is LOW
		if(low_lanes_checked) expect_errors(2, change);
		drive_write('h48, 4'b0011, 32'h1111_BEEF, 32'h2222_BEEF);

		// a change on a lane whose PSTRB bit is HIGH
		expect_errors(2, change);
		drive_write('h4C, 4'b0011, 32'h0000_BEEF, 32'h0000_BEEE);

		repeat(2) @(vif.master_cb);
		`uvm_info("LANES_TEST", $sformatf("%s: the writes are done", what), UVM_LOW)
	endtask

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		vif = req_agent.mon.vif;
		slave_seq.set_wait_states(1, 1);

		// the agents leave reset one clock edge after PRESETn rises
		repeat(4) @(vif.master_cb);

		// with PSTRB absent every lane is active, whatever the wire shows
		run_writes(!req_cfg.pstrb_en);

		req_cfg.check_undefined_data_lanes  = 1;
		comp_cfg.check_undefined_data_lanes = 1;
		run_writes(1);

		#200ns;
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_undefined_data_lanes_test


// The same writes on agents with no PSTRB (cfg.pstrb_en = 0): every lane is
// active, so an X or a change on any lane is reported with either setting.
class ovip_apb_undefined_data_lanes_no_pstrb_test extends ovip_apb_undefined_data_lanes_test;
	`uvm_component_utils(ovip_apb_undefined_data_lanes_no_pstrb_test)

	function new(string name = "ovip_apb_undefined_data_lanes_no_pstrb_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		req_cfg.pstrb_en  = 0;
		comp_cfg.pstrb_en = 0;
	endfunction
endclass : ovip_apb_undefined_data_lanes_no_pstrb_test

`endif
