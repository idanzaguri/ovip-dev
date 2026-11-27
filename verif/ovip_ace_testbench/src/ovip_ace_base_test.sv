`ifndef OVIP_ACE_BASE_TEST__SV
`define OVIP_ACE_BASE_TEST__SV

// Subscriber collecting reconstructed initiating transactions on analysis_port.
class ovip_ace_trans_sub extends uvm_subscriber#(ovip_axi_trans);
	`uvm_component_utils(ovip_ace_trans_sub)
	ovip_axi_trans raw_q[$];
	ovip_ace_trans q[$];

	function new(string name = "ovip_ace_trans_sub", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	function void write(ovip_axi_trans t);
		ovip_ace_trans ace_tr;
		raw_q.push_back(t);
		if($cast(ace_tr, t)) q.push_back(ace_tr);
	endfunction
endclass : ovip_ace_trans_sub


// Subscriber collecting reconstructed snoop transactions on snoop_analysis_port.
class ovip_ace_snoop_sub extends uvm_subscriber#(ovip_ace_trans);
	`uvm_component_utils(ovip_ace_snoop_sub)
	ovip_ace_trans q[$];

	function new(string name = "ovip_ace_snoop_sub", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	function void write(ovip_ace_trans t);
		q.push_back(t);
	endfunction
endclass : ovip_ace_snoop_sub


// Common base for every ovip_ace_testbench test:
//   - builds master_agent and slave_agent on tb.ace_if (both default ACTIVE,
//     OVIP_ACE_PROFILE_ACE, 8B bus, 64B cache line, 32-bit addr/acaddr, 64-bit
//     cddata); subclasses override is_master_active, is_slave_active or
//     default_profile in new(), or tweak master_cfg / slave_cfg in build_phase
//   - backs an active slave with ovip_mem + ovip_ace_base_slave_sequence
//   - installs ovip_ace_expected_errors_report_server (unmatched patterns fail
//     in final_phase as ACE_TEST/MISSING_EXP_ERROR)
//   - records initiating transactions in master_log / slave_log and snoops in
//     master_snoop_log / slave_snoop_log
//   - provides wire-level idle and transfer helpers when agents are UVM_PASSIVE
class ovip_ace_base_test extends uvm_test;
	ovip_ace_expected_errors_report_server custom_report_server;

	ovip_ace_agent_config        master_cfg;
	ovip_ace_agent_config        slave_cfg;
	ovip_ace_agent               master_agent;
	ovip_ace_agent               slave_agent;
	ovip_mem                     mem;
	ovip_ace_base_slave_sequence slave_seq;

	ovip_ace_trans_sub master_log;
	ovip_ace_trans_sub slave_log;
	ovip_ace_snoop_sub master_snoop_log;
	ovip_ace_snoop_sub slave_snoop_log;

	virtual ovip_ace_agent_if master_vif;
	virtual ovip_ace_agent_if slave_vif;

	uvm_active_passive_enum is_master_active;
	uvm_active_passive_enum is_slave_active;
	ovip_ace_profile_t      default_profile;
	int                     checks;

	`uvm_component_utils(ovip_ace_base_test)

	function new(string name = "ovip_ace_base_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_ACTIVE;
		is_slave_active  = UVM_ACTIVE;
		default_profile  = OVIP_ACE_PROFILE_ACE;
		checks           = 0;
	endfunction : new

	virtual function void configure_default(ovip_ace_agent_config cfg, ovip_agent_dir_t side, uvm_active_passive_enum active);
		cfg.agent_type      = side;
		cfg.is_active       = active;
		cfg.profile         = default_profile;
		cfg.protocol_type   = OVIP_PROTOCOL_ACE;
		cfg.bus_width       = OVIP_AXI_BUS_WIDTH_8B;
		cfg.addr_width      = 32;
		cfg.wr_id_width     = 4;
		cfg.rd_id_width     = 4;
		cfg.cache_line_size = 64;
		cfg.acaddr_width    = 32;
		cfg.cddata_width    = 64;
	endfunction : configure_default

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);

		mem = ovip_mem::type_id::create("mem", this);

		master_cfg = ovip_ace_agent_config::type_id::create("master_cfg");
		slave_cfg  = ovip_ace_agent_config::type_id::create("slave_cfg");
		configure_default(master_cfg, OVIP_MASTER_AGENT, is_master_active);
		configure_default(slave_cfg,  OVIP_SLAVE_AGENT,  is_slave_active);

		master_agent = ovip_ace_agent::type_id::create("master_agent", this);
		master_agent.cfg = master_cfg;
		slave_agent = ovip_ace_agent::type_id::create("slave_agent", this);
		slave_agent.cfg = slave_cfg;

		if(is_slave_active == UVM_ACTIVE)
		begin
			slave_seq = ovip_ace_base_slave_sequence::type_id::create("slave_seq");
			slave_seq.mem = mem;
		end

		master_log       = ovip_ace_trans_sub::type_id::create("master_log", this);
		slave_log        = ovip_ace_trans_sub::type_id::create("slave_log", this);
		master_snoop_log = ovip_ace_snoop_sub::type_id::create("master_snoop_log", this);
		slave_snoop_log  = ovip_ace_snoop_sub::type_id::create("slave_snoop_log", this);

		custom_report_server = new;
		custom_report_server.in_order = 0;
		uvm_report_server::set_server(custom_report_server);
	endfunction : build_phase

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		master_vif = master_agent.mon.vif;
		slave_vif  = slave_agent.mon.vif;
		master_agent.mon.analysis_port.connect(master_log.analysis_export);
		slave_agent.mon.analysis_port.connect(slave_log.analysis_export);
		master_agent.mon.snoop_analysis_port.connect(master_snoop_log.analysis_export);
		slave_agent.mon.snoop_analysis_port.connect(slave_snoop_log.analysis_export);
	endfunction : connect_phase

	task reset_phase(uvm_phase phase);
		super.reset_phase(phase);
		phase.raise_objection(this);
		@(posedge master_vif.aresetn);
		repeat(2) @(master_vif.monitor_cb);
		phase.drop_objection(this);
	endtask : reset_phase

	task run_phase(uvm_phase phase);
		super.run_phase(phase);
		if(is_master_active == UVM_PASSIVE) master_wire_idle();
		if(is_slave_active  == UVM_PASSIVE) slave_wire_idle();
		if(is_slave_active  == UVM_ACTIVE && slave_seq != null)
		begin
			fork
				slave_seq.start(slave_agent.sqr);
			join_none
		end
	endtask : run_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("ACE_TEST", what)
	endfunction : expect_ok

	function void expect_errors(int n, string regex);
		repeat(n) custom_report_server.expected_errors.push_back(regex);
	endfunction : expect_errors

	task set_aresetn(bit level);
		if(!uvm_hdl_force("tb.aresetn", level))
			`uvm_fatal("ACE_TEST", "uvm_hdl_force(tb.aresetn) failed -- adjust the HDL path for your testbench")
	endtask : set_aresetn

	function void master_wire_idle();
		master_vif.master_cb.awvalid  <= 1'b0;
		master_vif.master_cb.awid     <= '0;
		master_vif.master_cb.awaddr   <= '0;
		master_vif.master_cb.awlen    <= '0;
		master_vif.master_cb.awsize   <= '0;
		master_vif.master_cb.awburst  <= '0;
		master_vif.master_cb.awlock   <= 1'b0;
		master_vif.master_cb.awcache  <= '0;
		master_vif.master_cb.awprot   <= '0;
		master_vif.master_cb.awqos    <= '0;
		master_vif.master_cb.awregion <= '0;
		master_vif.master_cb.awuser   <= '0;
		master_vif.master_cb.awdomain <= 2'b0;
		master_vif.master_cb.awsnoop  <= 3'b0;
		master_vif.master_cb.awbar    <= 2'b0;
		master_vif.master_cb.awunique <= 1'b0;
		master_vif.master_cb.wvalid   <= 1'b0;
		master_vif.master_cb.wid      <= '0;
		master_vif.master_cb.wdata    <= '0;
		master_vif.master_cb.wstrb    <= '0;
		master_vif.master_cb.wlast    <= 1'b0;
		master_vif.master_cb.wuser    <= '0;
		master_vif.master_cb.bready   <= 1'b0;
		master_vif.master_cb.arvalid  <= 1'b0;
		master_vif.master_cb.arid     <= '0;
		master_vif.master_cb.araddr   <= '0;
		master_vif.master_cb.arlen    <= '0;
		master_vif.master_cb.arsize   <= '0;
		master_vif.master_cb.arburst  <= '0;
		master_vif.master_cb.arlock   <= 1'b0;
		master_vif.master_cb.arcache  <= '0;
		master_vif.master_cb.arprot   <= '0;
		master_vif.master_cb.arqos    <= '0;
		master_vif.master_cb.arregion <= '0;
		master_vif.master_cb.aruser   <= '0;
		master_vif.master_cb.ardomain <= 2'b0;
		master_vif.master_cb.arsnoop  <= 4'b0;
		master_vif.master_cb.arbar    <= 2'b0;
		master_vif.master_cb.rready   <= 1'b0;
		master_vif.master_cb.acready  <= 1'b0;
		master_vif.master_cb.crvalid  <= 1'b0;
		master_vif.master_cb.crresp   <= '0;
		master_vif.master_cb.cdvalid  <= 1'b0;
		master_vif.master_cb.cddata   <= '0;
		master_vif.master_cb.cdlast   <= 1'b0;
		master_vif.master_cb.rack     <= 1'b0;
		master_vif.master_cb.wack     <= 1'b0;
	endfunction : master_wire_idle

	function void slave_wire_idle();
		slave_vif.slave_cb.awready <= 1'b0;
		slave_vif.slave_cb.wready  <= 1'b0;
		slave_vif.slave_cb.bvalid  <= 1'b0;
		slave_vif.slave_cb.bid     <= '0;
		slave_vif.slave_cb.bresp   <= '0;
		slave_vif.slave_cb.buser   <= '0;
		slave_vif.slave_cb.arready <= 1'b0;
		slave_vif.slave_cb.rvalid  <= 1'b0;
		slave_vif.slave_cb.rid     <= '0;
		slave_vif.slave_cb.rdata   <= '0;
		slave_vif.slave_cb.rresp   <= '0;
		slave_vif.slave_cb.rlast   <= 1'b0;
		slave_vif.slave_cb.ruser   <= '0;
		slave_vif.slave_cb.acvalid <= 1'b0;
		slave_vif.slave_cb.acaddr  <= '0;
		slave_vif.slave_cb.acsnoop <= 4'b0;
		slave_vif.slave_cb.acprot  <= 3'b0;
		slave_vif.slave_cb.crready <= 1'b0;
		slave_vif.slave_cb.cdready <= 1'b0;
	endfunction : slave_wire_idle

	// Complete a passive read (AR -> len+1 R beats -> optional RACK) on ace_if.
	task passive_read(
		ovip_axi_addr_t addr,
		bit [7:0]       len,
		bit [3:0]       size,
		bit [1:0]       burst,
		bit [1:0]       domain,
		bit [3:0]       snoop,
		bit             send_rack = 1,
		bit [3:0]       id        = 0,
		logic [3:0]     rresp     = 4'b0000
	);
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.arid     <= id;
		master_vif.master_cb.araddr   <= addr;
		master_vif.master_cb.arlen    <= len;
		master_vif.master_cb.arsize   <= size;
		master_vif.master_cb.arburst  <= burst;
		master_vif.master_cb.ardomain <= domain;
		master_vif.master_cb.arsnoop  <= snoop;
		master_vif.master_cb.arbar    <= 2'b00;
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		slave_vif.slave_cb.arready    <= 1'b0;

		for(int b = 0; b <= int'(len); b++)
		begin
			slave_vif.slave_cb.rvalid   <= 1'b1;
			slave_vif.slave_cb.rid      <= id;
			slave_vif.slave_cb.rdata    <= ovip_axi_data_t'(64'hA000 + b);
			slave_vif.slave_cb.rresp    <= rresp;
			slave_vif.slave_cb.rlast    <= (b == int'(len));
			master_vif.master_cb.rready <= 1'b1;
			@(master_vif.master_cb);
		end
		slave_vif.slave_cb.rvalid   <= 1'b0;
		slave_vif.slave_cb.rlast    <= 1'b0;
		master_vif.master_cb.rready <= 1'b0;

		if(send_rack)
		begin
			master_vif.master_cb.rack <= 1'b1;
			@(master_vif.master_cb);
			master_vif.master_cb.rack <= 1'b0;
		end
		@(master_vif.master_cb);
	endtask : passive_read

	// Complete a passive write (AW -> len+1 W beats -> B -> optional WACK) on ace_if.
	task passive_write(
		ovip_axi_addr_t addr,
		bit [7:0]       len,
		bit [3:0]       size,
		bit [1:0]       burst,
		bit [1:0]       domain,
		bit [2:0]       snoop,
		bit             awunique,
		bit             send_wack = 1,
		bit [3:0]       id        = 0
	);
		master_vif.master_cb.awvalid  <= 1'b1;
		master_vif.master_cb.awid     <= id;
		master_vif.master_cb.awaddr   <= addr;
		master_vif.master_cb.awlen    <= len;
		master_vif.master_cb.awsize   <= size;
		master_vif.master_cb.awburst  <= burst;
		master_vif.master_cb.awdomain <= domain;
		master_vif.master_cb.awsnoop  <= snoop;
		master_vif.master_cb.awbar    <= 2'b00;
		master_vif.master_cb.awunique <= awunique;
		slave_vif.slave_cb.awready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.awvalid  <= 1'b0;
		slave_vif.slave_cb.awready    <= 1'b0;

		for(int b = 0; b <= int'(len); b++)
		begin
			master_vif.master_cb.wvalid <= 1'b1;
			master_vif.master_cb.wdata  <= ovip_axi_data_t'(64'hB000 + b);
			master_vif.master_cb.wstrb  <= 'hFF;
			master_vif.master_cb.wlast  <= (b == int'(len));
			slave_vif.slave_cb.wready   <= 1'b1;
			@(master_vif.master_cb);
		end
		master_vif.master_cb.wvalid <= 1'b0;
		master_vif.master_cb.wlast  <= 1'b0;
		slave_vif.slave_cb.wready   <= 1'b0;

		slave_vif.slave_cb.bvalid   <= 1'b1;
		slave_vif.slave_cb.bid      <= id;
		slave_vif.slave_cb.bresp    <= 2'b00;
		master_vif.master_cb.bready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.bvalid   <= 1'b0;
		master_vif.master_cb.bready <= 1'b0;

		if(send_wack)
		begin
			master_vif.master_cb.wack <= 1'b1;
			@(master_vif.master_cb);
			master_vif.master_cb.wack <= 1'b0;
		end
		@(master_vif.master_cb);
	endtask : passive_write

	function void final_phase(uvm_phase phase);
		super.final_phase(phase);
		begin
			string expected_errors[$] = custom_report_server.expected_errors;
			custom_report_server.expected_errors.delete();
			foreach(expected_errors[ii])
				`uvm_error("ACE_TEST/MISSING_EXP_ERROR", expected_errors[ii])
		end
	endfunction : final_phase

endclass : ovip_ace_base_test

`endif
