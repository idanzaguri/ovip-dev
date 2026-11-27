`ifndef OVIP_AXI_SIMPLE_BURSTS_SEQ_TEST__SV
`define OVIP_AXI_SIMPLE_BURSTS_SEQ_TEST__SV

// ovip_axi_simple_wr_bursts_seq and ovip_axi_simple_rd_bursts_seq, the two
// burst sequences of the sequence library, on an 8B bus.
//
// Unaligned writes. The write sequence fills random strobes at bit 0 of every
// beat. A beat that starts `offset` bytes into its size carries size - offset
// bytes, so it has that many strobe bits. The test sends writes of 2B, 4B and
// 8B beats at an offset below, at and above half the beat, INCR (the first
// beat is short) and FIXED (every beat is short), and checks that:
//   - the monitors report nothing (a strobe outside the beat's bytes is
//     AXI_MON/INVALID_WSTRB),
//   - no short beat has a strobe bit at or above its byte count,
//   - every byte of a short beat is strobed by some write of the round,
//   - the memory holds the strobed bytes and keeps the old value of the rest.
//
// More reads than read IDs. The read sequence numbers its bursts 0, 1, 2 and
// so on, and the agents of this test have 2 read ID bits. Six reads must go
// out with the IDs 0, 1, 2, 3, 0, 1 and come back with the bytes of the
// memory.
//
// Random addresses. With no addr given, the sequences pick an address that
// keeps an INCR burst inside its 4KB page and a WRAP burst aligned to its
// beat size. The test sends 16 INCR writes and 16 INCR reads of 256 beats
// (2KB), and 16 WRAP writes and 16 WRAP reads of 16 beats, and checks the
// address of each. The monitors report a 4KB crossing and an unaligned WRAP.

