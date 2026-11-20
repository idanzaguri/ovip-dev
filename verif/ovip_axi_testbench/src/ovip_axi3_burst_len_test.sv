`ifndef OVIP_AXI3_BURST_LEN_TEST__SV
`define OVIP_AXI3_BURST_LEN_TEST__SV

// The AXI3 burst length limit: 16 transfers at most, for every burst type
// (spec A3.4.1). Both agents are AXI3 and keep the default len_width of 8.
//   1. A byte stream of 1000 bytes through ovip_axi_bytestream_sequence: no
//      burst is longer than 16 beats, some burst has 16, and the bytes read
//      back.
//   2. A write and a read of exactly 16 beats built by hand complete.
//   3. A write and a read of 32 beats, sent with trust_me_i_am_an_engineer:
//      the master driver warns about each (TR_CHK), both monitors report
//      each, and the slave sequence answers SLVERR.

class ovip_axi3_burst_len_test extends ovip_axi_base_test;

	int checks = 0;

	`uvm_component_utils(ovip_axi3_burst_len_test)

	function new(string name = "ovip_axi3_burst_len_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI3;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI3;
		slave_seq.min_bresp_delay = 0;
		slave_seq.max_bresp_delay = 2;
		slave_seq.min_rdata_delay = 0;
		slave_seq.max_rdata_delay = 2;
	endfunction : build_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("AXI3_LEN", what)
	endfunction : expect_ok

	// A full-width INCR item of `beats` beats on the 8B bus
	function ovip_axi_trans new_item(string name, ovip_axi_transaction_type_t tr_type, ovip_axi_addr_t addr, int beats);
		ovip_axi_trans tr = ovip_axi_trans::type_id::create(name);
		tr.tr_type = tr_type;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.addr    = addr;
		tr.len     = beats - 1;
		if(tr_type == OVIP_AXI_WRITE_TRANS)
			repeat(beats)
			begin
				tr.data_beats.push_back({$urandom, $urandom});
				tr.strb_beats.push_back('hff);
			end
		return tr;
	endfunction : new_item

	// The bursts of a bytestream sequence: 16 beats at most, and one of 16
	function void check_bursts(ovip_axi_bytestream_sequence seq, string what);
		int longest = 0;
		foreach(seq.trans[ii])
		begin
			expect_ok(seq.trans[ii].len <= 15, $sformatf("%s: burst %0d has %0d beats", what, ii, seq.trans[ii].len + 1));
			if(seq.trans[ii].len > longest) longest = seq.trans[ii].len;
		end
		expect_ok(longest == 15, $sformatf("%s: the longest burst has %0d beats, 16 fit", what, longest + 1));
		expect_ok(seq.all_okay(), $sformatf("%s: the worst response is %s", what, seq.worst_resp().name()));
	endfunction : check_bursts

	task bytestream_round();
		ovip_axi_bytestream_sequence wr = ovip_axi_bytestream_sequence::type_id::create("wr");
		ovip_axi_bytestream_sequence rd = ovip_axi_bytestream_sequence::type_id::create("rd");
		repeat(1000) wr.data.push_back($urandom);
		wr.addr = 'h1004;
		wr.start(master_agent.sqr);
		check_bursts(wr, "the stream written");
		rd.tr_type   = OVIP_AXI_READ_TRANS;
		rd.addr      = 'h1004;
		rd.read_size = 1000;
		rd.start(master_agent.sqr);
		check_bursts(rd, "the stream read");
		expect_ok(rd.data == wr.data, "the stream read: the bytes are not the written ones");
	endtask : bytestream_round

	// Sends one item and waits for it
	task send(ovip_axi_trans tr);
		ovip_axi_master_item_seq seq = ovip_axi_master_item_seq::type_id::create("seq");
		seq.items.push_back(tr);
		seq.start(master_agent.sqr);
	endtask : send

	task legal_round();
		ovip_axi_trans wr = new_item("wr16", OVIP_AXI_WRITE_TRANS, 'h3000, 16);
		ovip_axi_trans rd = new_item("rd16", OVIP_AXI_READ_TRANS,  'h3000, 16);
		send(wr);
		send(rd);
		expect_ok(wr.resp == OVIP_AXI_RESP_OKAY && rd.resp == OVIP_AXI_RESP_OKAY,
			$sformatf("16 beats: the write answered %s, the read %s", wr.resp.name(), rd.resp.name()));
		expect_ok(rd.data_beats.size() == 16, $sformatf("16 beats: the read has %0d data beats", rd.data_beats.size()));
		foreach(wr.data_beats[b])
			if(b < rd.data_beats.size())
				expect_ok(rd.data_beats[b] == wr.data_beats[b], $sformatf("16 beats: beat %0d read 0x%0x, written 0x%0x", b, rd.data_beats[b], wr.data_beats[b]));
	endtask : legal_round

	task illegal_round();
		ovip_axi_trans wr = new_item("wr32", OVIP_AXI_WRITE_TRANS, 'h4000, 32);
		ovip_axi_trans rd = new_item("rd32", OVIP_AXI_READ_TRANS,  'h4000, 32);
		ovip_mem_space_catcher warnings = new("tr_chk", "TR_CHK/AXI3_LEN");   // takes the driver's warnings and counts them

		// each monitor reports the write and the read
		custom_report_server.in_order = 0;
		repeat(2)
		begin
			custom_report_server.expected_errors.push_back("AXI_MON/AXI3_LEN\\] Write: The length of an AXI3 burst must not exceed 16 \\(actual value: 32\\)");
			custom_report_server.expected_errors.push_back("AXI_MON/AXI3_LEN\\] Read: The length of an AXI3 burst must not exceed 16 \\(actual value: 32\\)");
		end

		wr.trust_me_i_am_an_engineer = 1;
		rd.trust_me_i_am_an_engineer = 1;
		uvm_report_cb::add(null, warnings);
		send(wr);
		send(rd);
		uvm_report_cb::delete(null, warnings);

		expect_ok(warnings.caught == 2, $sformatf("32 beats: the master driver gave %0d TR_CHK/AXI3_LEN warnings for the two items", warnings.caught));
		expect_ok(wr.resp == OVIP_AXI_RESP_SLVERR && rd.resp == OVIP_AXI_RESP_SLVERR,
			$sformatf("32 beats: the write answered %s, the read %s", wr.resp.name(), rd.resp.name()));
	endtask : illegal_round

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		bytestream_round();
		legal_round();
		illegal_round();

		#100ns;
		`uvm_info("AXI3_LEN", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi3_burst_len_test

`endif
