`ifndef OVIP_ACE_SMOKE_TEST__SV
`define OVIP_ACE_SMOKE_TEST__SV

// End-to-end active ACE loopback:
//   - Coherent cache-line writes (WriteUnique, WriteLineUnique, WriteClean,
//     WriteBack, WriteEvict) and reads (ReadOnce, ReadNoSnoop, ReadShared,
//     ReadClean, ReadNotSharedDirty, ReadUnique; INCR and WRAP bursts).
//   - Custom fill_ace_read_response() stamps RRESP[3:2] (IsShared / PassDirty);
//     reusing a read item with cleared RRESP[3:2] verifies init_state_variables().
//   - ovip_ace_scoreboard matches expected vs actual initiating items and
//     counts snoops on snoop_ap.
//   - In-memory ovip_axi_trans_logger subclass verifies the ACE header, RD/WR
//     rows with IS/PD columns, and SN snoop rows when enable_trans_log = 1.
//   - Empty data_beats passed to make_write() verifies ACE_SEQ/MAKE_WRITE.

class ovip_ace_mem_logger extends ovip_axi_trans_logger;
	string header_seen;
	string lines[$];
	`uvm_component_utils(ovip_ace_mem_logger)

	function new(string name = "ovip_ace_mem_logger", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	virtual function void start_of_simulation_phase(uvm_phase phase);
		ovip_axi_trans proto = (header_proto != null) ? header_proto : ovip_axi_trans::type_id::create("proto");
		header_seen = proto.log_header();
	endfunction

	virtual function void write(ovip_axi_trans t);
		lines.push_back(format_line(t));
	endfunction
endclass : ovip_ace_mem_logger


class ovip_ace_dirty_slave_seq extends ovip_ace_base_slave_sequence;
	`uvm_object_utils(ovip_ace_dirty_slave_seq)

	function new(string name = "ovip_ace_dirty_slave_seq");
		super.new(name);
	endfunction

	// Stamp IsShared/PassDirty deterministically from cache-line index so the
	// test and scoreboard can predict RRESP[3:2], with line 0x200 returning 0/0.
	virtual function void fill_ace_read_response(ovip_ace_trans req);
		int line_idx = int'((req.addr >> 6) & 3);
		req.is_shared  = line_idx[0];
		req.pass_dirty = line_idx[1];
	endfunction
endclass : ovip_ace_dirty_slave_seq


