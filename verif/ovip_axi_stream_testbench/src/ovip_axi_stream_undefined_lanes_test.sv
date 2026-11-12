`ifndef OVIP_AXI_STREAM_UNDEFINED_LANES_TEST__SV
`define OVIP_AXI_STREAM_UNDEFINED_LANES_TEST__SV

// The lanes of TDATA and TUSER that the monitor's X/Z check and stability
// check cover. By default only the lanes of data bytes (TKEEP HIGH and TSTRB
// HIGH): a transmitter may leave the lanes of position bytes and null bytes
// X, or change them while the beat waits. The transmitter agent is passive
// and the test drives the wires. A beat here is 4 bytes, with 2 TUSER bits
// per byte.
//   A. X on the TDATA and TUSER lanes of two null bytes:      no error
//   B. X on the TDATA lanes of two position bytes:            no error
//   B2. X on the TUSER bits of a position byte:               AXIS_MON/XZ_CHECK
//      (TUSER is transferred for a position byte, spec section 2.9)
//   C. X on the TDATA lane of a data byte:                    AXIS_MON/XZ_CHECK
//   D. the lanes of two null bytes change for one cycle
//      while the beat waits, on TDATA and on TUSER:           no error
//   E. the lane of a data byte changes for one cycle:         AXIS_MON/STABILITY
//   F. X on the lane of a data byte through the whole wait:   AXIS_MON/XZ_CHECK
//      in every cycle, and no AXIS_MON/STABILITY (X in both cycles is not a
//      change)
// ovip_axi_stream_undefined_lanes_checked_test below runs the same traffic
// with check_undefined_data_lanes = 1: A, B and D are errors there too.
// A, B, C and F need X on a wire, so they are left out on Verilator.
class ovip_axi_stream_undefined_lanes_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_undefined_lanes_test)

	// check_undefined_data_lanes of both agents
	bit check_all = 0;

	function new(string name = "ovip_axi_stream_undefined_lanes_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.tuser_en = 1;  tx_cfg.tuser_bits_per_byte = 2;  tx_cfg.check_undefined_data_lanes = check_all;
		rx_cfg.tuser_en = 1;  rx_cfg.tuser_bits_per_byte = 2;  rx_cfg.check_undefined_data_lanes = check_all;
	endfunction

	// n reports of this kind are expected: one from each monitor per case
	function void expect_errors(int n, string regex);
		repeat(n) custom_report_server.expected_errors.push_back(regex);
	endfunction

	// TREADY held at `level`, from the edge this returns on
	task set_tready(bit level);
		if(level) rx_agent.slave_drv.put_tready_pattern('{0, 1}, 0);
		else      rx_agent.slave_drv.put_tready_pattern('{1}, 0);
		@(tx_vif.master_cb iff tx_vif.master_cb.tready === level);
	endtask

	function void drive_beat(logic [31:0] data, logic [7:0] user, bit [3:0] keep, bit [3:0] strb);
		tx_vif.master_cb.tvalid <= 1'b1;
		tx_vif.master_cb.tdata  <= data;
		tx_vif.master_cb.tuser  <= user;
		tx_vif.master_cb.tkeep  <= keep;
		tx_vif.master_cb.tstrb  <= strb;
		tx_vif.master_cb.tlast  <= 1'b1;
	endfunction

	// A beat that is a transfer in its first cycle: TREADY is HIGH.
	task beat(logic [31:0] data, logic [7:0] user, bit [3:0] keep, bit [3:0] strb);
		set_tready(1);
		drive_beat(data, user, keep, strb);
		@(tx_vif.master_cb);
		wire_idle();
		@(tx_vif.master_cb);
	endtask

	// A beat that waits for TREADY. It shows `data` and `user`, except in its
	// second cycle, where it shows `data2` and `user2`.
	task waiting_beat(logic [31:0] data, logic [31:0] data2, logic [7:0] user, logic [7:0] user2, bit [3:0] keep, bit [3:0] strb);
		set_tready(0);
		drive_beat(data, user, keep, strb);
		@(tx_vif.master_cb);
		drive_beat(data2, user2, keep, strb);
		@(tx_vif.master_cb);
		drive_beat(data, user, keep, strb);
		@(tx_vif.master_cb);
		set_tready(1);
		wire_idle();
		@(tx_vif.master_cb);
	endtask

	task main_phase(uvm_phase phase);
		ovip_axi_stream_id_catcher xz_catcher = new("xz_catcher", "AXIS_MON/XZ_CHECK");
		super.main_phase(phase);
		phase.raise_objection(this);
		custom_report_server.in_order = 0;
		repeat(3) @(tx_vif.master_cb);   // TVALID stays LOW over the exit from reset

`ifndef VERILATOR
		// A. X on the lanes of the null bytes 2 and 3
		if(check_all)
		begin
			expect_errors(2, "AXIS_MON/XZ_CHECK.*TDATA contains X");
			expect_errors(2, "AXIS_MON/XZ_CHECK.*TUSER contains X");
		end
		beat({16'hxxxx, 16'hCAFE}, {4'bxxxx, 4'b0110}, 4'b0011, 4'b0011);

		// B. X on the TDATA lanes of the position bytes 2 and 3
		if(check_all) expect_errors(2, "AXIS_MON/XZ_CHECK.*TDATA contains X");
		beat({16'hxxxx, 16'hCAFE}, 8'b1001_0110, 4'b1111, 4'b0011);

		// B2. X on the TUSER bits of the position byte 3
		expect_errors(2, "AXIS_MON/XZ_CHECK.*TUSER contains X");
		beat(32'hCAFE_CAFE, {2'bxx, 6'b01_0110}, 4'b1111, 4'b0111);

		// C. X on the TDATA lane of the data byte 1
		expect_errors(2, "AXIS_MON/XZ_CHECK.*TDATA contains X");
		beat({16'hCAFE, 8'hxx, 8'h01}, 8'b1001_0110, 4'b1111, 4'b1111);
`endif

		// D. the lanes of the null bytes 2 and 3 change while the beat waits
		if(check_all)
		begin
			expect_errors(2, "AXIS_MON/STABILITY.*TDATA changed");
			expect_errors(2, "AXIS_MON/STABILITY.*TUSER changed");
		end
		waiting_beat(32'hAAAA_BEEF, 32'h5555_BEEF, 8'b1010_0110, 8'b0101_0110, 4'b0011, 4'b0011);

		// E. the lane of the data byte 0 changes while the beat waits
		expect_errors(2, "AXIS_MON/STABILITY.*TDATA changed");
		waiting_beat(32'h1234_5678, 32'h1234_56FF, 8'b1001_0110, 8'b1001_0110, 4'b1111, 4'b1111);

`ifndef VERILATOR
		// F. X on the lane of the data byte 1 through the whole wait. The X/Z
		//    reports come once per cycle from each monitor, so they are counted.
		uvm_report_cb::add(null, xz_catcher);
		waiting_beat({16'hCAFE, 8'hxx, 8'h01}, {16'hCAFE, 8'hxx, 8'h01}, 8'b1001_0110, 8'b1001_0110, 4'b1111, 4'b1111);
		uvm_report_cb::delete(null, xz_catcher);
		if(xz_catcher.caught < 8)
			`uvm_error("LANES_TEST", $sformatf("X on a data byte through a wait of 4 cycles or more gave %0d AXIS_MON/XZ_CHECK reports from the two monitors", xz_catcher.caught))
`endif

		repeat(4) @(tx_vif.master_cb);
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_undefined_lanes_test


// The same traffic with check_undefined_data_lanes = 1 on both agents: the
// checks cover every lane, so the lanes of null bytes and position bytes
// give the errors too.
class ovip_axi_stream_undefined_lanes_checked_test extends ovip_axi_stream_undefined_lanes_test;
	`uvm_component_utils(ovip_axi_stream_undefined_lanes_checked_test)

	function new(string name = "ovip_axi_stream_undefined_lanes_checked_test", uvm_component parent);
		super.new(name, parent);
		check_all = 1;
	endfunction
endclass : ovip_axi_stream_undefined_lanes_checked_test

`endif
