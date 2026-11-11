`ifndef OVIP_APB_MID_TEST_RESET_GAP_TEST__SV
`define OVIP_APB_MID_TEST_RESET_GAP_TEST__SV

// Keeps the transfers a monitor publishes, in order.
class ovip_apb_trans_collector extends uvm_subscriber#(ovip_apb_trans);
	`uvm_component_utils(ovip_apb_trans_collector)
	ovip_apb_trans seen[$];

	function new(string name = "ovip_apb_trans_collector", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	function void write(ovip_apb_trans t);
		seen.push_back(t);
	endfunction
endclass : ovip_apb_trans_collector


// A write followed by a gap of 8 idle cycles, a second write, and a read of
// each of the two addresses, checked.
class ovip_apb_gap_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_gap_seq)

	function new(string name = "ovip_apb_gap_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_apb_trans  tr = ovip_apb_trans::type_id::create("w0");
		ovip_apb_data_t rdata;
		bit slverr;

		tr.addr  = 'h10;
		tr.write = 1;
		tr.wdata = 32'h1111_1111;
		tr.strb  = '1;
		tr.delay_until_next_trans = 8;
		send(tr);

		apb_write('h20, 32'h2222_2222, , , slverr);
		apb_read('h10, rdata, slverr);
		if(slverr || rdata !== 32'h1111_1111)
			`uvm_error("MID_RST_TEST", $sformatf("read of 0x10 after the reset: 0x%0h, slverr=%0b, expected 0x11111111", rdata, slverr))
		apb_read('h20, rdata, slverr);
		if(slverr || rdata !== 32'h2222_2222)
			`uvm_error("MID_RST_TEST", $sformatf("read of 0x20 after the reset: 0x%0h, slverr=%0b, expected 0x22222222", rdata, slverr))
	endtask
endclass : ovip_apb_gap_seq


// One write to 0x50. The item stays in `tr`, and a second start() sends the
// same item again.
class ovip_apb_one_write_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_one_write_seq)

	ovip_apb_trans tr;

	function new(string name = "ovip_apb_one_write_seq");
		super.new(name);
	endfunction

	virtual task body();
		if(tr == null)
		begin
			tr = ovip_apb_trans::type_id::create("wr_tr");
			tr.addr  = 'h50;
			tr.write = 1;
			tr.wdata = 32'h5050_5050;
			tr.strb  = '1;
		end
		send(tr);
	endtask
endclass : ovip_apb_one_write_seq


// Resets that meet the master driver while it holds an item. The sequences
// keep running. In the first two the driver drives nothing: after the
// release the bus must carry no transfer from before the reset, and the
// traffic must go on.
//   1. A reset in the idle gap after a transfer. The driver has finished
//      the transfer and waits delay_until_next_trans cycles before it takes
//      the next item. It must not drive the finished transfer again: the
//      bus carries the four transfers of the sequence and no other, and
//      the three after the reset complete with the right data.
//   2. A reset on the clock edge the driver waits for, with an item it took
//      in the middle of a cycle and has not started. The driver must
//      release the item at the reset and never drive it. Which of the
//      driver's two threads wakes first on that edge is the simulator's
//      choice, so this part guards the path and passes on some simulators
//      with a driver that keeps the item.
//   3. A reset in the ACCESS of an item that was sent, and finished, once
//      before. The driver releases it at the reset, and its
//      transaction_finished must read 0: this transfer did not finish.
class ovip_apb_mid_test_reset_gap_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_mid_test_reset_gap_test)

	ovip_apb_trans_collector req_seen;

	function new(string name = "ovip_apb_mid_test_reset_gap_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		req_seen = ovip_apb_trans_collector::type_id::create("req_seen", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		req_agent.mon.analysis_port.connect(req_seen.analysis_export);
	endfunction

	function void force_presetn(bit value);
		if(!uvm_hdl_force("tb.presetn", value))
			`uvm_fatal("MID_RST_TEST", "uvm_hdl_force(tb.presetn) failed: adjust the HDL path for your testbench")
	endfunction

	task main_phase(uvm_phase phase);
		virtual ovip_apb_agent_if vif = req_agent.mon.vif;
		ovip_apb_gap_seq       gap_seq = ovip_apb_gap_seq::type_id::create("gap_seq");
		ovip_apb_one_write_seq one_seq = ovip_apb_one_write_seq::type_id::create("one_seq");
		ovip_apb_one_write_seq again   = ovip_apb_one_write_seq::type_id::create("again");
		ovip_apb_simple_rw_seq post    = ovip_apb_simple_rw_seq::type_id::create("post");
		ovip_apb_addr_t        exp_addr[4]  = '{'h10, 'h20, 'h10, 'h20};
		bit                    exp_write[4] = '{1, 1, 0, 0};
		bit                    gap_seq_done = 0;
		bit                    one_seq_done = 0;
		bit                    again_done = 0;
		int                    psel_in_reset = 0;
		super.main_phase(phase);
		phase.raise_objection(this);

		// 1. the reset in the gap: the first write completes, then two cycles
		// into its gap of 8
		fork
			begin
				gap_seq.start(req_agent.master_sqr);
				gap_seq_done = 1;
			end
		join_none
		@(posedge vif.pclk iff (vif.psel === 1'b1 && vif.penable === 1'b1 && vif.pready === 1'b1));
		repeat(2) @(posedge vif.pclk);
		#200ps;
		`uvm_info("MID_RST_TEST", "=== reset in the gap after the first write ===", UVM_LOW)
		force_presetn(0);
		repeat(3) @(posedge vif.pclk);
		#200ps;
		force_presetn(1);

		// the second write and the two reads take at most 15 cycles (up to 3
		// wait states each)
		repeat(60) @(posedge vif.pclk);
		if(!gap_seq_done)
			`uvm_error("MID_RST_TEST", "the reset in the gap: the sequence did not finish within 60 cycles of the release")
		if(req_seen.seen.size() != 4)
			`uvm_error("MID_RST_TEST", $sformatf("the reset in the gap: %0d transfer(s) on the bus, the sequence sent 4", req_seen.seen.size()))
		foreach(req_seen.seen[ii])
			if(ii >= 4 || req_seen.seen[ii].addr != exp_addr[ii] || req_seen.seen[ii].write != exp_write[ii])
				`uvm_error("MID_RST_TEST", $sformatf("the reset in the gap: transfer %0d on the bus is not the one the sequence sent at that place: %s", ii, req_seen.seen[ii].convert2string()))

		// 2. the reset on the edge the driver waits for: the item arrives 300 ps
		// after an edge, the reset 100 ps later
		#300ps;
		fork
			begin
				one_seq.start(req_agent.master_sqr);
				one_seq_done = 1;
			end
		join_none
		#100ps;
		`uvm_info("MID_RST_TEST", "=== reset while the driver holds an item it has not started ===", UVM_LOW)
		force_presetn(0);
		repeat(4)
		begin
			@(posedge vif.pclk);
			if(vif.psel !== 1'b0) psel_in_reset++;
		end
		#200ps;
		force_presetn(1);
		repeat(4) @(posedge vif.pclk);
		if(!one_seq_done)
			`uvm_error("MID_RST_TEST", "the reset under a held item: the driver did not release the item at the reset")
		if(psel_in_reset != 0)
			`uvm_error("MID_RST_TEST", $sformatf("the reset under a held item: PSEL was not LOW on %0d of the 4 clock edges of the reset", psel_in_reset))

		// traffic after the release, self-checked, at addresses from 0x100 on
		post.num_transfers = 8;
		post.data_width    = req_cfg.data_width;
		post.base_addr     = 'h100;
		post.start(req_agent.master_sqr);
		repeat(10) @(posedge vif.pclk);
		foreach(req_seen.seen[ii])
			if(req_seen.seen[ii].addr == 'h50)
				`uvm_error("MID_RST_TEST", $sformatf("the reset under a held item: the write to 0x50 from before the reset is on the bus: %s", req_seen.seen[ii].convert2string()))

		// 3. the reset in the ACCESS of an item that finished once before
		slave_seq.set_wait_states(6, 6);
		again.start(req_agent.master_sqr);
		if(!again.tr.transaction_finished)
			`uvm_error("MID_RST_TEST", "the write that completed does not have transaction_finished set")
		fork
			begin
				again.start(req_agent.master_sqr);
				again_done = 1;
			end
		join_none
		@(vif.monitor_cb iff (vif.monitor_cb.psel === 1'b1 && vif.monitor_cb.penable === 1'b1 && vif.monitor_cb.pready === 1'b0));
		#200ps;
		`uvm_info("MID_RST_TEST", "=== reset in the ACCESS of an item that finished once before ===", UVM_LOW)
		force_presetn(0);
		repeat(3) @(posedge vif.pclk);
		#200ps;
		force_presetn(1);
		repeat(4) @(posedge vif.pclk);
		if(!again_done)
			`uvm_error("MID_RST_TEST", "the reset in ACCESS: the driver did not release the item at the reset")
		if(again.tr.transaction_finished)
			`uvm_error("MID_RST_TEST", "the reset in ACCESS: the item still has transaction_finished set, from its first transfer")

		phase.drop_objection(this);
	endtask
endclass : ovip_apb_mid_test_reset_gap_test

`endif