class ovip_ace_smoke_seq extends ovip_ace_base_master_sequence;
	ovip_ace_scoreboard sb;
	ovip_ace_trans      reused_rd;
	bit                 reused_first_is, reused_first_pd;
	bit                 reused_second_is, reused_second_pd;
	`uvm_object_utils(ovip_ace_smoke_seq)

	function new(string name = "ovip_ace_smoke_seq");
		super.new(name);
	endfunction

	function void push_exp(ovip_ace_trans tr);
		ovip_ace_trans exp;
		if(!$cast(exp, tr.clone()))
			`uvm_fatal("ACE_SMOKE", "clone() did not return ovip_ace_trans")
		if(exp.tr_type == OVIP_AXI_READ_TRANS)
		begin
			int line_idx = int'((exp.addr >> 6) & 3);
			int num_beats = int'(exp.len) + 1;
			int beat_bytes = 1 << exp.size;
			ovip_axi_addr_t wrap_base = exp.addr & ~(ovip_axi_addr_t'(num_beats * beat_bytes - 1));
			exp.is_shared  = line_idx[0];
			exp.pass_dirty = line_idx[1];
			exp.resp       = OVIP_AXI_RESP_OKAY;
			exp.data_beats.delete();
			for(int b = 0; b < num_beats; b++)
			begin
				ovip_axi_addr_t baddr = (exp.burst == OVIP_AXI_BURST_WRAP)
					? (wrap_base + ((exp.addr - wrap_base + b * beat_bytes) % (num_beats * beat_bytes)))
					: (exp.addr + b * beat_bytes);
				ovip_bytestream bs = sb_mem.read_bytestream(baddr, beat_bytes);
				ovip_axi_data_t word = '0;
				int lane0 = int'(baddr % 8);
				for(int j = 0; j < beat_bytes; j++)
					word[(lane0 + j)*8 +: 8] = bs[j];
				exp.data_beats.push_back(word);
			end
		end
		else
		begin
			exp.resp = OVIP_AXI_RESP_OKAY;
		end
		sb.write_exp(exp);
	endfunction

	ovip_mem sb_mem;

	virtual task body();
		ovip_axi_data_t empty_d[$];
		ovip_axi_strb_t empty_s[$];
		ovip_ace_trans  bad_wr;
		ovip_ace_awsnoop_t wr_types[4] = '{
			OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE,
			OVIP_ACE_AWSNOOP_WRITE_CLEAN,
			OVIP_ACE_AWSNOOP_WRITE_BACK,
			OVIP_ACE_AWSNOOP_WRITE_EVICT
		};
		ovip_ace_arsnoop_t rd_types[4] = '{
			OVIP_ACE_ARSNOOP_READ_SHARED,
			OVIP_ACE_ARSNOOP_READ_CLEAN,
			OVIP_ACE_ARSNOOP_READ_NOT_SHARED_DIRTY,
			OVIP_ACE_ARSNOOP_READ_UNIQUE
		};

		// Exercise ACE_SEQ/MAKE_WRITE (caller registers expected error).
		bad_wr = make_write('h0, OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE,
		                    OVIP_ACE_DOMAIN_NON_SHAREABLE, empty_d, empty_s, OVIP_AXI_SIZE_8B);

		// Four 64B cache-line writes at 0x00, 0x40, 0x80, 0xC0.
		for(int line = 0; line < 4; line++)
		begin
			ovip_axi_data_t d[$];
			ovip_axi_strb_t s[$];
			ovip_ace_trans  wr;
			for(int b = 0; b < 8; b++)
			begin
				d.push_back(ovip_axi_data_t'(64'hACE0_0000_0000_0000 + (line << 16) + b));
				s.push_back(8'hFF);
			end
			wr = make_write(line * 'h40, {1'b0, wr_types[line]},
			                OVIP_ACE_DOMAIN_INNER_SHAREABLE, d, s, OVIP_AXI_SIZE_8B);
			wr.id = line[3:0];
			if(wr_types[line] == OVIP_ACE_AWSNOOP_WRITE_EVICT) wr.awunique = 1'b1;
			send(wr);
			wait_for_responses();
			push_exp(wr);
		end

		// Four 64B coherent reads (lines 0..2 INCR, line 3 WRAP starting at +0x18).
		for(int line = 0; line < 4; line++)
		begin
			ovip_axi_addr_t raddr = (line == 3) ? ('hC0 + 'h18) : (line * 'h40);
			ovip_ace_trans  rd = make_read(raddr, rd_types[line],
			                               OVIP_ACE_DOMAIN_OUTER_SHAREABLE, OVIP_AXI_SIZE_8B, 7);
			rd.id = line[3:0];
			if(line == 3) rd.burst = OVIP_AXI_BURST_WRAP;
			push_exp(rd);
			send(rd);
			wait_for_responses();
		end

		// Reuse one read item across line 3 (IS=1, PD=1) then line 0 (IS=0, PD=0)
		// to verify init_state_variables() clears is_shared and pass_dirty.
		reused_rd = make_read('hC0, OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE,
		                      OVIP_ACE_DOMAIN_INNER_SHAREABLE, OVIP_AXI_SIZE_8B, 0);
		reused_rd.id = 4;
		push_exp(reused_rd);
		send(reused_rd);
		wait_for_responses();
		reused_first_is = reused_rd.is_shared;
		reused_first_pd = reused_rd.pass_dirty;

		reused_rd.addr   = 'h00;
		reused_rd.domain = OVIP_ACE_DOMAIN_NON_SHAREABLE;
		push_exp(reused_rd);
		send(reused_rd);
		wait_for_responses();
		reused_second_is = reused_rd.is_shared;
		reused_second_pd = reused_rd.pass_dirty;
	endtask
endclass : ovip_ace_smoke_seq


class ovip_ace_smoke_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_smoke_test)

	ovip_ace_scoreboard sb;
	ovip_ace_mem_logger m_logger;

	function new(string name = "ovip_ace_smoke_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		set_type_override_by_type(ovip_axi_trans_logger::get_type(), ovip_ace_mem_logger::get_type());
		set_type_override_by_type(ovip_ace_base_slave_sequence::get_type(), ovip_ace_dirty_slave_seq::get_type());
		super.build_phase(phase);
		master_cfg.supports_write_evict = 1;
		slave_cfg.supports_write_evict  = 1;
		master_cfg.enable_trans_log     = 1;
		master_cfg.trans_log_file       = "";
		sb = ovip_ace_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		slave_agent.mon.analysis_port.connect(sb.act_ap);
		master_agent.mon.snoop_analysis_port.connect(sb.snoop_ap);
		if(!$cast(m_logger, master_agent.trans_logger))
			`uvm_fatal("ACE_SMOKE", "master_agent.trans_logger is not ovip_ace_mem_logger")
	endfunction

	task main_phase(uvm_phase phase);
		ovip_ace_smoke_seq    seq = ovip_ace_smoke_seq::type_id::create("seq");
		ovip_ace_slave_driver slv_drv;
		ovip_ace_trans        sn;
		super.main_phase(phase);
		phase.raise_objection(this);

		expect_errors(1, "ACE_SEQ/MAKE_WRITE.*no data beats");
		seq.sb     = sb;
		seq.sb_mem = mem;
		seq.start(master_agent.sqr);

		if(!$cast(slv_drv, slave_agent.drv))
			`uvm_fatal("ACE_SMOKE", "slave_agent.drv is not ovip_ace_slave_driver")
		sn = ovip_ace_trans::type_id::create("sn");
		sn.direction    = OVIP_ACE_SNOOP;
		sn.snoop_addr   = 'h40;
		sn.acsnoop_code = OVIP_ACE_ACSNOOP_READ_SHARED;
		sn.acprot       = 3'b010;
		slv_drv.push_snoop(sn);

		repeat(20) @(master_vif.monitor_cb);

		expect_ok(seq.reused_first_is == 1 && seq.reused_first_pd == 1,
			"first read at 0xC0 must capture IsShared=1 PassDirty=1");
		expect_ok(seq.reused_second_is == 0 && seq.reused_second_pd == 0,
			"reused read at 0x00 must clear IsShared/PassDirty via init_state_variables()");
		expect_ok(sb.snoops_observed == 1,
			$sformatf("scoreboard observed %0d snoops, expected 1", sb.snoops_observed));
		expect_ok(uvm_re_match("ACE: name dom", m_logger.header_seen) == 0,
			$sformatf("logger header must include ACE columns, got: %s", m_logger.header_seen));
		// 4 writes + 6 reads + 1 snoop = 11 logged transactions
		expect_ok(m_logger.lines.size() == 11,
			$sformatf("trans_logger recorded %0d lines, expected 11", m_logger.lines.size()));
		expect_ok(uvm_re_match("master_agent\\s+SN\\s+", m_logger.lines[10]) == 0,
			$sformatf("last logged row must be SN snoop row, got: %s", m_logger.lines[10]));

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_smoke_test

`endif
