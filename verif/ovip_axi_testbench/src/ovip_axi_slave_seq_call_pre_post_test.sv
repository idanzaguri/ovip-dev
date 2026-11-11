// The base slave sequence started with call_pre_post = 0, as the uvm_do
// macros start a child sequence: pre_body() does not run. The sequence sets
// up its memory backing in body() too, so a write and its read-back work.

class ovip_axi_slave_seq_call_pre_post_test extends ovip_axi_base_test;

	`uvm_component_utils(ovip_axi_slave_seq_call_pre_post_test)

	function new(string name = "ovip_axi_slave_seq_call_pre_post_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		slave_seq.wr_mem_update_on_bresp = 0; // commit at WLAST, so the read-back right after B sees the data
	endfunction : build_phase

	// No super.run_phase: it starts the slave sequence with its pre_body().
	virtual task run_phase(uvm_phase phase);
		fork
			slave_seq.start(slave_agent.sqr, null, -1, 0);
		join_none
	endtask : run_phase

	task main_phase(uvm_phase phase);
		ovip_axi_simple_wr_bursts_seq wr = ovip_axi_simple_wr_bursts_seq::type_id::create("wr");
		ovip_axi_simple_rd_bursts_seq rd = ovip_axi_simple_rd_bursts_seq::type_id::create("rd");
		ovip_axi_trans wr_tr, rd_tr;
		int n_bytes = 0;
		super.main_phase(phase);
		phase.raise_objection(this);

		// a write of four full-width beats, then its read-back
		wr.num_trans = 1;
		wr.min_burst_len = 3;
		wr.max_burst_len = 3;
		wr.addr.push_back('h100);
		wr.start(master_agent.sqr);
		rd.num_trans = 1;
		rd.min_burst_len = 3;
		rd.max_burst_len = 3;
		rd.addr.push_back('h100);
		rd.start(master_agent.sqr);
		wr_tr = wr.tr_pool[0];
		rd_tr = rd.tr_pool[0];

		if(wr_tr.resp != OVIP_AXI_RESP_OKAY || rd_tr.resp != OVIP_AXI_RESP_OKAY)
			`uvm_error("CALL_PRE_POST", $sformatf("the write answered %s and the read %s, expected OKAY", wr_tr.resp.name(), rd_tr.resp.name()))
		// the write sequence picks the strobes at random: the strobed bytes come back
		foreach(wr_tr.data_beats[ii])
			for(int b = 0; b < int'(master_cfg.bus_width); b++)
				if(wr_tr.strb_beats[ii][b])
				begin
					n_bytes++;
					if(rd_tr.data_beats[ii][b*8 +: 8] != wr_tr.data_beats[ii][b*8 +: 8])
						`uvm_error("CALL_PRE_POST", $sformatf("read-back: beat %0d byte %0d is 0x%02h, wrote 0x%02h", ii, b, rd_tr.data_beats[ii][b*8 +: 8], wr_tr.data_beats[ii][b*8 +: 8]))
				end
		`uvm_info("CALL_PRE_POST", $sformatf("slave sequence started with call_pre_post = 0: %0d written bytes read back", n_bytes), UVM_LOW)

		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_slave_seq_call_pre_post_test
