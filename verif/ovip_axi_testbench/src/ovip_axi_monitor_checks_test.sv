// Scripted bus traffic on two passive agents, for the checks of the monitor
// that the traffic of the VIP's own drivers does not reach. The test drives
// the wires of both interfaces through their clocking blocks: one handshake
// per call of aw(), w(), b(), ar() and r(), or signal by signal where a
// scenario needs a stalled or an early VALID. Both monitors see the same bus,
// so every error is expected twice. The agents carry the tags M and S, and an
// expected error names its monitor by the tag in front of the message ID.

// What a monitor writes to analysis_port_cont when a transaction starts: the
// item has its type and its first phase in it at that moment.
class ovip_axi_cont_port_checker extends uvm_subscriber #(ovip_axi_trans);
	int num_writes;
	int num_reads;

	`uvm_component_utils(ovip_axi_cont_port_checker)

	function new(string name = "ovip_axi_cont_port_checker", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	function void write(ovip_axi_trans t);
		if(t.tr_type == OVIP_AXI_WRITE_TRANS)
		begin
			num_writes++;
			if(!t.valid_address_phase && t.burst_index == 0)
				`uvm_error("MON_CHECKS", $sformatf("analysis_port_cont got a write with no address and no W beat: %s", t.convert2string()))
		end
		else
		begin
			num_reads++;
			if(!t.valid_address_phase)
				`uvm_error("MON_CHECKS", $sformatf("analysis_port_cont got a read with no address: %s", t.convert2string()))
		end
	endfunction : write
endclass : ovip_axi_cont_port_checker


class ovip_axi_monitor_checks_base_test extends ovip_axi_base_test;

	// one on the analysis_port_cont of each monitor
	ovip_axi_cont_port_checker m_cont_checker;
	ovip_axi_cont_port_checker s_cont_checker;

	`uvm_component_utils(ovip_axi_monitor_checks_base_test)

	function new(string name = "ovip_axi_monitor_checks_base_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI4;
		master_cfg.agent_tag = "M";
		slave_cfg.agent_tag  = "S";
		// no transaction watchdog: 0 turns it off
		master_cfg.tr_timeout_us = 0;
		slave_cfg.tr_timeout_us  = 0;
		// AxCACHE is on the bus
		master_cfg.awcache_en = 1;
		slave_cfg.awcache_en  = 1;
		master_cfg.arcache_en = 1;
		slave_cfg.arcache_en  = 1;
		// the two monitors report in an order that the simulator picks
		custom_report_server.in_order = 0;
		m_cont_checker = ovip_axi_cont_port_checker::type_id::create("m_cont_checker", this);
		s_cont_checker = ovip_axi_cont_port_checker::type_id::create("s_cont_checker", this);
	endfunction : build_phase

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		master_agent.mon.analysis_port_cont.connect(m_cont_checker.analysis_export);
		slave_agent.mon.analysis_port_cont.connect(s_cont_checker.analysis_export);
	endfunction : connect_phase

	// No super.reset_phase: it waits for the reset release, and the wires are
	// driven to their idle values before it, at time 0.
	task reset_phase(uvm_phase phase);
		phase.raise_objection(this);
		drive_idle();
		phase.drop_objection(this);
	endtask : reset_phase

	// No slave sequence: the slave agent is passive.
	task run_phase(uvm_phase phase);
	endtask : run_phase

	// Every wire of both interfaces at zero.
	task drive_idle();
		master_vif.master_cb.awid     <= 0;
		master_vif.master_cb.awaddr   <= 0;
		master_vif.master_cb.awlen    <= 0;
		master_vif.master_cb.awsize   <= 0;
		master_vif.master_cb.awburst  <= 0;
		master_vif.master_cb.awlock   <= 0;
		master_vif.master_cb.awcache  <= 0;
		master_vif.master_cb.awprot   <= 0;
		master_vif.master_cb.awqos    <= 0;
		master_vif.master_cb.awregion <= 0;
		master_vif.master_cb.awuser   <= 0;
		master_vif.master_cb.awvalid  <= 0;
		master_vif.master_cb.wid      <= 0;
		master_vif.master_cb.wdata    <= 0;
		master_vif.master_cb.wstrb    <= 0;
		master_vif.master_cb.wlast    <= 0;
		master_vif.master_cb.wuser    <= 0;
		master_vif.master_cb.wvalid   <= 0;
		master_vif.master_cb.bready   <= 0;
		master_vif.master_cb.arid     <= 0;
		master_vif.master_cb.araddr   <= 0;
		master_vif.master_cb.arlen    <= 0;
		master_vif.master_cb.arsize   <= 0;
		master_vif.master_cb.arburst  <= 0;
		master_vif.master_cb.arlock   <= 0;
		master_vif.master_cb.arcache  <= 0;
		master_vif.master_cb.arprot   <= 0;
		master_vif.master_cb.arqos    <= 0;
		master_vif.master_cb.arregion <= 0;
		master_vif.master_cb.aruser   <= 0;
		master_vif.master_cb.arvalid  <= 0;
		master_vif.master_cb.rready   <= 0;
		slave_vif.slave_cb.awready    <= 0;
		slave_vif.slave_cb.wready     <= 0;
		slave_vif.slave_cb.bid        <= 0;
		slave_vif.slave_cb.bresp      <= 0;
		slave_vif.slave_cb.buser      <= 0;
		slave_vif.slave_cb.bvalid     <= 0;
		slave_vif.slave_cb.arready    <= 0;
		slave_vif.slave_cb.rid        <= 0;
		slave_vif.slave_cb.rdata      <= 0;
		slave_vif.slave_cb.rresp      <= 0;
		slave_vif.slave_cb.rlast      <= 0;
		slave_vif.slave_cb.ruser      <= 0;
		slave_vif.slave_cb.rvalid     <= 0;
	endtask : drive_idle

	// `n` clock cycles.
	task cyc(int n = 1);
		repeat(n) @(master_vif.master_cb);
	endtask : cyc

	// The payload of each channel, without its VALID.
	task set_aw(ovip_axi_id_t id, ovip_axi_addr_t addr, bit [7:0] len = 0, ovip_axi_size_t size = OVIP_AXI_SIZE_8B, ovip_axi_burst_t burst = OVIP_AXI_BURST_INCR);
		master_vif.master_cb.awid    <= id;
		master_vif.master_cb.awaddr  <= addr;
		master_vif.master_cb.awlen   <= len;
		master_vif.master_cb.awsize  <= size;
		master_vif.master_cb.awburst <= burst;
	endtask : set_aw

	task set_w(ovip_axi_id_t id, ovip_axi_data_t data, ovip_axi_strb_t strb, bit last);
		master_vif.master_cb.wid   <= id;
		master_vif.master_cb.wdata <= data;
		master_vif.master_cb.wstrb <= strb;
		master_vif.master_cb.wlast <= last;
	endtask : set_w

	task set_b(ovip_axi_id_t id, ovip_axi_resp_t resp = OVIP_AXI_RESP_OKAY);
		slave_vif.slave_cb.bid   <= id;
		slave_vif.slave_cb.bresp <= resp;
	endtask : set_b

	task set_ar(ovip_axi_id_t id, ovip_axi_addr_t addr, bit [7:0] len = 0, ovip_axi_size_t size = OVIP_AXI_SIZE_8B, ovip_axi_burst_t burst = OVIP_AXI_BURST_INCR);
		master_vif.master_cb.arid    <= id;
		master_vif.master_cb.araddr  <= addr;
		master_vif.master_cb.arlen   <= len;
		master_vif.master_cb.arsize  <= size;
		master_vif.master_cb.arburst <= burst;
	endtask : set_ar

	task set_r(ovip_axi_id_t id, ovip_axi_data_t data, bit last, ovip_axi_resp_t resp = OVIP_AXI_RESP_OKAY);
		slave_vif.slave_cb.rid   <= id;
		slave_vif.slave_cb.rdata <= data;
		slave_vif.slave_cb.rresp <= resp;
		slave_vif.slave_cb.rlast <= last;
	endtask : set_r

	// One handshake of each channel: VALID and READY high for one cycle. The
	// monitors sample it on the clock edge at which the task returns.
	task aw(ovip_axi_id_t id, ovip_axi_addr_t addr, bit [7:0] len = 0, ovip_axi_size_t size = OVIP_AXI_SIZE_8B, ovip_axi_burst_t burst = OVIP_AXI_BURST_INCR);
		set_aw(id, addr, len, size, burst);
		master_vif.master_cb.awvalid <= 1;
		slave_vif.slave_cb.awready   <= 1;
		cyc();
		master_vif.master_cb.awvalid <= 0;
		slave_vif.slave_cb.awready   <= 0;
	endtask : aw

	task w(ovip_axi_id_t id, ovip_axi_data_t data, ovip_axi_strb_t strb, bit last);
		set_w(id, data, strb, last);
		master_vif.master_cb.wvalid <= 1;
		slave_vif.slave_cb.wready   <= 1;
		cyc();
		master_vif.master_cb.wvalid <= 0;
		slave_vif.slave_cb.wready   <= 0;
	endtask : w

	task b(ovip_axi_id_t id, ovip_axi_resp_t resp = OVIP_AXI_RESP_OKAY);
		set_b(id, resp);
		slave_vif.slave_cb.bvalid   <= 1;
		master_vif.master_cb.bready <= 1;
		cyc();
		slave_vif.slave_cb.bvalid   <= 0;
		master_vif.master_cb.bready <= 0;
	endtask : b

	task ar(ovip_axi_id_t id, ovip_axi_addr_t addr, bit [7:0] len = 0, ovip_axi_size_t size = OVIP_AXI_SIZE_8B, ovip_axi_burst_t burst = OVIP_AXI_BURST_INCR);
		set_ar(id, addr, len, size, burst);
		master_vif.master_cb.arvalid <= 1;
		slave_vif.slave_cb.arready   <= 1;
		cyc();
		master_vif.master_cb.arvalid <= 0;
		slave_vif.slave_cb.arready   <= 0;
	endtask : ar

	task r(ovip_axi_id_t id, ovip_axi_data_t data, bit last, ovip_axi_resp_t resp = OVIP_AXI_RESP_OKAY);
		set_r(id, data, last, resp);
		slave_vif.slave_cb.rvalid   <= 1;
		master_vif.master_cb.rready <= 1;
		cyc();
		slave_vif.slave_cb.rvalid   <= 0;
		master_vif.master_cb.rready <= 0;
	endtask : r

	// A reset of `n` clock cycles. ARESETn rises right after a clock edge, and
	// the task returns there: what the caller drives next is on the wires on
	// the first clock edge with ARESETn high.
	task reset(int n = 3);
		if(!uvm_hdl_force("tb.rst_n", 1'b0)) `uvm_fatal("MON_CHECKS", "uvm_hdl_force(tb.rst_n) failed")
		cyc(n);
		if(!uvm_hdl_force("tb.rst_n", 1'b1)) `uvm_fatal("MON_CHECKS", "uvm_hdl_force(tb.rst_n) failed")
	endtask : reset

	// Expects the error `re` once from each monitor. `re` is a regular
	// expression that starts at the message ID, after the tag of the agent.
	function void expect_error(string re);
		custom_report_server.expected_errors.push_back({"\\[M/", re});
		custom_report_server.expected_errors.push_back({"\\[S/", re});
	endfunction : expect_error

	// Ends a scenario: the monitors see `n` more cycles, then every expected
	// error that did not fire is reported.
	task scenario_end(string name, int n = 4);
		string missing[$];
		cyc(n);
		missing = custom_report_server.expected_errors;
		custom_report_server.expected_errors.delete();
		foreach(missing[ii])
			`uvm_error("MON_CHECKS", $sformatf("%s: an expected error did not fire: %s", name, missing[ii]))
		`uvm_info("MON_CHECKS", $sformatf("------------ %s: done ------------", name), UVM_LOW)
	endtask : scenario_end

endclass : ovip_axi_monitor_checks_base_test


class ovip_axi_monitor_checks_test extends ovip_axi_monitor_checks_base_test;

	`uvm_component_utils(ovip_axi_monitor_checks_test)

	function new(string name = "ovip_axi_monitor_checks_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	// The message IDs of the stability check and of the strobe check of a beat
	// carry the tag of their agent.
	task scen_message_tags();
		// AWID changes under a stalled AWVALID, then AWVALID falls with no handshake
		expect_error("AXI_MON/STABILITY_CHECK\\] Signal AWID was changed before being sampled");
		expect_error("AXI_MON/VALID_DEASSERTED\\] AWVALID was de-asserted before the transfer was sampled");
		set_aw(1, 'h100);
		master_vif.master_cb.awvalid <= 1;
		cyc();
		master_vif.master_cb.awid <= 2;
		cyc();
		master_vif.master_cb.awvalid <= 0;
		cyc(2);

		// a 1-byte write at lane 0 with every strobe high
		expect_error("AXI_MON/INVALID_WSTRB\\] invalid wstrb on beat 0");
		aw(1, 'h100, 0, OVIP_AXI_SIZE_1B);
		w(1, 'hAB, 'hFF, 1);
		b(1);
		scenario_end("message tags");
	endtask : scen_message_tags

	// The stability check of WDATA and RDATA covers the defined bytes: the
	// WDATA bytes whose WSTRB bit is high, and the RDATA lanes that the beat
	// uses. With cfg.check_undefined_data_lanes it covers the whole bus.
	task scen_undefined_data_lanes();
		for(int whole_bus = 0; whole_bus < 2; whole_bus++)
		begin
			master_cfg.check_undefined_data_lanes = whole_bus;
			slave_cfg.check_undefined_data_lanes  = whole_bus;

			// A write beat with WSTRB 0x01 waits for WREADY. First byte 3
			// changes, which has a low strobe, then byte 0.
			if(whole_bus) expect_error("AXI_MON/STABILITY_CHECK\\] Signal WDATA was changed before being sampled");
			aw(1, 'h100);
			set_w(1, 'h11223344, 'h01, 1);
			master_vif.master_cb.wvalid <= 1;
			cyc();
			master_vif.master_cb.wdata <= 'h55223344;
			cyc(2);
			expect_error("AXI_MON/STABILITY_CHECK\\] Signal WDATA was changed before being sampled");
			master_vif.master_cb.wdata <= 'h55223366;
			cyc();
			slave_vif.slave_cb.wready <= 1;
			cyc();
			master_vif.master_cb.wvalid <= 0;
			slave_vif.slave_cb.wready   <= 0;
			b(1);

			// A read beat of one byte at lane 0 waits for RREADY. First lane 3
			// changes, which the beat does not use, then lane 0.
			if(whole_bus) expect_error("AXI_MON/STABILITY_CHECK\\] Signal RDATA was changed before being sampled");
			ar(2, 'h100, 0, OVIP_AXI_SIZE_1B);
			set_r(2, 'h11223344, 1);
			slave_vif.slave_cb.rvalid <= 1;
			cyc();
			slave_vif.slave_cb.rdata <= 'h55223344;
			cyc(2);
			expect_error("AXI_MON/STABILITY_CHECK\\] Signal RDATA was changed before being sampled");
			slave_vif.slave_cb.rdata <= 'h55223366;
			cyc();
			master_vif.master_cb.rready <= 1;
			cyc();
			slave_vif.slave_cb.rvalid   <= 0;
			master_vif.master_cb.rready <= 0;
			scenario_end($sformatf("undefined data lanes, check_undefined_data_lanes = %0d", whole_bus));
		end
		master_cfg.check_undefined_data_lanes = 0;
		slave_cfg.check_undefined_data_lanes  = 0;
	endtask : scen_undefined_data_lanes

	// The count of outstanding writes after a write response that no write
	// asked for, and the limit that the total-limit message prints. The test
	// sets the limits of the two monitors while it runs.
	task scen_outstanding_count();
		// a BRESP with no write, while a limit of 4 writes is set: the one
		// error of the response, and no OUTSTANDING_EXCEED on the traffic after it
		master_cfg.num_outstanding_wr_transactions = 4;
		slave_cfg.num_outstanding_wr_transactions  = 4;
		expect_error("AXI_MON/BRESP\\] BVALID is high for ID 0x5, and no write with this ID had its AW and its last W beat accepted on an earlier clock edge");
		b(5);
		cyc(2);
		ar(2, 'h100);
		r(2, 'h1, 1);
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		scenario_end("outstanding count after an unexpected BRESP");
		master_cfg.num_outstanding_wr_transactions = 0;
		slave_cfg.num_outstanding_wr_transactions  = 0;

		// two reads outstanding, with a total limit of 1 and a read limit of 7:
		// the message names the total limit
		master_cfg.num_outstanding_transactions    = 1;
		slave_cfg.num_outstanding_transactions     = 1;
		master_cfg.num_outstanding_rd_transactions = 7;
		slave_cfg.num_outstanding_rd_transactions  = 7;
		expect_error("AXI_MON/OUTSTANDING_EXCEED\\] Total number of outstanding transactions \\(2\\) exceeded the configured limit \\(1\\)");
		ar(1, 'h100);
		ar(2, 'h200);
		r(1, 'h1, 1);
		r(2, 'h2, 1);
		scenario_end("total limit in the message");
		master_cfg.num_outstanding_transactions    = 0;
		slave_cfg.num_outstanding_transactions     = 0;
		master_cfg.num_outstanding_rd_transactions = 0;
		slave_cfg.num_outstanding_rd_transactions  = 0;
	endtask : scen_outstanding_count

	// A write and a read with one beat more than AxLEN+1. xLAST is missing on
	// the beat where AxLEN puts it, and comes one beat late: two errors, and
	// the first names AxLEN with its value. The same for a write whose data
	// starts before its address: there the first error comes at the AW.
	task scen_beat_count();
		// the address first
		expect_error("AXI_MON/XLAST_MISSING\\] Write: Missing xLAST: The expected xLAST assertion on transfer #2 \\(as per AxLEN=1\\) was not observed");
		expect_error("AXI_MON/XLAST_POSITION\\] Write: xLAST was asserted on transfer #3, but the address phase AxLEN indicates it should be on transfer #2");
		aw(1, 'h100, 1);
		w(1, 'h1, 'hFF, 0);
		w(1, 'h2, 'hFF, 0);
		w(1, 'h3, 'hFF, 1);
		b(1);
		expect_error("AXI_MON/XLAST_MISSING\\] Read: Missing xLAST: The expected xLAST assertion on transfer #2 \\(as per AxLEN=1\\) was not observed");
		expect_error("AXI_MON/XLAST_POSITION\\] Read: xLAST was asserted on transfer #3, but the address phase AxLEN indicates it should be on transfer #2");
		ar(2, 'h100, 1);
		r(2, 'h1, 0);
		r(2, 'h2, 0);
		r(2, 'h3, 1);
		scenario_end("beat count, the address first");

		// data before address: two beats, the AW with an AWLEN of 1, a third beat with WLAST
		expect_error("AXI_MON/XLAST_MISSING\\] Write: Missing xLAST: The expected xLAST assertion on transfer #2 \\(as per AxLEN=1\\) was not observed");
		expect_error("AXI_MON/XLAST_POSITION\\] Write: xLAST was asserted on transfer #3, but the address phase AxLEN indicates it should be on transfer #2");
		w(1, 'h1, 'hFF, 0);
		w(1, 'h2, 'hFF, 0);
		aw(1, 'h100, 1);
		w(1, 'h3, 'hFF, 1);
		b(1);
		scenario_end("beat count, data before address");
	endtask : scen_beat_count

	// BVALID and RVALID against the handshakes they depend on (spec A3.3.1).
	// A VALID that is high too early is reported on its first cycle, also
	// when its handshake comes late enough. A response on the clock edge
	// after the handshake it depends on is legal.
	task scen_early_response();
		// BVALID rises two cycles before the WLAST handshake. The B handshake is after it.
		expect_error("AXI_MON/BRESP\\] BVALID is high for ID 0x1, and no write with this ID had its AW and its last W beat accepted on an earlier clock edge");
		aw(1, 'h100);
		set_w(1, 'h1, 'hFF, 1);
		master_vif.master_cb.wvalid <= 1;
		set_b(1);
		slave_vif.slave_cb.bvalid <= 1;
		cyc(2);
		slave_vif.slave_cb.wready <= 1;
		cyc();
		master_vif.master_cb.wvalid <= 0;
		slave_vif.slave_cb.wready   <= 0;
		master_vif.master_cb.bready <= 1;
		cyc();
		slave_vif.slave_cb.bvalid   <= 0;
		master_vif.master_cb.bready <= 0;
		scenario_end("BVALID before the last W beat");

		// RVALID rises two cycles before the AR handshake. The R handshake is after it.
		expect_error("AXI_MON/RDATA\\] RVALID is high for ID 0x2, and no read with this ID had its AR accepted on an earlier clock edge");
		set_r(2, 'h1, 1);
		slave_vif.slave_cb.rvalid <= 1;
		cyc(2);
		ar(2, 'h100);
		master_vif.master_cb.rready <= 1;
		cyc();
		slave_vif.slave_cb.rvalid   <= 0;
		master_vif.master_cb.rready <= 0;
		scenario_end("RVALID before the AR handshake");

		// The B handshake on the clock edge of the WLAST handshake: an error,
		// and the response is dropped. A second response, one cycle later,
		// ends the write.
		expect_error("AXI_MON/BRESP\\] BVALID is high for ID 0x1, and no write with this ID had its AW and its last W beat accepted on an earlier clock edge");
		aw(1, 'h100);
		fork
			w(1, 'h1, 'hFF, 1);
			b(1);
		join
		b(1);
		scenario_end("B handshake on the edge of the last W beat");

		// The R handshake on the clock edge of the AR handshake: an error,
		// and the beat is dropped. A second beat, one cycle later, ends the read.
		expect_error("AXI_MON/RDATA\\] RVALID is high for ID 0x2, and no read with this ID had its AR accepted on an earlier clock edge");
		fork
			ar(2, 'h100);
			r(2, 'h1, 1);
		join
		r(2, 'h1, 1);
		scenario_end("R handshake on the edge of the AR handshake");

		// Legal: BVALID and RVALID high on the first clock edge after the
		// handshake they depend on, with the data before the address too.
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		w(1, 'h2, 'hFF, 1);
		aw(1, 'h200);
		b(1);
		ar(2, 'h100, 1);
		r(2, 'h1, 0);
		r(2, 'h2, 1);
		scenario_end("responses right after their handshakes");
	endtask : scen_early_response

	// The exit from reset (spec A3.1.2, Figure A3-1). A VALID that is high on
	// the first clock edge with ARESETn high is an error, and a handshake on
	// that edge still counts: the transfers below complete.
	task scen_reset_exit();
		// the AW handshake on the first edge after the reset
		reset();
		expect_error("AXI_MON/VALID_AT_RESET_EXIT\\] Signal AWVALID is high on the first rising clock edge after reset");
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		scenario_end("AW handshake on the first edge after reset");

		// ARVALID and WVALID high on the first edge after the reset, with
		// their READY one cycle later
		reset();
		expect_error("AXI_MON/VALID_AT_RESET_EXIT\\] Signal ARVALID is high on the first rising clock edge after reset");
		expect_error("AXI_MON/VALID_AT_RESET_EXIT\\] Signal WVALID is high on the first rising clock edge after reset");
		set_ar(2, 'h100);
		master_vif.master_cb.arvalid <= 1;
		set_w(1, 'h1, 'hFF, 1);
		master_vif.master_cb.wvalid  <= 1;
		cyc();
		slave_vif.slave_cb.arready <= 1;
		slave_vif.slave_cb.wready  <= 1;
		cyc();
		master_vif.master_cb.arvalid <= 0;
		master_vif.master_cb.wvalid  <= 0;
		slave_vif.slave_cb.arready   <= 0;
		slave_vif.slave_cb.wready    <= 0;
		r(2, 'h1, 1);
		aw(1, 'h100);
		b(1);
		scenario_end("ARVALID and WVALID on the first edge after reset");

		// legal: the VALIDs rise on the first edge after the reset, so they
		// are high from the second one
		reset();
		cyc();
		fork
			aw(1, 'h100);
			w(1, 'h1, 'hFF, 1);
			ar(2, 'h100);
		join
		b(1);
		r(2, 'h1, 1);
		scenario_end("VALID from the second edge after reset");
	endtask : scen_reset_exit

	// AXI4: an AxCACHE value that Table A4-5 of the spec does not list is
	// reserved. A write and a read with such a value, then with a legal one.
	task scen_axcache();
		expect_error("AXI_MON/AXCACHE_RESERVED\\] AWCACHE=0b0100 is a reserved value on AXI4");
		master_vif.master_cb.awcache <= 4'b0100;
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		expect_error("AXI_MON/AXCACHE_RESERVED\\] ARCACHE=0b1001 is a reserved value on AXI4");
		master_vif.master_cb.arcache <= 4'b1001;
		ar(2, 'h100);
		r(2, 'h1, 1);
		scenario_end("reserved AxCACHE");

		master_vif.master_cb.awcache <= 4'b1010;
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		master_vif.master_cb.arcache <= 4'b0110;
		ar(2, 'h100);
		r(2, 'h1, 1);
		master_vif.master_cb.awcache <= 0;
		master_vif.master_cb.arcache <= 0;
		scenario_end("legal AxCACHE");
	endtask : scen_axcache

	// analysis_port_cont gets each transaction once, when it starts, with its
	// type and its first phase (the checkers test every item of the test). A
	// write with the address first, a write with the data first and a read:
	// two writes and one read arrive on the port of each monitor.
	task scen_cont_port();
		int m_writes = m_cont_checker.num_writes, m_reads = m_cont_checker.num_reads;
		int s_writes = s_cont_checker.num_writes, s_reads = s_cont_checker.num_reads;
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		w(1, 'h2, 'hFF, 1);
		aw(1, 'h200);
		b(1);
		ar(2, 'h100);
		r(2, 'h1, 1);
		if(m_cont_checker.num_writes - m_writes != 2 || m_cont_checker.num_reads - m_reads != 1)
			`uvm_error("MON_CHECKS", $sformatf("analysis_port_cont of the master monitor got %0d writes and %0d reads, expected 2 and 1",
				m_cont_checker.num_writes - m_writes, m_cont_checker.num_reads - m_reads))
		if(s_cont_checker.num_writes - s_writes != 2 || s_cont_checker.num_reads - s_reads != 1)
			`uvm_error("MON_CHECKS", $sformatf("analysis_port_cont of the slave monitor got %0d writes and %0d reads, expected 2 and 1",
				s_cont_checker.num_writes - s_writes, s_cont_checker.num_reads - s_reads))
		scenario_end("analysis_port_cont");
	endtask : scen_cont_port

	// What is left on the bus when the test ends: a read with no data, a
	// write with no data and a write with no response. The monitors report
	// them in report_phase, with the tag of their agent. This is the last
	// scenario of the test.
	task scen_incomplete_at_end();
		aw(1, 'h100);
		w(1, 'h11, 'hFF, 1);
		aw(2, 'h200);
		ar(3, 'h300);
		cyc(4);
		expect_error("AXI_MON/INCOMPLETE_RD_TRANS\\] Transactions did not complete before the test was terminated");
		expect_error("AXI_MON/INCOMPLETE_WR_TRANS\\] Transactions did not complete before the test was terminated");
		expect_error("AXI_MON/INCOMPLETE_WR_TRANS\\] Transactions did not complete\\(missing response\\) before the test was terminated");
	endtask : scen_incomplete_at_end

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		cyc(10); // past the reset of tb.sv

		scen_message_tags();
		scen_undefined_data_lanes();
		scen_outstanding_count();
		scen_beat_count();
		scen_early_response();
		scen_reset_exit();
		scen_axcache();
		scen_cont_port();
		scen_incomplete_at_end();

		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_monitor_checks_test


// The scenarios that need AXI3: WID is on the bus, so the W beats of several
// writes are told apart by their ID.
class ovip_axi3_monitor_checks_test extends ovip_axi_monitor_checks_base_test;

	`uvm_component_utils(ovip_axi3_monitor_checks_test)

	function new(string name = "ovip_axi3_monitor_checks_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI3;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI3;
	endfunction : build_phase

	// All the data of a write and its response before its address. AXI3
	// permits it. The monitor expects the AW handshake first, as on AXI4,
	// and its message says that this is stricter than AXI3. The response
	// is dropped, and a second one after the AW ends the write.
	task scen_response_before_address();
		expect_error("AXI_MON/BRESP\\] BVALID is high for ID 0x2, and no write with this ID had its AW and its last W beat accepted on an earlier clock edge.*stricter than AXI3 requires");
		w(2, 'h1, 'hFF, 1);
		b(2);
		aw(2, 'h100);
		b(2);
		scenario_end("response before the address");
	endtask : scen_response_before_address

	// AXI3 write data order (spec A5.3.3): the first W beat of each write
	// comes in the order of the AW handshakes. The beats after the first may
	// interleave, and a first W beat may come before its own AW.
	task scen_write_data_order();
		master_cfg.wr_interleave_depth = 2;
		slave_cfg.wr_interleave_depth  = 2;

		// legal: two writes interleaved, the first beats in AW order
		aw(1, 'h100, 1);
		aw(2, 'h200, 1);
		w(1, 'h10, 'hFF, 0);
		w(2, 'h20, 'hFF, 0);
		w(1, 'h11, 'hFF, 1);
		w(2, 'h21, 'hFF, 1);
		b(1);
		b(2);
		// legal: the first beat of write 1 before its AW, then write 2 after it
		w(1, 'h10, 'hFF, 0);
		aw(1, 'h100, 1);
		aw(2, 'h200);
		w(1, 'h11, 'hFF, 1);
		w(2, 'h20, 'hFF, 1);
		b(1);
		b(2);
		// legal: the data of two writes, interleaved, before both AWs
		w(1, 'h10, 'hFF, 0);
		w(2, 'h20, 'hFF, 1);
		w(1, 'h11, 'hFF, 1);
		aw(1, 'h100, 1);
		aw(2, 'h200);
		b(1);
		b(2);
		scenario_end("write data order, legal");

		// the first W beat of write 2 before the first W beat of write 1,
		// whose AW came first
		expect_error("AXI_MON/WDATA_OOO\\] The first W beat of the write with ID 0x2 came before the first W beat of 1 write\\(s\\) whose AW came earlier");
		aw(1, 'h100);
		aw(2, 'h200);
		w(2, 'h20, 'hFF, 1);
		w(1, 'h10, 'hFF, 1);
		b(2);
		b(1);
		scenario_end("write data order, first W beat ahead of an older AW");

		// the same with the AW of write 2 still to come
		expect_error("AXI_MON/WDATA_OOO\\] The first W beat of the write with ID 0x2 came before the first W beat of 1 write\\(s\\) whose AW came earlier");
		aw(1, 'h100);
		w(2, 'h20, 'hFF, 1);
		aw(2, 'h200);
		w(1, 'h10, 'hFF, 1);
		b(2);
		b(1);
		scenario_end("write data order, first W beat with no AW ahead of an older AW");

		// two writes with the data first, and their AWs in the other order
		expect_error("AXI_MON/WDATA_OOO\\] The AW of the write with ID 0x2 came before the AW of 1 write\\(s\\) whose first W beat came earlier");
		w(1, 'h10, 'hFF, 1);
		w(2, 'h20, 'hFF, 1);
		aw(2, 'h200);
		aw(1, 'h100);
		b(2);
		b(1);
		scenario_end("write data order, AWs in another order than the first W beats");

		// the data of write 2 first, then the AW of write 1, which has no data yet
		expect_error("AXI_MON/WDATA_OOO\\] The AW of the write with ID 0x1 came before the AW of 1 write\\(s\\) whose first W beat came earlier");
		w(2, 'h20, 'hFF, 1);
		aw(1, 'h100);
		aw(2, 'h200);
		w(1, 'h10, 'hFF, 1);
		b(2);
		b(1);
		scenario_end("write data order, AW ahead of an older first W beat");

		master_cfg.wr_interleave_depth = 1;
		slave_cfg.wr_interleave_depth  = 1;
	endtask : scen_write_data_order

	// The reserved AxCACHE values of AXI4 are not checked on AXI3: a write
	// and a read with AxCACHE 0b0100 are clean.
	task scen_axcache();
		master_vif.master_cb.awcache <= 4'b0100;
		aw(1, 'h100);
		w(1, 'h1, 'hFF, 1);
		b(1);
		master_vif.master_cb.arcache <= 4'b0100;
		ar(2, 'h100);
		r(2, 'h1, 1);
		master_vif.master_cb.awcache <= 0;
		master_vif.master_cb.arcache <= 0;
		scenario_end("AxCACHE on AXI3");
	endtask : scen_axcache

	// What is left on the bus when the test ends: the data of a write with
	// no address. The monitors report it in report_phase, with the tag of
	// their agent. This is the last scenario of the test.
	task scen_incomplete_at_end();
		w(3, 'h33, 'hFF, 1);
		cyc(4);
		expect_error("AXI_MON/INCOMPLETE_WR_TRANS\\] Transactions did not complete\\(missing address phase\\) before the test was terminated");
	endtask : scen_incomplete_at_end

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		cyc(10); // past the reset of tb.sv

		scen_response_before_address();
		scen_axcache();
		scen_write_data_order();
		scen_incomplete_at_end();

		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi3_monitor_checks_test
