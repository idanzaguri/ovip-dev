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

	ovip_axi_agent_config master_wo_cfg;
	ovip_axi_agent        master_agent_wo;
	int checks = 0;

	`uvm_component_utils(ovip_axi_master_item_test)

	function new(string name = "ovip_axi_master_item_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.protocol_type  = OVIP_PROTOCOL_AXI4;
		master_cfg.interface_type = OVIP_AXI_READ_ONLY_INTERFACE;
		slave_cfg.protocol_type   = OVIP_PROTOCOL_AXI4;

		// A write-only master sharing master_axi_if with the read-only
		// master_agent, capped at 1 outstanding transaction. Completed reads
		// on the shared interface must not decrement its outstanding counter.
		master_wo_cfg = ovip_axi_agent_config::type_id::create("master_wo_cfg");
		master_wo_cfg.agent_type                   = OVIP_MASTER_AGENT;
		master_wo_cfg.is_active                    = UVM_ACTIVE;
		master_wo_cfg.protocol_type                = OVIP_PROTOCOL_AXI4;
		master_wo_cfg.interface_type               = OVIP_AXI_WRITE_ONLY_INTERFACE;
		master_wo_cfg.bus_width                    = OVIP_AXI_BUS_WIDTH_8B;
		master_wo_cfg.addr_width                   = 40;
		master_wo_cfg.wr_id_width                  = 10;
		master_wo_cfg.rd_id_width                  = 10;
		master_wo_cfg.num_outstanding_transactions = 1;
		master_agent_wo = ovip_axi_agent::type_id::create("master_agent_wo", this);
		master_agent_wo.cfg = master_wo_cfg;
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
		seq.start(master_agent_wo.sqr);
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

	// After 4 reads completed on master_agent (read-only), master_agent_wo
	// (write-only, num_outstanding_transactions = 1) sends two writes while
	// BRESP is delayed: the second AW must wait for the first B handshake.
	task shared_interface_outstanding();
		ovip_axi_master_item_seq seq = ovip_axi_master_item_seq::type_id::create("wo_seq");
		ovip_axi_trans wr0 = ovip_axi_trans::type_id::create("wr0");
		ovip_axi_trans wr1 = ovip_axi_trans::type_id::create("wr1");
		realtime aw_times[$], b_times[$];

		slave_seq.min_bresp_delay = 6;
		slave_seq.max_bresp_delay = 6;
		wr0.tr_type = OVIP_AXI_WRITE_TRANS; wr0.burst = OVIP_AXI_BURST_INCR; wr0.size = OVIP_AXI_SIZE_8B;
		wr0.addr = 'h2000; wr0.len = 0; wr0.id = 1; wr0.data_beats = '{64'h11}; wr0.strb_beats = '{8'hFF};
		wr1.tr_type = OVIP_AXI_WRITE_TRANS; wr1.burst = OVIP_AXI_BURST_INCR; wr1.size = OVIP_AXI_SIZE_8B;
		wr1.addr = 'h2008; wr1.len = 0; wr1.id = 2; wr1.data_beats = '{64'h22}; wr1.strb_beats = '{8'hFF};
		seq.items.push_back(wr0);
		seq.items.push_back(wr1);

		fork : wo_watch
			forever begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.awvalid && master_vif.monitor_cb.awready);
				aw_times.push_back($realtime);
			end
			forever begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.bvalid && master_vif.monitor_cb.bready);
				b_times.push_back($realtime);
			end
		join_none
		seq.start(master_agent_wo.sqr);
		disable wo_watch;

		expect_ok(aw_times.size() == 2 && b_times.size() == 2 && aw_times[1] > b_times[0],
			$sformatf("write-only master with num_outstanding_transactions=1 on shared interface: aw_times=%p b_times=%p", aw_times, b_times));
	endtask : shared_interface_outstanding

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		read_with_data_delay();
		readme_alignment_example();
		read_sent_again();
		shared_interface_outstanding();

		#100ns;
		`uvm_info("MASTER_ITEM", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_master_item_test

`endif
