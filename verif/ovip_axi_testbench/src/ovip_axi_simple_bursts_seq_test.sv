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
			ovip_axi_trans tr = seq.tr_pool[k];
			ovip_bytestream expected = old_bytes[k];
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

		#100ns;
		`uvm_info("SIMPLE_SEQ", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_simple_bursts_seq_test

`endif
