// The slave answers SLVERR outside its memory's valid ranges. The memory
// owns 2 KiB at 0; a write and a read inside are OKAY and the data round
// trips; a write and a read outside, and a write that runs past the end,
// come back SLVERR with the memory untouched and a read of zeros. The report
// SLAVE_SEQ/OUT_OF_RANGE fires once per refused request when the knob is on.
// The memory also owns [0x1001, 0x1102), a range that starts and ends inside
// a 4-byte memory word: a narrow access to its first and to its last bytes
// is OKAY and the data round trips, and the bytes next to it are refused.

// Sends the items it was given and waits for their responses.
class ovip_axi_slave_out_of_range_items_seq extends ovip_axi_base_master_sequence;
	ovip_axi_trans items[$];

	`uvm_object_utils(ovip_axi_slave_out_of_range_items_seq)

	function new(string name = "ovip_axi_slave_out_of_range_items_seq");
		super.new(name);
	endfunction

	virtual task body();
		foreach(items[ii]) send(items[ii]);
		wait_for_responses();
	endtask : body
endclass : ovip_axi_slave_out_of_range_items_seq


class ovip_axi_slave_out_of_range_test extends ovip_axi_base_test;
	`uvm_component_utils(ovip_axi_slave_out_of_range_test)

	function new(string name = "ovip_axi_slave_out_of_range_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		master_cfg.bus_width = OVIP_AXI_BUS_WIDTH_8B;
		slave_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.bus_width = OVIP_AXI_BUS_WIDTH_8B;
		mem.add_valid_range('h0, 'h800);           // the slave owns [0, 0x800)
		mem.add_valid_range('h1001, 'h101);        // and [0x1001, 0x1102), which starts and ends inside a memory word
		slave_seq.wr_mem_update_on_bresp = 0;      // commit at WLAST, so the read-back right after B sees the data
	endfunction : build_phase

	task write_burst(ovip_axi_addr_t addr, int len, output ovip_axi_trans tr);
		ovip_axi_simple_wr_bursts_seq seq = ovip_axi_simple_wr_bursts_seq::type_id::create("wr");
		seq.num_trans = 1; seq.min_burst_len = len; seq.max_burst_len = len;
		seq.addr.push_back(addr);
		seq.size.push_back(OVIP_AXI_SIZE_8B);        // full-width beats, so the read-back compares beat for beat
		seq.start(master_agent.sqr);
		tr = seq.tr_pool[0];
	endtask

	task read_burst(ovip_axi_addr_t addr, int len, output ovip_axi_trans tr);
		ovip_axi_simple_rd_bursts_seq seq = ovip_axi_simple_rd_bursts_seq::type_id::create("rd");
		seq.num_trans = 1; seq.min_burst_len = len; seq.max_burst_len = len;
		seq.addr.push_back(addr);
		seq.size.push_back(OVIP_AXI_SIZE_8B);
		seq.start(master_agent.sqr);
		tr = seq.tr_pool[0];
	endtask

	// One access of a single beat of `size` at `addr`, with every strobe of
	// the beat high. A write sends `wdata`. The item comes back in `tr`.
	task one_beat(ovip_axi_transaction_type_t tr_type, ovip_axi_addr_t addr, ovip_axi_size_t size, ovip_axi_data_t wdata, output ovip_axi_trans tr);
		ovip_axi_slave_out_of_range_items_seq seq = ovip_axi_slave_out_of_range_items_seq::type_id::create("one_beat");
		tr = ovip_axi_trans::type_id::create("one_beat_tr");
		tr.tr_type = tr_type;
		tr.addr    = addr;
		tr.len     = 0;
		tr.size    = size;
		tr.burst   = OVIP_AXI_BURST_INCR;
		if(tr_type == OVIP_AXI_WRITE_TRANS)
		begin
			tr.data_beats.push_back(wdata);
			tr.strb_beats.push_back((1 << (1 << size)) - 1);
		end
		seq.items.push_back(tr);
		seq.start(master_agent.sqr);
	endtask : one_beat

	// A write of one beat and its read-back, both OKAY, and the data the same.
	task write_and_read_back(ovip_axi_addr_t addr, ovip_axi_size_t size, ovip_axi_data_t wdata);
		ovip_axi_trans wr, rd;
		one_beat(OVIP_AXI_WRITE_TRANS, addr, size, wdata, wr);
		one_beat(OVIP_AXI_READ_TRANS,  addr, size, 0,     rd);
		if(wr.resp != OVIP_AXI_RESP_OKAY || rd.resp != OVIP_AXI_RESP_OKAY)
			`uvm_error("RANGE", $sformatf("%s access at 0x%0h inside the range: the write answered %s and the read %s", size.name(), addr, wr.resp.name(), rd.resp.name()))
		else if(rd.data_beats[0] != wdata)
			`uvm_error("RANGE", $sformatf("%s access at 0x%0h inside the range: read 0x%0h, wrote 0x%0h", size.name(), addr, rd.data_beats[0], wdata))
	endtask : write_and_read_back

	// A burst of `beats_data` of `size` and `burst` at `addr`, and its
	// read-back: both OKAY, and every beat matches (for FIXED, the last beat
	// written). With auto_byte_lanes_alignment, an unaligned first beat (and
	// every beat of FIXED) carries size_bytes - addr % size_bytes bytes.
	task write_and_read_back_burst(ovip_axi_addr_t addr, ovip_axi_size_t size, ovip_axi_burst_t burst, ovip_axi_data_t beats_data[$]);
		ovip_axi_slave_out_of_range_items_seq wr_seq = ovip_axi_slave_out_of_range_items_seq::type_id::create("wr_burst_seq");
		ovip_axi_slave_out_of_range_items_seq rd_seq = ovip_axi_slave_out_of_range_items_seq::type_id::create("rd_burst_seq");
		ovip_axi_trans wr = ovip_axi_trans::type_id::create("wr_burst_tr");
		ovip_axi_trans rd = ovip_axi_trans::type_id::create("rd_burst_tr");
		int size_bytes = 1 << size;
		wr.tr_type = OVIP_AXI_WRITE_TRANS;
		wr.addr    = addr;
		wr.len     = beats_data.size() - 1;
		wr.size    = size;
		wr.burst   = burst;
		foreach(beats_data[ii])
		begin
			int valid_bytes = (ii == 0 || burst == OVIP_AXI_BURST_FIXED) ? (size_bytes - (addr % size_bytes)) : size_bytes;
			ovip_axi_data_t dmask = (ovip_axi_data_t'(1) << (valid_bytes * 8)) - 1;
			wr.data_beats.push_back(beats_data[ii] & dmask);
			wr.strb_beats.push_back((ovip_axi_strb_t'(1) << valid_bytes) - 1);
		end
		wr_seq.items.push_back(wr);
		wr_seq.start(master_agent.sqr);

		rd.tr_type = OVIP_AXI_READ_TRANS;
		rd.addr    = addr;
		rd.len     = beats_data.size() - 1;
		rd.size    = size;
		rd.burst   = burst;
		rd_seq.items.push_back(rd);
		rd_seq.start(master_agent.sqr);

		if(wr.resp != OVIP_AXI_RESP_OKAY || rd.resp != OVIP_AXI_RESP_OKAY)
			`uvm_error("RANGE", $sformatf("%s %s burst at 0x%0h inside the range: the write answered %s and the read %s", burst.name(), size.name(), addr, wr.resp.name(), rd.resp.name()))
		else
			foreach(beats_data[ii])
			begin
				ovip_axi_data_t exp = (burst == OVIP_AXI_BURST_FIXED) ? wr.data_beats[$] : wr.data_beats[ii];
				if(rd.data_beats[ii] != exp)
					`uvm_error("RANGE", $sformatf("%s %s burst at 0x%0h beat %0d: read 0x%0h, expected 0x%0h", burst.name(), size.name(), addr, ii, rd.data_beats[ii], exp))
			end
	endtask : write_and_read_back_burst

	// A write and a read of one beat that are refused: SLVERR.
	task refused(ovip_axi_addr_t addr, ovip_axi_size_t size);
		ovip_axi_trans wr, rd;
		one_beat(OVIP_AXI_WRITE_TRANS, addr, size, 'h5A, wr);
		one_beat(OVIP_AXI_READ_TRANS,  addr, size, 0,    rd);
		if(wr.resp != OVIP_AXI_RESP_SLVERR || rd.resp != OVIP_AXI_RESP_SLVERR)
			`uvm_error("RANGE", $sformatf("%s access at 0x%0h outside the range: the write answered %s and the read %s, expected SLVERR", size.name(), addr, wr.resp.name(), rd.resp.name()))
	endtask : refused

	task main_phase(uvm_phase phase);
		ovip_axi_trans wr, rd;
		ovip_mem_space_catcher catcher = new("range", "SLAVE_SEQ/OUT_OF_RANGE");
		super.main_phase(phase);
		phase.raise_objection(this);
		slave_seq.report_out_of_range = 0;           // this test aims outside on purpose

		// inside: a 4-beat write, then its read-back
		write_burst('h100, 3, wr);
		if(wr.resp != OVIP_AXI_RESP_OKAY) `uvm_error("RANGE", $sformatf("write inside the range answered %s", wr.resp.name()))
		read_burst('h100, 3, rd);
		if(rd.resp != OVIP_AXI_RESP_OKAY) `uvm_error("RANGE", $sformatf("read inside the range answered %s", rd.resp.name()))
		else
			// the write sequence randomizes the strobes, so only the strobed bytes land
			foreach(wr.data_beats[ii])
				for(int b = 0; b < 8; b++)
					if(wr.strb_beats[ii][b] && rd.data_beats[ii][b*8 +: 8] != wr.data_beats[ii][b*8 +: 8])
						`uvm_error("RANGE", $sformatf("read-back inside the range: beat %0d byte %0d is 0x%02h, wrote 0x%02h", ii, b, rd.data_beats[ii][b*8 +: 8], wr.data_beats[ii][b*8 +: 8]))

		// outside: a write, then a read, both refused and the memory untouched
		write_burst('h2000, 3, wr);
		if(wr.resp != OVIP_AXI_RESP_SLVERR) `uvm_error("RANGE", $sformatf("write outside the range answered %s, expected SLVERR", wr.resp.name()))
		if(mem.line_exists('h2000)) `uvm_error("RANGE", "the refused write touched the memory")
		read_burst('h2000, 3, rd);
		if(rd.resp != OVIP_AXI_RESP_SLVERR) `uvm_error("RANGE", $sformatf("read outside the range answered %s, expected SLVERR", rd.resp.name()))
		foreach(rd.data_beats[ii]) if(rd.data_beats[ii] != 0) `uvm_error("RANGE", "the refused read returned data")
		foreach(rd.resp_beats[ii]) if(rd.resp_beats[ii] != OVIP_AXI_RESP_SLVERR) `uvm_error("RANGE", "a beat of the refused read is not SLVERR")

		// running past the end: 4 beats of 8 bytes from 0x7F0 reach 0x80F
		// (the range ends at 0x800, which is not a 4 KiB boundary)
		write_burst('h7F0, 3, wr);
		if(wr.resp != OVIP_AXI_RESP_SLVERR) `uvm_error("RANGE", $sformatf("write past the end answered %s, expected SLVERR", wr.resp.name()))
		if(mem.line_exists('h7F0)) `uvm_error("RANGE", "the write past the end touched the memory")

		// The range [0x1001, 0x1102) starts and ends inside a memory word. Its
		// first byte, its last byte and its last two bytes are written and
		// read back, with no MEM/OUT_OF_RANGE from the memory. The byte
		// before it, the byte after it, and four bytes that run past its end
		// are refused.
		write_and_read_back('h1001, OVIP_AXI_SIZE_1B, 'hCD);
		write_and_read_back('h1101, OVIP_AXI_SIZE_1B, 'hAB);
		write_and_read_back('h1100, OVIP_AXI_SIZE_2B, 'hBEEF);
		begin
			ovip_bytestream got = mem.read_bytestream('h1100, 2);
			if(got[0] != 8'hEF || got[1] != 8'hBE)
				`uvm_error("RANGE", $sformatf("the memory holds 0x%02h 0x%02h at 0x1100, expected 0xef 0xbe", got[0], got[1]))
		end
		refused('h1000, OVIP_AXI_SIZE_1B);
		refused('h1102, OVIP_AXI_SIZE_1B);
		refused('h1100, OVIP_AXI_SIZE_4B);
		// Unaligned 4B INCR and FIXED bursts starting at 0x1002: their first
		// size-aligned container starts at 0x1000 (outside the range), but the
		// bursts only touch bytes from 0x1002 onward, which are inside.
		write_and_read_back_burst('h1002, OVIP_AXI_SIZE_4B, OVIP_AXI_BURST_INCR,  '{64'hBEEF, 64'hCAFE_BABE});
		write_and_read_back_burst('h1002, OVIP_AXI_SIZE_4B, OVIP_AXI_BURST_FIXED, '{64'h1122, 64'h3344});

		// the report, once per refused request, when the knob is on
		slave_seq.report_out_of_range = 1;
		uvm_report_cb::add(null, catcher);
		write_burst('h3000, 0, wr);
		read_burst('h3000, 0, rd);
		uvm_report_cb::delete(null, catcher);
		if(catcher.caught != 2) `uvm_error("RANGE", $sformatf("expected 2 SLAVE_SEQ/OUT_OF_RANGE reports, got %0d", catcher.caught))
		if(wr.resp != OVIP_AXI_RESP_SLVERR || rd.resp != OVIP_AXI_RESP_SLVERR) `uvm_error("RANGE", "a reported request was not answered SLVERR")

		`uvm_info("RANGE", "slave out-of-range: inside OKAY with round trip, outside and past the end SLVERR with memory untouched, a range that ends inside a memory word served byte by byte, reports counted", UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase
endclass : ovip_axi_slave_out_of_range_test
