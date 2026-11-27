`ifndef OVIP_ACE_MIXED_AXI_TEST__SV
`define OVIP_ACE_MIXED_AXI_TEST__SV

// Mixed ovip_ace_agent + plain ovip_axi_agent in one test:
//   - Multiple ACE agents + plain AXI agents emit 0 [TPREGR] messages and set
//     no global factory override on ovip_axi_trans.
//   - Plain ovip_axi_agent monitor produces base ovip_axi_trans items, while
//     ovip_ace_agent monitor produces ovip_ace_trans items.
//   - With master_cfg.drive_reset_values_when_idle = 0, sending an ovip_ace_trans
//     with non-zero ACE attributes followed by a plain ovip_axi_trans on the ACE
//     sequencer drives 0 on ARDOMAIN/ARSNOOP/ARBAR and AWDOMAIN/AWSNOOP/AWBAR/AWUNIQUE.
//   - ovip_axi_scoreboard with plain AXI connected to exp_ap and ACE connected
//     to act_ap pairs and matches mixed items cleanly.

class ovip_ace_mixed_seq extends ovip_ace_base_master_sequence;
	`uvm_object_utils(ovip_ace_mixed_seq)

	function new(string name = "ovip_ace_mixed_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_axi_data_t d8[$];
		ovip_axi_strb_t s8[$];
		ovip_ace_trans  ace_wr, ace_rd;
		ovip_axi_trans  axi_wr, axi_rd;
		for(int i = 0; i < 8; i++)
		begin
			d8.push_back(ovip_axi_data_t'(64'hB000 + i));
			s8.push_back(8'hFF);
		end

		// 1. ACE WriteEvict (awunique=1, ISH) and ReadOnce (ISH) leave non-zero
		//    ACE attributes on the wires when drive_reset_values_when_idle = 0.
		ace_wr = make_write('h40, OVIP_ACE_AWSNOOP_WRITE_EVICT,
		                    OVIP_ACE_DOMAIN_INNER_SHAREABLE, d8, s8, OVIP_AXI_SIZE_8B);
		ace_wr.awunique = 1'b1;
		send(ace_wr);
		ace_rd = make_read('h40, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE,
		                   OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 0);
		send(ace_rd);
		wait_for_responses();

		// 2. Base ovip_axi_trans write + read on the ACE sequencer: driver must
		//    drive zeros on all ACE AR/AW attributes.
		axi_wr = ovip_axi_trans::type_id::create("axi_wr");
		axi_wr.tr_type    = OVIP_AXI_WRITE_TRANS;
		axi_wr.addr       = 'h100;
		axi_wr.len        = 0;
		axi_wr.size       = OVIP_AXI_SIZE_8B;
		axi_wr.burst      = OVIP_AXI_BURST_INCR;
		axi_wr.id         = 2;
		axi_wr.data_beats = '{ovip_axi_data_t'(64'hDEAD_BEEF_CAFE_0001)};
		axi_wr.strb_beats = '{8'hFF};
		send(axi_wr);
		wait_for_responses();

		axi_rd = ovip_axi_trans::type_id::create("axi_rd");
		axi_rd.tr_type = OVIP_AXI_READ_TRANS;
		axi_rd.addr    = 'h100;
		axi_rd.len     = 0;
		axi_rd.size    = OVIP_AXI_SIZE_8B;
		axi_rd.burst   = OVIP_AXI_BURST_INCR;
		axi_rd.id      = 2;
		send(axi_rd);
		wait_for_responses();
	endtask
endclass : ovip_ace_mixed_seq


class ovip_axi_plain_seq extends ovip_axi_base_master_sequence;
	`uvm_object_utils(ovip_axi_plain_seq)

	function new(string name = "ovip_axi_plain_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_axi_trans wr = ovip_axi_trans::type_id::create("plain_wr");
		ovip_axi_trans rd = ovip_axi_trans::type_id::create("plain_rd");
		wr.tr_type    = OVIP_AXI_WRITE_TRANS;
		wr.addr       = 'h100;
		wr.len        = 0;
		wr.size       = OVIP_AXI_SIZE_8B;
		wr.burst      = OVIP_AXI_BURST_INCR;
		wr.id         = 2;
		wr.data_beats = '{ovip_axi_data_t'(64'hDEAD_BEEF_CAFE_0001)};
		wr.strb_beats = '{8'hFF};
		send(wr);
		wait_for_responses();

		rd.tr_type = OVIP_AXI_READ_TRANS;
		rd.addr    = 'h100;
		rd.len     = 0;
		rd.size    = OVIP_AXI_SIZE_8B;
		rd.burst   = OVIP_AXI_BURST_INCR;
		rd.id      = 2;
		send(rd);
		wait_for_responses();
	endtask
endclass : ovip_axi_plain_seq


class ovip_ace_mixed_axi_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_mixed_axi_test)

	ovip_axi_agent_config        axi_m_cfg, axi_s_cfg;
	ovip_axi_agent               axi_master, axi_slave;
	ovip_mem                     axi_mem;
	ovip_axi_base_slave_sequence axi_slave_seq;
	ovip_ace_trans_sub           axi_log;
	ovip_axi_scoreboard          cross_sb;

	function new(string name = "ovip_ace_mixed_axi_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.drive_reset_values_when_idle = 0;
		master_cfg.supports_write_evict         = 1;
		slave_cfg.supports_write_evict          = 1;

		axi_mem = ovip_mem::type_id::create("axi_mem", this);

		axi_m_cfg = ovip_axi_agent_config::type_id::create("axi_m_cfg");
		axi_m_cfg.agent_type    = OVIP_MASTER_AGENT;
		axi_m_cfg.is_active     = UVM_ACTIVE;
		axi_m_cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		axi_m_cfg.bus_width     = OVIP_AXI_BUS_WIDTH_8B;
		axi_m_cfg.addr_width    = 32;
		axi_m_cfg.wr_id_width   = 4;
		axi_m_cfg.rd_id_width   = 4;

		axi_s_cfg = ovip_axi_agent_config::type_id::create("axi_s_cfg");
		axi_s_cfg.copy(axi_m_cfg);
		axi_s_cfg.agent_type = OVIP_SLAVE_AGENT;

		axi_master = ovip_axi_agent::type_id::create("axi_master", this);
		axi_master.cfg = axi_m_cfg;
		axi_slave = ovip_axi_agent::type_id::create("axi_slave", this);
		axi_slave.cfg = axi_s_cfg;

		axi_slave_seq = ovip_axi_base_slave_sequence::type_id::create("axi_slave_seq");
		axi_slave_seq.mem = axi_mem;

		axi_log  = ovip_ace_trans_sub::type_id::create("axi_log", this);
		cross_sb = ovip_axi_scoreboard::type_id::create("cross_sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		axi_master.mon.analysis_port.connect(axi_log.analysis_export);
		// Plain AXI on exp_ap so exp.compare(act) compares AXI fields cleanly
		axi_master.mon.analysis_port.connect(cross_sb.exp_ap);
	endfunction

	task run_phase(uvm_phase phase);
		super.run_phase(phase);
		fork
			axi_slave_seq.start(axi_slave.sqr);
		join_none
	endtask

	task main_phase(uvm_phase phase);
		ovip_ace_mixed_seq ace_seq   = ovip_ace_mixed_seq::type_id::create("ace_seq");
		ovip_axi_plain_seq plain_seq = ovip_axi_plain_seq::type_id::create("plain_seq");
		bit [7:0]          seen_ar[$];
		bit [7:0]          seen_aw[$];
		super.main_phase(phase);
		phase.raise_objection(this);

		fork : attr_watch
			forever
			begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.arvalid && master_vif.monitor_cb.arready);
				seen_ar.push_back({master_vif.monitor_cb.ardomain, master_vif.monitor_cb.arsnoop, master_vif.monitor_cb.arbar});
			end
			forever
			begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.awvalid && master_vif.monitor_cb.awready);
				seen_aw.push_back({master_vif.monitor_cb.awdomain, master_vif.monitor_cb.awsnoop, master_vif.monitor_cb.awbar, master_vif.monitor_cb.awunique});
			end
		join_none

		ace_seq.start(master_agent.sqr);
		plain_seq.start(axi_master.sqr);
		repeat(5) @(master_vif.monitor_cb);
		disable attr_watch;

		// Feed the two matching ACE items (index 2 and 3 in master_log.q) into cross_sb.act_ap.
		// UVM's default comparer checks exact dynamic type (check_type=1); clearing
		// check_type lets plain ovip_axi_trans on exp_ap compare AXI fields against ovip_ace_trans.
		expect_ok(master_log.q.size() == 4, $sformatf("expected 4 ACE monitor items, got %0d", master_log.q.size()));
		uvm_default_comparer.check_type = 0;
		cross_sb.write_act(master_log.q[2]);
		cross_sb.write_act(master_log.q[3]);
		uvm_default_comparer.check_type = 1;

		expect_ok(custom_report_server.get_id_count("TPREGR") == 0,
			"multiple ACE + AXI agents must emit 0 [TPREGR] messages");
		expect_ok(axi_log.raw_q.size() == 2 && axi_log.q.size() == 0,
			"plain ovip_axi_agent monitor must emit base ovip_axi_trans (not ovip_ace_trans)");
		expect_ok(seen_ar.size() == 2 && seen_ar[0] != 0 && seen_ar[1] == 0,
			$sformatf("base ovip_axi_trans read must drive 0 ACE AR attrs, got %p", seen_ar));
		expect_ok(seen_aw.size() == 2 && seen_aw[0] != 0 && seen_aw[1] == 0,
			$sformatf("base ovip_axi_trans write must drive 0 ACE AW attrs, got %p", seen_aw));
		expect_ok(cross_sb.matched == 2 && cross_sb.mismatches == 0,
			"cross AXI->ACE scoreboard must match both transactions");

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_mixed_axi_test

`endif
