// Verifies the monitor's bad-data-before-address (DBA) error path: when the
// data phase starts before the address with a malformed combination (e.g.,
// AWLEN forced to a value that doesn't match the data-phase beat count), the
// monitor should fire AXI_MON/DBA / AXI_MON/AWLEN_MISMATCH. Uses uvm_hdl_force
// to inject the inconsistent AWLEN value.

class axi_bad_dba_seq extends uvm_sequence#(ovip_axi_trans);

	`uvm_declare_p_sequencer(ovip_axi_base_sequencer)
	`uvm_object_utils(axi_bad_dba_seq)

	function new(string name = "axi_bad_dba_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_axi_trans tr = ovip_axi_trans::type_id::create("good_trans");
		start_item(tr);

		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.id      = 1;
		tr.len = 10;

		for(int ii=0; ii<=tr.len; ii++)
		begin
			tr.strb_beats.push_back('hff);
			tr.data_beats.push_back(ii);
		end

		assert(uvm_hdl_force("tb.master_axi_if.awlen",11));

		tr.data_start_event = OVIP_AXI_DATA_START_EV_BEFORE_ADDR;
		tr.addr_phase_delay = 100;
		finish_item(tr);
		get_response(rsp);


		#100ns;
		start_item(tr);

		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.id      = 2;
		tr.len = 10;

		for(int ii=0; ii<=tr.len; ii++)
		begin
			tr.strb_beats.push_back('hff);
			tr.data_beats.push_back(ii);
		end

		assert(uvm_hdl_force("tb.master_axi_if.awlen",9));

		tr.data_start_event = OVIP_AXI_DATA_START_EV_BEFORE_ADDR;
		tr.addr_phase_delay = 100;
		finish_item(tr);
		get_response(rsp);

		// Narrow INCR writes (4B on an 8B bus) with 2 data beats (len=1) while
		// AWLEN is forced to 0 on the wire, both address-first (sample_write_data)
		// and data-before-address (check_wr_data_phase_post_address). Beat 1 uses
		// upper lanes [7:4] (wstrb=8'hF0): without the burst_index <= len guard,
		// transfer_starting_byte_lane[1] reads 0 out of bounds and triggers a
		// false AXI_MON/INVALID_WSTRB error.
		#100ns;
		tr = ovip_axi_trans::type_id::create("narrow_addr_first");
		start_item(tr);
		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.size    = OVIP_AXI_SIZE_4B;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.addr    = 'h0;
		tr.id      = 3;
		tr.len     = 1;
		tr.strb_beats = '{'hf, 'hf};
		tr.data_beats = '{'h1111_2222, 'h3333_4444};
		assert(uvm_hdl_force("tb.master_axi_if.awlen", 0));
		tr.data_start_event = OVIP_AXI_DATA_START_EV_ADDR_DRIVEN;
		finish_item(tr);
		get_response(rsp);

		#100ns;
		tr = ovip_axi_trans::type_id::create("narrow_dba");
		start_item(tr);
		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.size    = OVIP_AXI_SIZE_4B;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.addr    = 'h0;
		tr.id      = 4;
		tr.len     = 1;
		tr.strb_beats = '{'hf, 'hf};
		tr.data_beats = '{'h5555_6666, 'h7777_8888};
		assert(uvm_hdl_force("tb.master_axi_if.awlen", 0));
		tr.data_start_event = OVIP_AXI_DATA_START_EV_BEFORE_ADDR;
		tr.addr_phase_delay = 20;
		finish_item(tr);
		get_response(rsp);
		assert(uvm_hdl_release("tb.master_axi_if.awlen"));

	endtask : body
endclass






class ovip_axi_bad_dba_test extends ovip_axi_base_test;

	`uvm_component_utils(ovip_axi_bad_dba_test)

	function new(string name = "ovip_axi_bad_dba_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		master_cfg.bus_width = OVIP_AXI_BUS_WIDTH_8B;

		slave_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.bus_width = OVIP_AXI_BUS_WIDTH_8B;

		master_cfg.num_outstanding_transactions    = 50;
		master_cfg.num_outstanding_wr_transactions = 20;
		master_cfg.num_outstanding_rd_transactions = 20;

		slave_cfg.num_outstanding_transactions    = 20;
		slave_cfg.num_outstanding_wr_transactions = 20;
		slave_cfg.num_outstanding_rd_transactions = 20;

		master_cfg.wr_out_of_order_depth = 1; // must be one for MASTER & AXI4
		master_cfg.wr_resp_out_of_order_depth = 10;
		master_cfg.wr_interleave_depth = 1;
		master_cfg.rd_out_of_order_depth = 10;
		master_cfg.rd_interleave_depth = 10;

		slave_cfg.wr_out_of_order_depth = 10;
		slave_cfg.wr_resp_out_of_order_depth = 10;
		slave_cfg.wr_interleave_depth = 10;
		slave_cfg.rd_out_of_order_depth = 10;
		slave_cfg.rd_interleave_depth = 10;
	endfunction : build_phase

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		begin
			axi_bad_dba_seq seq = axi_bad_dba_seq::type_id::create("seq");
			custom_report_server.expected_errors.push_back("xLAST was asserted on transfer #11, but the address phase AxLEN indicates it should be on transfer #12.");
			custom_report_server.expected_errors.push_back("xLAST was asserted on transfer #11, but the address phase AxLEN indicates it should be on transfer #12.");
			custom_report_server.expected_errors.push_back("Transaction length mismatch. Data phase indicated a total of 11 transfers, but the address phase specified an AWLEN of 9!");
			custom_report_server.expected_errors.push_back("Transaction length mismatch. Data phase indicated a total of 11 transfers, but the address phase specified an AWLEN of 9!");
			custom_report_server.expected_errors.push_back("Missing xLAST: The expected xLAST assertion on transfer #1 \\(as per AxLEN=0\\) was not observed.");
			custom_report_server.expected_errors.push_back("Missing xLAST: The expected xLAST assertion on transfer #1 \\(as per AxLEN=0\\) was not observed.");
			custom_report_server.expected_errors.push_back("xLAST was asserted on transfer #2, but the address phase AxLEN indicates it should be on transfer #1.");
			custom_report_server.expected_errors.push_back("xLAST was asserted on transfer #2, but the address phase AxLEN indicates it should be on transfer #1.");
			custom_report_server.expected_errors.push_back("Transaction length mismatch. Data phase indicated a total of 2 transfers, but the address phase specified an AWLEN of 0!");
			custom_report_server.expected_errors.push_back("Transaction length mismatch. Data phase indicated a total of 2 transfers, but the address phase specified an AWLEN of 0!");

			seq.start(master_agent.sqr);
		end

		#10ns;
		phase.drop_objection(this);
	endtask : main_phase

endclass

