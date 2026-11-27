`ifndef OVIP_ACE_LITE_TEST__SV
`define OVIP_ACE_LITE_TEST__SV

// OVIP_ACE_PROFILE_ACE_LITE active pair:
//   - Legal subset (Tables D11-1, D11-2): WriteNoSnoop, WriteUnique,
//     WriteLineUnique, ReadNoSnoop, ReadOnce, CleanShared, plus DVMMessage
//     (not flagged by ACE_LITE_TRANS): 0 errors.
//   - RACK, WACK and RRESP[3:2] stay 0 on every clock edge.
//   - push_snoop() on ACE-Lite slave driver reports ACE_SLAVE_DRV/SNOOP and
//     drops the snoop.
//   - Coherent read (ReadShared) and memory-update write (WriteBack) report
//     ACE_MON/ACE_LITE_TRANS.

class ovip_ace_lite_seq extends ovip_ace_base_master_sequence;
	bit send_illegal = 0;
	`uvm_object_utils(ovip_ace_lite_seq)

	function new(string name = "ovip_ace_lite_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_axi_data_t d1[$] = '{ovip_axi_data_t'(64'h1122_3344_5566_7788)};
		ovip_axi_strb_t s1[$] = '{8'hFF};
		ovip_axi_data_t d8[$];
		ovip_axi_strb_t s8[$];
		for(int i = 0; i < 8; i++)
		begin
			d8.push_back(ovip_axi_data_t'(64'hA17E_0000 + i));
			s8.push_back(8'hFF);
		end

		if(!send_illegal)
		begin
			send(make_write('h00, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, OVIP_ACE_DOMAIN_NON_SHAREABLE,   d1, s1, OVIP_AXI_SIZE_8B));
			send(make_write('h08, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE, OVIP_ACE_DOMAIN_INNER_SHAREABLE, d1, s1, OVIP_AXI_SIZE_8B));
			send(make_write('h40, OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE,              OVIP_ACE_DOMAIN_OUTER_SHAREABLE, d8, s8, OVIP_AXI_SIZE_8B));
			wait_for_responses();

			send(make_read('h00, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, OVIP_ACE_DOMAIN_NON_SHAREABLE,   OVIP_AXI_SIZE_8B, 0));
			send(make_read('h08, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 0));
			send(make_read('h40, OVIP_ACE_ARSNOOP_CLEAN_SHARED,               OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_AXI_SIZE_8B, 7));
			send(make_read('h80, OVIP_ACE_ARSNOOP_DVM_MESSAGE,                OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 0));
			wait_for_responses();
		end
		else
		begin
			send(make_read('h40,  OVIP_ACE_ARSNOOP_READ_SHARED, OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 7));
			send(make_write('h80, OVIP_ACE_AWSNOOP_WRITE_BACK,  OVIP_ACE_DOMAIN_INNER_SHAREABLE, d8, s8, OVIP_AXI_SIZE_8B));
			wait_for_responses();
		end
	endtask
endclass : ovip_ace_lite_seq


class ovip_ace_lite_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_lite_test)

	function new(string name = "ovip_ace_lite_test", uvm_component parent);
		super.new(name, parent);
		default_profile = OVIP_ACE_PROFILE_ACE_LITE;
	endfunction

	task main_phase(uvm_phase phase);
		ovip_ace_lite_seq     legal_seq   = ovip_ace_lite_seq::type_id::create("legal_seq");
		ovip_ace_lite_seq     illegal_seq = ovip_ace_lite_seq::type_id::create("illegal_seq");
		ovip_ace_slave_driver slv_drv;
		ovip_ace_trans        sn;
		bit                   bad_tieoff = 0;
		super.main_phase(phase);
		phase.raise_objection(this);

		fork : lite_watch
			forever
			begin
				@(master_vif.monitor_cb iff master_vif.monitor_cb.aresetn);
				if(master_vif.monitor_cb.rack !== 1'b0 || master_vif.monitor_cb.wack !== 1'b0)
					bad_tieoff = 1;
				if(master_vif.monitor_cb.rvalid && master_vif.monitor_cb.rresp[3:2] !== 2'b00)
					bad_tieoff = 1;
			end
		join_none

		legal_seq.start(master_agent.sqr);

		// push_snoop() on ACE-Lite is rejected and dropped
		if(!$cast(slv_drv, slave_agent.drv))
			`uvm_fatal("ACE_LITE", "slave_agent.drv cast failed")
		expect_errors(1, "ACE_SLAVE_DRV/SNOOP");
		sn = ovip_ace_trans::type_id::create("sn");
		sn.direction    = OVIP_ACE_SNOOP;
		sn.snoop_addr   = 'h40;
		sn.acsnoop_code = OVIP_ACE_ACSNOOP_READ_SHARED;
		slv_drv.push_snoop(sn);

		// Coherent read + WriteBack in ACE-Lite -> ACE_MON/ACE_LITE_TRANS on both monitors
		expect_errors(2, "ACE_MON/ACE_LITE_TRANS.*ReadShared");
		expect_errors(2, "ACE_MON/ACE_LITE_TRANS.*WriteBack");
		illegal_seq.send_illegal = 1;
		illegal_seq.start(master_agent.sqr);

		repeat(5) @(master_vif.monitor_cb);
		disable lite_watch;

		expect_ok(!bad_tieoff, "RACK, WACK and RRESP[3:2] must stay 0 in ACE-Lite");
		expect_ok(master_snoop_log.q.size() == 0, "dropped ACE-Lite snoop must never appear on wire");
		expect_ok(master_log.q.size() == 9, $sformatf("expected 9 transactions, got %0d", master_log.q.size()));

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_lite_test

`endif
