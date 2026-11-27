`ifndef OVIP_APB_RESET_ON_SETUP_TEST__SV
`define OVIP_APB_RESET_ON_SETUP_TEST__SV

// Two writes, back to back.
class ovip_apb_two_writes_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_two_writes_seq)

	function new(string name = "ovip_apb_two_writes_seq");
		super.new(name);
	endfunction

	virtual task body();
		bit slverr;
		apb_write('h10, 32'h1111_1111, , , slverr);
		apb_write('h20, 32'h2222_2222, , , slverr);
	endtask
endclass : ovip_apb_two_writes_seq


// A reset that the monitors sample on the same clock edge as a SETUP cycle.
// That SETUP cycle is not the start of a transfer: neither monitor may
// publish it on analysis_port_cont, and the completer must stay in step.
//   - The SETUP cycle of the first of two writes, from IDLE.
//   - The SETUP cycle of the second write, back to back with the first.
// The monitor's transfer thread and its rst_monitor wake on that edge in an
// order that changes from cycle to cycle on some simulators, so each case
// runs twice, with the edge on an even and on an odd clock cycle.
// (ovip_apb_trans_collector is in ovip_apb_mid_test_reset_gap_test.sv.)
class ovip_apb_reset_on_setup_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_reset_on_setup_test)

	virtual ovip_apb_agent_if vif;
	ovip_apb_trans_collector  req_cont;    // analysis_port_cont of each monitor
	ovip_apb_trans_collector  comp_cont;
	int                       cycles;      // clock edges since main_phase started

	function new(string name = "ovip_apb_reset_on_setup_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function ovip_apb_base_slave_sequence create_slave_seq();
		ovip_apb_base_slave_sequence seq = super.create_slave_seq();
		seq.set_wait_states(1, 1);
		return seq;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		req_cont  = ovip_apb_trans_collector::type_id::create("req_cont", this);
		comp_cont = ovip_apb_trans_collector::type_id::create("comp_cont", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		req_agent.mon.analysis_port_cont.connect(req_cont.analysis_export);
		comp_agent.mon.analysis_port_cont.connect(comp_cont.analysis_export);
	endfunction

	function void force_presetn(bit value);
		if(!uvm_hdl_force("tb.presetn", value))
			`uvm_fatal("RST_SETUP_TEST", "uvm_hdl_force(tb.presetn) failed: adjust the HDL path for your testbench")
	endfunction

	// The two writes, with a reset from 300 ps into the SETUP cycle of the
	// first one (b2b = 0) or of the second one (b2b = 1), held for three clock
	// edges. The other write is the only transfer of the two.
	task reset_on_setup(bit b2b, bit odd_cycle);
		ovip_apb_two_writes_seq seq  = ovip_apb_two_writes_seq::type_id::create("seq");
		ovip_apb_simple_rw_seq  post = ovip_apb_simple_rw_seq::type_id::create("post");
		string slot   = "first";
		string parity = "even";
		string what;
		int n_req, n_comp;
		bit seq_done = 0;

		if(b2b)       slot   = "back-to-back";
		if(odd_cycle) parity = "odd";
		what = $sformatf("a reset on the %s SETUP cycle, on an %s clock cycle", slot, parity);

		// from IDLE, so the first write starts with a rise of PSEL
		repeat(2) @(posedge vif.pclk);
		if(cycles[0] != odd_cycle) @(posedge vif.pclk);
		n_req  = req_cont.seen.size();
		n_comp = comp_cont.seen.size();
		fork
			begin
				seq.start(req_agent.master_sqr);
				seq_done = 1;
			end
		join_none
		if(b2b)
			// the first write completes on this edge, and the SETUP cycle of
			// the second one starts on it
			@(vif.monitor_cb iff (vif.monitor_cb.psel === 1'b1 && vif.monitor_cb.penable === 1'b1 && vif.monitor_cb.pready === 1'b1));
		else
			// the SETUP cycle of the first write starts on the edge that raises PSEL
			@(posedge vif.psel);
		#300ps;
		force_presetn(0);
		repeat(3) @(posedge vif.pclk);
		#200ps;
		force_presetn(1);
		repeat(20) @(posedge vif.pclk);

		if(!seq_done)
			`uvm_error("RST_SETUP_TEST", $sformatf("%s: the two writes did not finish within 20 cycles of the release", what))
		if(req_cont.seen.size() != n_req + 1 || comp_cont.seen.size() != n_comp + 1)
			`uvm_error("RST_SETUP_TEST", $sformatf("%s: %0d and %0d SETUP cycle(s) on analysis_port_cont of the two monitors, expected 1 and 1, the write the reset did not cut",
				what, req_cont.seen.size() - n_req, comp_cont.seen.size() - n_comp))

		// 4 writes and their read-backs, checked by the sequence
		post.num_transfers = 4;
		post.data_width    = req_cfg.data_width;
		post.base_addr     = 'h100;
		post.start(req_agent.master_sqr);
		`uvm_info("RST_SETUP_TEST", $sformatf("%s: done", what), UVM_LOW)
	endtask

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);
		vif = req_agent.mon.vif;
		fork
			forever
			begin
				@(posedge vif.pclk);
				cycles++;
				// the four cases take about 300 cycles
				if(cycles == 2000)
					`uvm_fatal("RST_SETUP_TEST", "the test did not finish in 2000 clock cycles: the bus is stuck")
			end
		join_none

		for(int b2b = 0; b2b < 2; b2b++)
			for(int odd_cycle = 0; odd_cycle < 2; odd_cycle++)
				reset_on_setup(b2b, odd_cycle);

		// A SETUP cycle on the first clock edge where PRESETn is sampled HIGH:
		// both monitors and the completer driver must take it on that edge.
		begin
			int n_req, n_comp;
			bit got_pready = 0;
			@(vif.master_cb);
			force_presetn(0);
			repeat(3) @(vif.master_cb);
			n_req  = req_cont.seen.size();
			n_comp = comp_cont.seen.size();
			force_presetn(1);
			vif.master_cb.psel    <= 1'b1;
			vif.master_cb.penable <= 1'b0;
			vif.master_cb.paddr   <= 'h30;
			vif.master_cb.pwrite  <= 1'b1;
			vif.master_cb.pwdata  <= 32'h3333_3333;
			vif.master_cb.pstrb   <= 4'hF;
			@(vif.master_cb);   // first edge with PRESETn sampled HIGH: SETUP
			repeat(10)
			begin
				vif.master_cb.penable <= 1'b1;
				@(vif.master_cb);
				if(vif.master_cb.pready === 1'b1)
				begin
					got_pready = 1;
					vif.master_cb.psel    <= 1'b0;
					vif.master_cb.penable <= 1'b0;
					vif.master_cb.paddr   <= '0;
					vif.master_cb.pwrite  <= 1'b0;
					vif.master_cb.pwdata  <= '0;
					vif.master_cb.pstrb   <= '0;
					break;
				end
			end
			if(!got_pready)
				`uvm_error("RST_SETUP_TEST", "SETUP on the first edge with PRESETn HIGH got no PREADY")
			if(req_cont.seen.size() != n_req + 1 || comp_cont.seen.size() != n_comp + 1)
				`uvm_error("RST_SETUP_TEST", $sformatf("SETUP on the first edge with PRESETn HIGH: %0d and %0d seen, expected 1 and 1",
					req_cont.seen.size() - n_req, comp_cont.seen.size() - n_comp))
			if(mem.read('h30) !== 32'h3333_3333)
				`uvm_error("RST_SETUP_TEST", $sformatf("SETUP on the first edge with PRESETn HIGH: mem[0x30] is 0x%0h, expected 0x33333333", mem.read('h30)))
		end

		#200ns;
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_reset_on_setup_test

`endif
