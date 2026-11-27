`ifndef OVIP_ACE_MID_TEST_RESET_TEST__SV
`define OVIP_ACE_MID_TEST_RESET_TEST__SV

// Mid-test reset during an active 8-beat snoop CD burst and an in-flight read:
//   - Two snoops are pushed to slave_drv (sn_cut with 8 CD beats, plus sn_queued
//     waiting behind it in snoop_request_mb), alongside an in-flight read burst.
//   - Asserting ARESETn LOW mid-CD burst:
//     * clears open_snoop, owed_rack and owed_wack in ovip_ace_monitor (so
//       report_phase emits no INCOMPLETE_SNOOP, RACK_MISSING or WACK_MISSING);
//     * flushes sn_queued from ovip_ace_slave_driver::snoop_request_mb;
//     * returns post-reset coherent writes, reads, RACK/WACK and a fresh snoop
//       to normal operation with 0 scoreboard mismatches.

class ovip_ace_reset_traffic_seq extends ovip_ace_base_master_sequence;
	ovip_ace_scoreboard sb;
	`uvm_object_utils(ovip_ace_reset_traffic_seq)

	function new(string name = "ovip_ace_reset_traffic_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_axi_data_t d8[$];
		ovip_axi_strb_t s8[$];
		ovip_ace_trans  wr, rd, exp_wr, exp_rd;
		for(int i = 0; i < 8; i++)
		begin
			d8.push_back(ovip_axi_data_t'(64'h5E70_0000 + i));
			s8.push_back(8'hFF);
		end

		wr = make_write('h80, OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE,
		                OVIP_ACE_DOMAIN_INNER_SHAREABLE, d8, s8, OVIP_AXI_SIZE_8B);
		wr.id = 1;
		if(!$cast(exp_wr, wr.clone())) `uvm_fatal("ACE_RST", "clone failed")
		exp_wr.resp = OVIP_AXI_RESP_OKAY;
		sb.write_exp(exp_wr);
		send(wr);
		wait_for_responses();

		rd = make_read('h80, OVIP_ACE_ARSNOOP_READ_SHARED,
		               OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 7);
		rd.id = 2;
		if(!$cast(exp_rd, rd.clone())) `uvm_fatal("ACE_RST", "clone failed")
		exp_rd.resp       = OVIP_AXI_RESP_OKAY;
		exp_rd.data_beats = d8;
		sb.write_exp(exp_rd);
		send(rd);
		wait_for_responses();
	endtask
endclass : ovip_ace_reset_traffic_seq


class ovip_ace_mid_test_reset_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_mid_test_reset_test)

	ovip_ace_scoreboard sb;

	function new(string name = "ovip_ace_mid_test_reset_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		set_type_override_by_type(ovip_ace_master_driver::get_type(),
		                          ovip_ace_scripted_snoop_master_driver::get_type());
		super.build_phase(phase);
		sb = ovip_ace_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		slave_agent.mon.analysis_port.connect(sb.act_ap);
		master_agent.mon.snoop_analysis_port.connect(sb.snoop_ap);
	endfunction

	task main_phase(uvm_phase phase);
		ovip_ace_scripted_snoop_master_driver mdrv;
		ovip_ace_slave_driver                 sdrv;
		ovip_ace_trans                        sn_cut, sn_queued, sn_post;
		ovip_axi_bytestream_sequence          rd_long = ovip_axi_bytestream_sequence::type_id::create("rd_long");
		ovip_ace_reset_traffic_seq            post_seq = ovip_ace_reset_traffic_seq::type_id::create("post_seq");
		super.main_phase(phase);
		phase.raise_objection(this);

		if(!$cast(mdrv, master_agent.drv) || !$cast(sdrv, slave_agent.drv))
			`uvm_fatal("ACE_RST", "driver cast failed")

		// Pre-reset: start a slow multi-beat read + two queued snoops (sn_cut
		// streams 8 CD beats; sn_queued sits in snoop_request_mb to be flushed).
		mdrv.mode_q = '{1, 1};
		rd_long.tr_type        = OVIP_AXI_READ_TRANS;
		rd_long.addr           = 'h200;
		rd_long.size           = OVIP_AXI_SIZE_8B;
		rd_long.read_size      = 128;
		rd_long.rready_pattern = '{cycles:'{2, 1}, loop:1};
		fork
			rd_long.start(master_agent.sqr);
		join_none

		sn_cut = ovip_ace_trans::type_id::create("sn_cut");
		sn_cut.direction    = OVIP_ACE_SNOOP;
		sn_cut.snoop_addr   = 'h40;
		sn_cut.acsnoop_code = OVIP_ACE_ACSNOOP_READ_SHARED;

		sn_queued = ovip_ace_trans::type_id::create("sn_queued");
		sn_queued.direction    = OVIP_ACE_SNOOP;
		sn_queued.snoop_addr   = 'hC0;
		sn_queued.acsnoop_code = OVIP_ACE_ACSNOOP_CLEAN_INVALID;

		sdrv.push_snoop(sn_cut);
		sdrv.push_snoop(sn_queued);

		// Wait until CD beats of sn_cut are actively transferring, then cut after 2 beats
		@(master_vif.monitor_cb iff (master_vif.monitor_cb.cdvalid === 1'b1 && master_vif.monitor_cb.cdready === 1'b1));
		@(master_vif.monitor_cb);
		#200ps;

		disable fork;
		set_aresetn(1'b0);
		repeat(4) @(master_vif.monitor_cb);
		master_agent.sqr.stop_sequences();
		slave_seq.kill();
		slave_agent.sqr.stop_sequences();
		repeat(4) @(master_vif.monitor_cb);
		set_aresetn(1'b1);
		@(master_vif.monitor_cb iff master_vif.monitor_cb.aresetn);
		repeat(4) @(master_vif.monitor_cb);

		// Cut snoop and flushed queued snoop must not have been published
		expect_ok(master_snoop_log.q.size() == 0,
			$sformatf("cut/queued snoops must not complete across reset, got %0d", master_snoop_log.q.size()));

		// Restart slave responder for post-reset traffic
		slave_seq = ovip_ace_base_slave_sequence::type_id::create("slave_seq_post");
		slave_seq.mem = mem;
		fork
			slave_seq.start(slave_agent.sqr);
		join_none

		mdrv.mode_q = '{1};
		post_seq.sb = sb;
		post_seq.start(master_agent.sqr);

		sn_post = ovip_ace_trans::type_id::create("sn_post");
		sn_post.direction    = OVIP_ACE_SNOOP;
		sn_post.snoop_addr   = 'h80;
		sn_post.acsnoop_code = OVIP_ACE_ACSNOOP_READ_UNIQUE;
		sdrv.push_snoop(sn_post);

		wait(sb.snoops_observed == 1);
		repeat(5) @(master_vif.monitor_cb);

		expect_ok(master_snoop_log.q.size() == 1 && master_snoop_log.q[0].snoop_addr == 'h80,
			"only post-reset snoop (0x80) must appear after reset, proving sn_queued (0xC0) was flushed");
		expect_ok(sb.matched == 2 && sb.mismatches == 0,
			"post-reset write and read must match in scoreboard");

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_mid_test_reset_test

`endif
