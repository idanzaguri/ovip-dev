`ifndef OVIP_AXI_MASTER_ITEM_TEST__SV
`define OVIP_AXI_MASTER_ITEM_TEST__SV

// What the master driver does with the items a sequence sends it.
//
// A read with data_delay entries. A read request carries no data beats, and
// a randomized ovip_axi_trans has one data_delay entry per beat, so the
// driver must take a read whose data_delay is longer than its data_beats.
// The test builds such reads by hand and checks that each completes with
// the bytes of the memory.
//
// Data and strobes at bit 0. With auto_byte_lanes_alignment the sequence
// fills data_beats[i] and strb_beats[i] at bit 0 and the driver shifts both
// to the byte lane of the beat. The test sends the example of the README
// section "Byte-Lane Alignment" (8B bus, INCR, address 0x5, 1B beats, 4
// beats of 0xA0 to 0xA3, one strobe bit each) and checks WDATA and WSTRB of
// every beat on the wire, and the bytes in the memory.
//
// A read sent again. The driver clears data_beats of a read it accepts, so
// a read item sent a second time, now with 2 beats where it had 4, comes
// back with the 2 beats of the second read only.

// Sends the items it was given, then waits for all of them.
class ovip_axi_master_item_seq extends ovip_axi_base_master_sequence;
	ovip_axi_trans items[$];

	`uvm_object_utils(ovip_axi_master_item_seq)

	function new(string name = "ovip_axi_master_item_seq");
		super.new(name);
	endfunction

	virtual task body();
		foreach(items[ii]) send(items[ii]);
		wait_for_responses();
	endtask : body
endclass : ovip_axi_master_item_seq


class ovip_axi_master_item_test extends ovip_axi_base_test;

	int checks = 0;

	`uvm_component_utils(ovip_axi_master_item_test)

	function new(string name = "ovip_axi_master_item_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		slave_cfg.protocol_type  = OVIP_PROTOCOL_AXI4;
	endfunction : build_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("MASTER_ITEM", what)
	endfunction : expect_ok

	// An INCR read of full 8B beats at an aligned address
	function ovip_axi_trans new_read(string name, ovip_axi_addr_t addr, int len);
		ovip_axi_trans tr = ovip_axi_trans::type_id::create(name);
		tr.tr_type = OVIP_AXI_READ_TRANS;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.addr    = addr;
		tr.len     = len;
		return tr;
	endfunction : new_read

	// The beats of a read against the bytes the memory holds at its address
	function void check_read_data(ovip_axi_trans tr, string what);
		ovip_bytestream in_mem = mem.read_bytestream(tr.addr, (tr.len + 1) * 8);
		expect_ok(tr.data_beats.size() == tr.len + 1,
			$sformatf("%s: %0d data beats came back for len %0d", what, tr.data_beats.size(), tr.len));
		foreach(tr.data_beats[b])
			for(int bb = 0; bb < 8 && b <= tr.len; bb++)
				expect_ok(tr.data_beats[b][bb*8 +: 8] == in_mem[b*8 + bb],
					$sformatf("%s: beat %0d byte %0d is 0x%02x, the memory holds 0x%02x", what, b, bb, tr.data_beats[b][bb*8 +: 8], in_mem[b*8 + bb]));
	endfunction : check_read_data

	task read_with_data_delay();
		ovip_axi_master_item_seq seq = ovip_axi_master_item_seq::type_id::create("seq");
		ovip_bytestream fill;
		repeat(64) fill.push_back($urandom);
		mem.write_bytestream('h1000, fill);

		seq.items.push_back(new_read("rd_one_beat", 'h1000, 0));
		seq.items[0].data_delay = '{0};
		seq.items.push_back(new_read("rd_four_beats", 'h1020, 3));
		seq.items[1].data_delay = '{2, 0, 1, 3};
		seq.start(master_agent.sqr);

		foreach(seq.items[ii])
			check_read_data(seq.items[ii], {"a read with data_delay entries, ", seq.items[ii].get_name()});
	endtask : read_with_data_delay

	task read_sent_again();
		ovip_axi_master_item_seq seq1 = ovip_axi_master_item_seq::type_id::create("seq1");
		ovip_axi_master_item_seq seq2 = ovip_axi_master_item_seq::type_id::create("seq2");
		ovip_axi_trans rd = new_read("rd_again", 'h1000, 3);
		seq1.items.push_back(rd);
		seq1.start(master_agent.sqr);
		check_read_data(rd, "a read sent once, 4 beats");
		rd.addr = 'h1020;
		rd.len  = 1;
		seq2.items.push_back(rd);
		seq2.start(master_agent.sqr);
		check_read_data(rd, "the same read sent again, 2 beats");
	endtask : read_sent_again

	task readme_alignment_example();
		ovip_axi_master_item_seq seq = ovip_axi_master_item_seq::type_id::create("seq");
		ovip_axi_trans tr = ovip_axi_trans::type_id::create("wr_1b_beats");
		ovip_axi_data_t bus_data[$];
		ovip_axi_strb_t bus_strb[$];
		ovip_bytestream in_mem;

		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.size    = OVIP_AXI_SIZE_1B;
		tr.addr    = 'h5;
		tr.len     = 3;
		for(int ii = 0; ii < 4; ii++)
		begin
			tr.data_beats.push_back('hA0 + ii);
			tr.strb_beats.push_back(8'b0000_0001);
		end
		seq.items.push_back(tr);

		fork : w_watch
			forever
			begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.wvalid && master_vif.monitor_cb.wready);
				bus_data.push_back(master_vif.monitor_cb.wdata);
				bus_strb.push_back(master_vif.monitor_cb.wstrb);
			end
		join_none
		seq.start(master_agent.sqr);
		repeat(2) @(master_vif.monitor_cb);   // the slave sequence writes the memory on BRESP
		disable w_watch;

		expect_ok(bus_data.size() == 4, $sformatf("the README example: %0d W beats on the bus", bus_data.size()));
		foreach(bus_data[ii])
		begin
			int lane = (5 + ii) % 8;   // the byte lane of address 0x5 + ii on the 8B bus
			expect_ok(bus_data[ii] == (ovip_axi_data_t'('hA0 + ii) << (lane * 8)),
				$sformatf("the README example: beat %0d has wdata 0x%0x, its byte belongs on lane %0d", ii, bus_data[ii], lane));
			expect_ok(bus_strb[ii] == (ovip_axi_strb_t'(1) << lane),
				$sformatf("the README example: beat %0d has wstrb %0b, its byte is on lane %0d", ii, bus_strb[ii], lane));
		end
		in_mem = mem.read_bytestream('h5, 4);
		foreach(in_mem[ii])
			expect_ok((in_mem[ii] & 8'hFF) == 'hA0 + ii,
				$sformatf("the README example: the memory holds 0x%02x at 0x%0x", in_mem[ii], 'h5 + ii));
	endtask : readme_alignment_example

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		read_with_data_delay();
		readme_alignment_example();
		read_sent_again();

		#100ns;
		`uvm_info("MASTER_ITEM", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_master_item_test

`endif
