`ifndef OVIP_AXI_MID_TEST_RESET_DROPPED_ITEMS_TEST__SV
`define OVIP_AXI_MID_TEST_RESET_DROPPED_ITEMS_TEST__SV

// A master sequence that waits for its responses across a reset.
//
// The master driver takes an item with get() and gives it back with put()
// when its transaction completes. A reset ends the transactions in flight,
// so at the reset the driver gives back every item it took and did not
// complete, with dropped_by_reset set. A sequence that waits in
// get_response() then goes on, and it can send new traffic after the release.
//
// One sequence runs three rounds in one body():
//   0. Six writes and six reads. The master's outstanding limits, the W and
//      R stalls and a late BRESP hold them in every stage of the driver when
//      the test asserts the reset, 20 cycles in. Every item must come back
//      once: the read that completed before the reset with
//      dropped_by_reset = 0, the eleven others with dropped_by_reset = 1.
//      The sequence keeps the default response queue of 8 entries, so the
//      driver must give the items back one at a time.
//   1. After the release: four writes, then four reads of the same bytes.
//      All complete, none is marked, the read data is the written data.
//   2. After a second reset with nothing in flight: the same again. An item
//      that completed in round 1 must not come back a second time.
// Then the test cuts an ovip_axi_bytestream_sequence write with a third
// reset: the sequence returns, all_okay() is 0, and the same bytes go through
// and read back after the release.