class ovip_axi_simple_bursts_seq_test extends ovip_axi_base_test;

	int checks = 0;

	`uvm_component_utils(ovip_axi_simple_bursts_seq_test)

	function new(string name = "ovip_axi_simple_bursts_seq_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI4;
		master_cfg.rd_id_width = 2;
		slave_cfg.rd_id_width  = 2;
		slave_seq.min_bresp_delay = 0;
		slave_seq.max_bresp_delay = 2;
	endfunction : build_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("SIMPLE_SEQ", what)
	endfunction : expect_ok

	function string bs2string(ovip_bytestream bs);
		string s = "";
		foreach(bs[ii]) s = {s, $sformatf("%02x", bs[ii])};
		return s;
	endfunction : bs2string

	// One round of writes of `size` beats that start `offset` bytes into the
	// beat. `base` is the 4 KiB page the round writes to.
	task unaligned_writes(ovip_axi_addr_t base, ovip_axi_size_t size, int offset, ovip_axi_burst_t burst);
		int burst_size = 1 << size;
		int valid = burst_size - offset;   // the bytes of a short beat
		ovip_axi_strb_t valid_mask = (ovip_axi_strb_t'(1) << valid) - 1;
		ovip_axi_strb_t strobed = 0;
		// 32 short beats or more per round: a byte that no beat strobes by
		// chance is then one run in 2^32
		int num_trans = (burst == OVIP_AXI_BURST_FIXED) ? 8 : 32;
		ovip_bytestream old_bytes[$];
		ovip_axi_simple_wr_bursts_seq seq = ovip_axi_simple_wr_bursts_seq::type_id::create("seq");
		string what = $sformatf("%s write, %0dB beats, offset %0d", burst.name(), burst_size, offset);

		seq.num_trans = num_trans;
		seq.burst     = burst;
		for(int k = 0; k < num_trans; k++)
		begin
			ovip_axi_addr_t addr = base + k * 'h40 + offset;
			int len = (burst == OVIP_AXI_BURST_FIXED) ? $urandom_range(7, 3) : $urandom_range(3, 0);
			int num_bytes = (burst == OVIP_AXI_BURST_FIXED) ? valid : (len + 1) * burst_size - offset;
			ovip_bytestream old;
			repeat(num_bytes) old.push_back($urandom);
			mem.write_bytestream(addr, old);
			old_bytes.push_back(old);
			seq.addr.push_back(addr);
			seq.size.push_back(size);
			seq.len.push_back(len);
		end
		seq.start(master_agent.sqr);
		repeat(2) @(master_vif.monitor_cb);   // the slave sequence writes the memory on BRESP

		foreach(seq.tr_pool[k])
		begin
			// tr_pool holds the responses in the order they came back, so the
			// address says which write this is
			ovip_axi_trans tr = seq.tr_pool[k];
			int wr_idx = int'((tr.addr - base - offset) / 'h40);
			ovip_bytestream expected = old_bytes[wr_idx];
			ovip_bytestream after;
			int pos = 0;
			foreach(tr.strb_beats[b])
			begin
				bit is_short = (b == 0 || burst == OVIP_AXI_BURST_FIXED);
				int num_bytes = is_short ? valid : burst_size;
				if(is_short)
				begin
					expect_ok((tr.strb_beats[b] & ~valid_mask) == 0,
						$sformatf("%s: write %0d beat %0d has %0d bytes, its strobes are %0b", what, k, b, valid, tr.strb_beats[b]));
					strobed |= tr.strb_beats[b];
				end
				if(burst == OVIP_AXI_BURST_FIXED) pos = 0;   // every beat on the same bytes
				for(int bb = 0; bb < num_bytes; bb++, pos++)
					if(tr.strb_beats[b][bb]) expected[pos] = tr.data_beats[b][bb*8 +: 8];
			end
			after = mem.read_bytestream(tr.addr, expected.size());
			expect_ok(after == expected, $sformatf("%s: write %0d at 0x%0x, memory\n  expected %s\n  got      %s",
				what, k, tr.addr, bs2string(expected), bs2string(after)));
		end
		expect_ok(strobed == valid_mask, $sformatf("%s: the strobes of all the short beats together are %0b, the beat has %0d bytes",
			what, strobed, valid));
	endtask : unaligned_writes

	// Six reads through the read sequence on agents with 2 read ID bits
	task more_reads_than_ids();
		ovip_axi_addr_t base = 'h8000;
		ovip_axi_simple_rd_bursts_seq seq = ovip_axi_simple_rd_bursts_seq::type_id::create("seq");
		ovip_bytestream fill;
		bit id_seen[4];
		repeat(6 * 'h40) fill.push_back($urandom);
		mem.write_bytestream(base, fill);

		seq.num_trans = 6;
		for(int k = 0; k < 6; k++)
		begin
			seq.addr.push_back(base + k * 'h40);
			seq.len.push_back(k % 3);
		end
		seq.start(master_agent.sqr);

		foreach(seq.tr_pool[k])
		begin
			ovip_axi_trans tr = seq.tr_pool[k];
			int sent = (tr.addr - base) / 'h40;   // tr_pool is in the order of arrival
			string what = $sformatf("read %0d of 6 at 0x%0x", sent, tr.addr);
			expect_ok(tr.id == sent % 4, $sformatf("%s: its ID is %0d, the agents have 2 read ID bits", what, tr.id));
			id_seen[tr.id % 4] = 1;
			expect_ok(tr.resp == OVIP_AXI_RESP_OKAY && tr.data_beats.size() == tr.len + 1,
				$sformatf("%s: resp %s, %0d data beats for len %0d", what, tr.resp.name(), tr.data_beats.size(), tr.len));
			foreach(tr.data_beats[b])
				for(int bb = 0; bb < 8; bb++)
					expect_ok(tr.data_beats[b][bb*8 +: 8] == fill[sent * 'h40 + b * 8 + bb],
						$sformatf("%s: beat %0d byte %0d is 0x%02x, the memory holds 0x%02x", what, b, bb, tr.data_beats[b][bb*8 +: 8], fill[sent * 'h40 + b * 8 + bb]));
		end
		expect_ok(id_seen[0] && id_seen[1] && id_seen[2] && id_seen[3], "the six reads used the four read IDs");
	endtask : more_reads_than_ids

	// The address of a burst of the random_addresses round
	function void check_burst_addr(ovip_axi_trans tr, string what);
		longint unsigned beat  = longint'(1) << tr.size;
		longint unsigned first = (tr.addr & 'hFFF) & ~(beat - 1);
		if(tr.burst == OVIP_AXI_BURST_WRAP)
			expect_ok(tr.addr % beat == 0, $sformatf("%s at 0x%0x: not aligned to its %0dB beats", what, tr.addr, beat));
		else
			expect_ok(first + (tr.len + 1) * beat <= 'h1000,
				$sformatf("%s at 0x%0x: %0d beats of %0dB cross the 4KB page", what, tr.addr, tr.len + 1, beat));
	endfunction : check_burst_addr

	// Writes and reads with no addr given, of `len`+1 beats of the bus width
	task random_addresses(ovip_axi_burst_t burst, int len);
		ovip_axi_simple_wr_bursts_seq wr = ovip_axi_simple_wr_bursts_seq::type_id::create("wr");
		ovip_axi_simple_rd_bursts_seq rd = ovip_axi_simple_rd_bursts_seq::type_id::create("rd");
		wr.num_trans = 16;
		wr.burst     = burst;
		wr.min_burst_len = len;
		wr.max_burst_len = len;
		rd.num_trans = 16;
		rd.burst     = burst;
		rd.min_burst_len = len;
		rd.max_burst_len = len;
		wr.start(master_agent.sqr);
		rd.start(master_agent.sqr);
		foreach(wr.tr_pool[k]) check_burst_addr(wr.tr_pool[k], {burst.name(), " write with a random address"});
		foreach(rd.tr_pool[k]) check_burst_addr(rd.tr_pool[k], {burst.name(), " read with a random address"});
	endtask : random_addresses

	task main_phase(uvm_phase phase);
		// {AxSIZE, offset}: below, at and above half the beat
		int combos[7][2] = '{'{1, 1}, '{2, 1}, '{2, 2}, '{2, 3}, '{3, 1}, '{3, 4}, '{3, 7}};
		ovip_axi_addr_t base = 'h10000;
		super.main_phase(phase);
		phase.raise_objection(this);

		foreach(combos[c])
		begin
			unaligned_writes(base, ovip_axi_size_t'(combos[c][0]), combos[c][1], OVIP_AXI_BURST_INCR);
			base += 'h1000;
			unaligned_writes(base, ovip_axi_size_t'(combos[c][0]), combos[c][1], OVIP_AXI_BURST_FIXED);
			base += 'h1000;
		end

		more_reads_than_ids();
		random_addresses(OVIP_AXI_BURST_INCR, 255);
		random_addresses(OVIP_AXI_BURST_WRAP, 15);

		#100ns;
		`uvm_info("SIMPLE_SEQ", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_simple_bursts_seq_test

`endif
