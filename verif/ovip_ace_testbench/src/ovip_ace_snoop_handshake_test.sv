`ifndef OVIP_ACE_SNOOP_HANDSHAKE_TEST__SV
`define OVIP_ACE_SNOOP_HANDSHAKE_TEST__SV

// Active snoop AC -> CR (-> CD) handshakes between ovip_ace_slave_driver and
// ovip_ace_master_driver:
//   - cache miss (DataTransfer=0), cache hit (DataTransfer=1, PassDirty=1,
//     WasUnique=1, 8 CD beats), and back-to-back snoops;
//   - upper wire bits above cfg.acaddr_width (32) and cfg.cddata_width (64)
//     masked by both drivers and both monitors;
//   - build_snoop_response() setting DataTransfer=1 with empty
//     snoop_data_beats reports ACE_MASTER_DRV/SNOOP and clears DataTransfer.

class ovip_ace_scripted_snoop_master_driver extends ovip_ace_master_driver;
	int mode_q[$]; // 0 = miss, 1 = hit with 8 beats (+ upper wire noise), 2 = DT=1 with empty beats
	`uvm_component_utils(ovip_ace_scripted_snoop_master_driver)

	function new(string name = "ovip_ace_scripted_snoop_master_driver", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void build_snoop_response(ovip_ace_trans snoop_tr);
		int m = mode_q.size() ? mode_q.pop_front() : 0;
		snoop_tr.snoop_data_beats.delete();
		if(m == 1)
		begin
			snoop_tr.snoop_resp = '{was_unique:1, is_shared:0, pass_dirty:1, error:0, data_transfer:1};
			for(int i = 0; i < 8; i++)
			begin
				ovip_ace_cddata_t beat = '0;
				beat[63:0] = 64'hCAFE_0000_0000_0000 + i;
				// Drive upper bits [127:64] onto the wire so slave driver and
				// monitors must apply CDDATA_MASK (64 bits).
				beat[127:64] = 64'hFEED_FACE_DEAD_BEEF;
				snoop_tr.snoop_data_beats.push_back(beat);
			end
		end
		else if(m == 2)
		begin
			snoop_tr.snoop_resp = '{was_unique:0, is_shared:1, pass_dirty:0, error:0, data_transfer:1};
		end
		else
		begin
			snoop_tr.snoop_resp = '0;
		end
	endfunction
endclass : ovip_ace_scripted_snoop_master_driver


class ovip_ace_snoop_handshake_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_snoop_handshake_test)

	function new(string name = "ovip_ace_snoop_handshake_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		set_type_override_by_type(ovip_ace_master_driver::get_type(),
		                          ovip_ace_scripted_snoop_master_driver::get_type());
		super.build_phase(phase);
	endfunction

	task main_phase(uvm_phase phase);
		ovip_ace_scripted_snoop_master_driver mdrv;
		ovip_ace_slave_driver                 sdrv;
		ovip_ace_trans                        sn[4];
		super.main_phase(phase);
		phase.raise_objection(this);

		if(!$cast(mdrv, master_agent.drv) || !$cast(sdrv, slave_agent.drv))
			`uvm_fatal("ACE_SNOOP_HS", "driver cast failed")

		// Queue 4 active snoops:
		//   sn[0]: hit with 8 CD beats + upper ACADDR/CDDATA bits set
		//   sn[1]: miss (DataTransfer=0)
		//   sn[2]: hit again (back-to-back)
		//   sn[3]: DataTransfer=1 with empty snoop_data_beats -> ACE_MASTER_DRV/SNOOP
		mdrv.mode_q = '{1, 0, 1, 2};
		expect_errors(1, "ACE_MASTER_DRV/SNOOP.*left snoop_data_beats empty");

		for(int i = 0; i < 4; i++)
		begin
			sn[i] = ovip_ace_trans::type_id::create($sformatf("sn_%0d", i));
			sn[i].direction    = OVIP_ACE_SNOOP;
			sn[i].snoop_addr   = ovip_ace_acaddr_t'(64'hDEAD_BEEF_0000_0100 + i * 'h40);
			sn[i].acsnoop_code = (i == 1) ? OVIP_ACE_ACSNOOP_CLEAN_INVALID : OVIP_ACE_ACSNOOP_READ_SHARED;
			sn[i].acprot       = 3'b010;
			sdrv.push_snoop(sn[i]);
		end

		wait(master_snoop_log.q.size() == 4 && slave_snoop_log.q.size() == 4);
		repeat(5) @(master_vif.monitor_cb);

		expect_ok(sn[0].snoop_resp.data_transfer == 1 && sn[0].snoop_data_beats.size() == 8,
			"sn[0] slave driver must capture 8 CD beats");
		expect_ok(sn[0].snoop_data_beats[0] == ovip_ace_cddata_t'(64'hCAFE_0000_0000_0000),
			$sformatf("sn[0] slave driver must mask CDDATA to 64b, got 0x%0x", sn[0].snoop_data_beats[0]));
		expect_ok(master_snoop_log.q[0].snoop_addr == 'h100,
			$sformatf("monitor must mask ACADDR to 32b, got 0x%0x", master_snoop_log.q[0].snoop_addr));
		expect_ok(master_snoop_log.q[0].compare(slave_snoop_log.q[0]),
			"master and slave monitors must reconstruct identical sn[0]");
		expect_ok(sn[1].snoop_resp.data_transfer == 0 && sn[1].snoop_data_beats.size() == 0,
			"sn[1] miss must carry 0 CD beats");
		expect_ok(sn[2].snoop_resp.data_transfer == 1 && sn[2].snoop_data_beats.size() == 8,
			"sn[2] back-to-back hit must carry 8 CD beats");
		expect_ok(sn[3].snoop_resp.data_transfer == 0 && master_snoop_log.q[3].snoop_data_beats.size() == 0,
			"sn[3] with empty beats must clear DataTransfer on the wire");

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_snoop_handshake_test

`endif