class ovip_axi_reset_dropped_items_seq extends uvm_sequence#(ovip_axi_trans);

	bit go[3];             // the test sets go[r] when round r may start
	int rounds_done = 0;   // the rounds that finished
	int checks = 0;

	`uvm_object_utils(ovip_axi_reset_dropped_items_seq)

	function new(string name = "ovip_axi_reset_dropped_items_seq");
		super.new(name);
		go[0] = 1;
	endfunction

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("RESET_DROPPED", what)
	endfunction : expect_ok

	// A full-width INCR item of `len`+1 beats on the 8B bus
	function ovip_axi_trans new_item(string name, ovip_axi_transaction_type_t tr_type, ovip_axi_addr_t addr, int len);
		ovip_axi_trans tr = ovip_axi_trans::type_id::create(name);
		tr.tr_type = tr_type;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.size    = OVIP_AXI_SIZE_8B;
		tr.addr    = addr;
		tr.len     = len;
		tr.id      = addr[11:8];
		if(tr_type == OVIP_AXI_WRITE_TRANS)
			repeat(len + 1)
			begin
				tr.data_beats.push_back({$urandom, $urandom});
				tr.strb_beats.push_back('hff);
			end
		return tr;
	endfunction : new_item

	task send_items(ovip_axi_trans items[$]);
		foreach(items[ii])
		begin
			start_item(items[ii]);
			finish_item(items[ii]);
		end
	endtask : send_items

	// One response for every item of `items`. Each response must be one of
	// the items, and no item may come back twice.
	task collect(ovip_axi_trans items[$], string what);
		bit seen[] = new[items.size()];
		repeat(items.size())
		begin
			ovip_axi_trans rsp;
			int idx = -1;
			get_response(rsp);
			foreach(items[ii]) if(items[ii] == rsp) idx = ii;
			expect_ok(idx >= 0, $sformatf("%s: a response that is no item of this round: %s", what, rsp.convert2string()));
			if(idx < 0) continue;
			expect_ok(!seen[idx], $sformatf("%s: %s came back twice", what, rsp.get_name()));
			seen[idx] = 1;
		end
	endtask : collect

	// Round 0: the items a reset finds in the driver
	task reset_round();
		ovip_axi_trans items[$];
		ovip_axi_trans wr[6], rd[6];
		wr[0] = new_item("wr0", OVIP_AXI_WRITE_TRANS, 'h100, 0);   // waits for its BRESP
		wr[1] = new_item("wr1", OVIP_AXI_WRITE_TRANS, 'h200, 7);   // in its data phase
		wr[2] = new_item("wr2", OVIP_AXI_WRITE_TRANS, 'h300, 0);   // past the limit of two writes
		wr[3] = new_item("wr3", OVIP_AXI_WRITE_TRANS, 'h400, 0);
		wr[4] = new_item("wr4", OVIP_AXI_WRITE_TRANS, 'h500, 0);
		wr[5] = new_item("wr5", OVIP_AXI_WRITE_TRANS, 'h600, 0);
		rd[0] = new_item("rd0", OVIP_AXI_READ_TRANS,  'h800, 0);   // completes before the reset
		rd[1] = new_item("rd1", OVIP_AXI_READ_TRANS,  'h900, 7);   // in its data phase
		rd[2] = new_item("rd2", OVIP_AXI_READ_TRANS,  'ha00, 0);   // its data waits behind rd1
		rd[3] = new_item("rd3", OVIP_AXI_READ_TRANS,  'hb00, 0);   // past the limit of two reads
		rd[4] = new_item("rd4", OVIP_AXI_READ_TRANS,  'hc00, 0);
		rd[5] = new_item("rd5", OVIP_AXI_READ_TRANS,  'hd00, 0);
		repeat(8) wr[1].data_delay.push_back(3);
		rd[1].rready_pattern = '{cycles:'{3, 1}, loop:1};
		foreach(wr[ii]) begin items.push_back(wr[ii]); items.push_back(rd[ii]); end

		send_items(items);
		collect(items, "round 0");

		foreach(items[ii])
			if(items[ii] == rd[0])
				expect_ok(!items[ii].dropped_by_reset && items[ii].data_beats.size() == 1,
					$sformatf("round 0: rd0 completed before the reset, it came back with dropped_by_reset=%0d and %0d data beats",
						items[ii].dropped_by_reset, items[ii].data_beats.size()));
			else
				expect_ok(items[ii].dropped_by_reset,
					$sformatf("round 0: %s was in the driver at the reset, it came back with dropped_by_reset=0", items[ii].get_name()));
	endtask : reset_round

	// Rounds 1 and 2: traffic that completes
	task clean_round(int round, ovip_axi_addr_t base);
		ovip_axi_trans wr[$], rd[$];
		string what = $sformatf("round %0d", round);
		for(int ii = 0; ii < 4; ii++)
		begin
			wr.push_back(new_item($sformatf("wr%0d", ii), OVIP_AXI_WRITE_TRANS, base + ii * 'h100, 3));
			rd.push_back(new_item($sformatf("rd%0d", ii), OVIP_AXI_READ_TRANS,  base + ii * 'h100, 3));
		end
		send_items(wr);
		collect(wr, {what, " writes"});
		send_items(rd);
		collect(rd, {what, " reads"});
		foreach(wr[ii])
		begin
			ovip_axi_trans w = wr[ii];
			ovip_axi_trans r = rd[ii];
			expect_ok(!w.dropped_by_reset && w.resp == OVIP_AXI_RESP_OKAY,
				$sformatf("%s: %s came back with dropped_by_reset=%0d resp=%s", what, w.get_name(), w.dropped_by_reset, w.resp.name()));
			expect_ok(!r.dropped_by_reset && r.resp == OVIP_AXI_RESP_OKAY && r.data_beats.size() == 4,
				$sformatf("%s: %s came back with dropped_by_reset=%0d resp=%s and %0d data beats", what, r.get_name(), r.dropped_by_reset, r.resp.name(), r.data_beats.size()));
			foreach(w.data_beats[b])
				if(b < r.data_beats.size())
					expect_ok(r.data_beats[b] == w.data_beats[b],
						$sformatf("%s: %s beat %0d is 0x%0x, the write was 0x%0x", what, r.get_name(), b, r.data_beats[b], w.data_beats[b]));
		end
	endtask : clean_round

	virtual task body();
		reset_round();
		rounds_done = 1;
		wait(go[1]);
		clean_round(1, 'h2000);
		rounds_done = 2;
		wait(go[2]);
		clean_round(2, 'h3000);
		rounds_done = 3;
	endtask : body

endclass : ovip_axi_reset_dropped_items_seq


class ovip_axi_mid_test_reset_dropped_items_test extends ovip_axi_mid_test_reset_test;

	ovip_axi_reset_dropped_items_seq seq;
	bit bytestream_returned;

	`uvm_component_utils(ovip_axi_mid_test_reset_dropped_items_test)

	function new(string name = "ovip_axi_mid_test_reset_dropped_items_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.num_outstanding_wr_transactions = 2;
		master_cfg.num_outstanding_rd_transactions = 2;
		// round 0: read data at once, BRESP long after the reset
		slave_seq.min_rdata_delay = 0;
		slave_seq.max_rdata_delay = 0;
		slave_seq.min_bresp_delay = 60;
		slave_seq.max_bresp_delay = 60;
	endfunction : build_phase

	// Waits until the sequence finished `rounds` rounds, `max_cycles` at most.
	// 1 when it did.
	task wait_rounds(int rounds, int max_cycles, string what, output bit ok);
		repeat(max_cycles)
		begin
			if(seq.rounds_done >= rounds) break;
			@(master_vif.monitor_cb);
		end
		ok = (seq.rounds_done >= rounds);
		if(!ok)
			`uvm_error("RESET_DROPPED", $sformatf("%s: the sequence finished %0d round(s) of %0d", what, seq.rounds_done, rounds))
	endtask : wait_rounds

	// The responder anew after a reset that hit traffic in flight, as in
	// ovip_axi_mid_test_reset_inflight_test
	task restart_slave_seq();
		slave_seq.kill();
		slave_seq = ovip_axi_base_slave_sequence::type_id::create("slave_seq");
		slave_seq.mem = mem;
		slave_seq.min_bresp_delay = 0;
		slave_seq.max_bresp_delay = 2;
		fork slave_seq.start(slave_agent.sqr); join_none
	endtask : restart_slave_seq

	// A bytestream write of 16 bursts of 4 beats, cut by a reset 40 cycles in:
	// the first burst is over by then, and the 64 beats are not
	task bytestream_round();
		ovip_axi_bytestream_sequence wr  = ovip_axi_bytestream_sequence::type_id::create("wr_cut");
		ovip_axi_bytestream_sequence wr2 = ovip_axi_bytestream_sequence::type_id::create("wr_again");
		ovip_axi_bytestream_sequence rd  = ovip_axi_bytestream_sequence::type_id::create("rd_back");
		int dropped = 0;

		wr.addr = 'h5000;
		wr.max_len = 3;
		wr.max_data_delay = 3;
		repeat(512) wr.data.push_back($urandom);
		bytestream_returned = 0;
		fork
			begin
				wr.start(master_agent.sqr);
				bytestream_returned = 1;
			end
		join_none
		repeat(40) @(master_vif.monitor_cb);
		pulse_reset();

		if(!bytestream_returned)
			`uvm_error("RESET_DROPPED", "the bytestream sequence did not return after the reset")
		foreach(wr.trans[ii]) dropped += wr.trans[ii].dropped_by_reset;
		seq.expect_ok(dropped > 0 && dropped < wr.trans.size(),
			$sformatf("the bytestream write: the reset dropped %0d of its %0d bursts", dropped, wr.trans.size()));
		seq.expect_ok(!wr.all_okay(), "the bytestream write: all_okay() is 1 with bursts that a reset dropped");

		restart_slave_seq();
		wr2.addr = 'h5000;
		wr2.max_len = 3;
		wr2.data = wr.data;
		wr2.start(master_agent.sqr);
		seq.expect_ok(wr2.all_okay(), {"the bytestream write after the reset: ", wr2.worst_resp().name()});
		rd.tr_type = OVIP_AXI_READ_TRANS;
		rd.addr = 'h5000;
		rd.max_len = 3;
		rd.read_size = 512;
		rd.start(master_agent.sqr);
		seq.expect_ok(rd.all_okay() && rd.data == wr.data, "the bytestream read after the reset: the bytes are not the written ones");
	endtask : bytestream_round

	task main_phase(uvm_phase phase);
		bit ok;
		// NOTE: no super.main_phase, as in ovip_axi_mid_test_reset_inflight_test.
		// This test reuses pulse_reset() only.
		phase.raise_objection(this);
		seq = ovip_axi_reset_dropped_items_seq::type_id::create("seq");

		fork seq.start(master_agent.sqr); join_none

		// Round 0: the reset, 20 cycles into the traffic. The driver gives the
		// items back at the reset, so the sequence is past its get_response()
		// calls when pulse_reset() returns.
		repeat(20) @(master_vif.monitor_cb);
		pulse_reset();
		wait_rounds(1, 0, "after the reset", ok);

		if(ok)
		begin
			restart_slave_seq();

			// Round 1: new traffic from the same sequence
			seq.go[1] = 1;
			wait_rounds(2, 1000, "after the traffic of round 1", ok);
		end

		if(ok)
		begin
			// Round 2: a reset with nothing in flight, then traffic again
			pulse_reset();
			seq.go[2] = 1;
			wait_rounds(3, 1000, "after the traffic of round 2", ok);
		end

		if(ok) bytestream_round();

		#100ns;
		`uvm_info("RESET_DROPPED", $sformatf("%0d expect_ok(s) passed", seq.checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_mid_test_reset_dropped_items_test

`endif
