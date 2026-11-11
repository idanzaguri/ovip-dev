`ifndef OVIP_AXI_STREAM_WIDTH_TEST__SV
`define OVIP_AXI_STREAM_WIDTH_TEST__SV

// Signals narrower than the testbench default: a 2-byte bus, 4 bits of TID
// and of TDEST, 2 TUSER bits per byte. Through the whole test no wire may
// carry a bit above the configured width of its signal at a transfer.
//   1. ovip_axi_stream_simple_packet_seq with tdata_width = 2: its data fits
//      the bus, the scoreboard matches and the master driver has no remark.
//   2. An item that is too wide in every field. The master driver reports
//      each of the six with AXIS_DRV/TR_CHK and drives the configured bits
//      only, so the packet arrives with the fields cut to the widths.
class ovip_axi_stream_width_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_width_test)

	ovip_axi_stream_scoreboard sb;

	function new(string name = "ovip_axi_stream_width_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.tdata_width = 2;  tx_cfg.tid_width = 4;  tx_cfg.tdest_width = 4;
		rx_cfg.tdata_width = 2;  rx_cfg.tid_width = 4;  rx_cfg.tdest_width = 4;
		tx_cfg.tuser_en = 1;  tx_cfg.tuser_bits_per_byte = 2;
		rx_cfg.tuser_en = 1;  rx_cfg.tuser_bits_per_byte = 2;
		sb = ovip_axi_stream_scoreboard::type_id::create("sb", this);
	endfunction

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		rx_agent.mon.analysis_port.connect(sb.act_ap);
	endfunction

	// every transfer: no bit above the configured width on any payload wire
	task watch_upper_bits();
		forever
		begin
			@(posedge tx_vif.aclk iff (tx_vif.tvalid === 1'b1 && tx_vif.tready === 1'b1));
			if((tx_vif.tdata >> 16) != 0 || (tx_vif.tkeep >> 2) != 0 || (tx_vif.tstrb >> 2) != 0
			   || (tx_vif.tid >> 4) != 0 || (tx_vif.tdest >> 4) != 0 || (tx_vif.tuser >> 4) != 0)
				`uvm_error("WIDTH_TEST", $sformatf("a wire carries bits above its configured width: TDATA=0x%0h TKEEP=0x%0h TSTRB=0x%0h TID=0x%0h TDEST=0x%0h TUSER=0x%0h",
					tx_vif.tdata, tx_vif.tkeep, tx_vif.tstrb, tx_vif.tid, tx_vif.tdest, tx_vif.tuser))
		end
	endtask

	task main_phase(uvm_phase phase);
		ovip_axi_stream_simple_packet_seq seq     = ovip_axi_stream_simple_packet_seq::type_id::create("seq");
		ovip_axi_stream_trans             wide    = ovip_axi_stream_trans::type_id::create("wide");
		ovip_axi_stream_trans             exp     = ovip_axi_stream_trans::type_id::create("exp");
		ovip_axi_stream_id_catcher        catcher = new("catcher", "AXIS_DRV/TR_CHK");
		super.main_phase(phase);
		phase.raise_objection(this);
		fork watch_upper_bits(); join_none
		uvm_report_cb::add(null, catcher);

		// 1. the sequence on the 2-byte bus
		seq.tdata_width = 2;
		seq.num_packets = 3;
		seq.lens        = '{2, 3, 1};
		seq.ids         = '{1, 2, 3};
		seq.dests       = '{4, 5, 6};
		seq.sb_ref      = sb;
		seq.start(tx_agent.master_sqr);
		repeat(4) @(posedge tx_vif.aclk);
		if(sb.matched != 3)
			`uvm_error("WIDTH_TEST", $sformatf("the scoreboard matched %0d packets of the sequence, 3 sent", sb.matched))
		if(catcher.caught != 0)
			`uvm_error("WIDTH_TEST", $sformatf("the master driver reported %0d AXIS_DRV/TR_CHK on items that fit the widths", catcher.caught))

		// 2. an item that is too wide in every field, and what must arrive
		wide.id         = 8'h1F;           exp.id         = 8'hF;
		wide.dest       = 8'h2A;           exp.dest       = 8'hA;
		wide.data_beats = '{32'hCAFE_BEEF};  exp.data_beats = '{32'h0000_BEEF};
		wide.keep_beats = '{4'hF};         exp.keep_beats = '{4'h3};
		wide.strb_beats = '{4'hF};         exp.strb_beats = '{4'h3};
		wide.user_beats = '{8'hFF};        exp.user_beats = '{8'h0F};
		sb.exp_ap.write(exp);
		send_items('{wide});
		repeat(4) @(posedge tx_vif.aclk);
		if(sb.matched != 4)
			`uvm_error("WIDTH_TEST", "the packet of the item that is too wide did not arrive cut to the widths")
		if(catcher.caught != 6)
			`uvm_error("WIDTH_TEST", $sformatf("the master driver reported %0d AXIS_DRV/TR_CHK on the item that is too wide in 6 fields", catcher.caught))

		uvm_report_cb::delete(null, catcher);
		disable fork;
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_width_test

`endif
