`ifndef OVIP_APB_SLAVE_SEQ_KNOBS_TEST__SV
`define OVIP_APB_SLAVE_SEQ_KNOBS_TEST__SV

// The wait-state knobs of ovip_apb_base_slave_sequence. The completer's cfg
// has a default range of 2 to 2 wait states. The test assigns min_ws and
// max_ws of the sequence directly, to 0 and 0, before it starts it: the
// sequence must keep them, so every transfer completes with no wait state.
// (ovip_apb_trans_collector is in ovip_apb_mid_test_reset_gap_test.sv.)
class ovip_apb_slave_seq_knobs_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_slave_seq_knobs_test)

	ovip_apb_trans_collector comp_seen;
	int unsigned             expected_ws = 0;

	function new(string name = "ovip_apb_slave_seq_knobs_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		comp_cfg.default_min_wait_states = 2;
		comp_cfg.default_max_wait_states = 2;
	endfunction

	virtual function ovip_apb_base_slave_sequence create_slave_seq();
		ovip_apb_base_slave_sequence seq = super.create_slave_seq();
		seq.min_ws = 0;
		seq.max_ws = 0;
		return seq;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		comp_seen = ovip_apb_trans_collector::type_id::create("comp_seen", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		comp_agent.mon.analysis_port.connect(comp_seen.analysis_export);
	endfunction

	task main_phase(uvm_phase phase);
		ovip_apb_simple_rw_seq seq = ovip_apb_simple_rw_seq::type_id::create("seq");
		int wrong = 0;
		super.main_phase(phase);
		phase.raise_objection(this);

		// 8 writes and their read-backs, checked by the sequence
		seq.num_transfers = 8;
		seq.data_width    = req_cfg.data_width;
		seq.start(req_agent.master_sqr);
		#200ns;

		foreach(comp_seen.seen[ii])
			if(comp_seen.seen[ii].num_wait_states != expected_ws) wrong++;
		if(comp_seen.seen.size() == 0 || wrong != 0)
			`uvm_error("KNOBS_TEST", $sformatf("%0d of %0d transfers did not have %0d wait state(s); the sequence has min_ws=%0d, max_ws=%0d",
				wrong, comp_seen.seen.size(), expected_ws, slave_seq.min_ws, slave_seq.max_ws))
		else
			`uvm_info("KNOBS_TEST", $sformatf("%0d transfers, each with %0d wait state(s)", comp_seen.seen.size(), expected_ws), UVM_LOW)
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_slave_seq_knobs_test


// The base slave sequence started with call_pre_post = 0, as the uvm_do
// macros start a sequence, and with its knobs left alone. The sequence must
// set itself up all the same: it takes cfg's default range, so every
// transfer has 2 wait states, and the read-backs return the data of their
// own addresses.
class ovip_apb_slave_seq_no_pre_body_test extends ovip_apb_slave_seq_knobs_test;
	`uvm_component_utils(ovip_apb_slave_seq_no_pre_body_test)

	function new(string name = "ovip_apb_slave_seq_no_pre_body_test", uvm_component parent);
		super.new(name, parent);
		expected_ws = 2;
	endfunction

	virtual function ovip_apb_base_slave_sequence create_slave_seq();
		return ovip_apb_base_slave_sequence::type_id::create("slave_seq");
	endfunction

	task run_phase(uvm_phase phase);
		slave_seq = create_slave_seq();
		slave_seq.mem = mem;
		fork slave_seq.start(comp_agent.slave_sqr, null, -1, 0); join_none
	endtask : run_phase
endclass : ovip_apb_slave_seq_no_pre_body_test

`endif
