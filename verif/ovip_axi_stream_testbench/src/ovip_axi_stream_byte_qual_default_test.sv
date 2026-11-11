`ifndef OVIP_AXI_STREAM_BYTE_QUAL_DEFAULT_TEST__SV
`define OVIP_AXI_STREAM_BYTE_QUAL_DEFAULT_TEST__SV

// The byte qualifiers the master driver drives for a beat that the item
// gives no entry for (spec section 3.1.2): TKEEP all HIGH, TSTRB = TKEEP.
//   1. keep_beats only, shorter than the packet. Beat 0 has two null bytes:
//      TSTRB = TKEEP on the wire, so no reserved TKEEP=0 TSTRB=1 byte and no
//      AXIS_MON/BYTE_QUAL. Beat 1 has no entry: all data bytes.
//   2. Neither queue: all data bytes.
//   3. Both queues: driven as given (two position bytes).
class ovip_axi_stream_byte_qual_default_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_byte_qual_default_test)

	function new(string name = "ovip_axi_stream_byte_qual_default_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	// TKEEP and TSTRB of one beat, as the receiver's monitor sampled them
	function void check_beat(string what, int pkt, int beat, bit [3:0] keep, bit [3:0] strb);
		ovip_axi_stream_trans tr = rx_log.q[pkt];
		if(tr.keep_beats[beat] != keep || tr.strb_beats[beat] != strb)
			`uvm_error("BYTE_QUAL_TEST", $sformatf("%s, beat %0d: TKEEP=%04b TSTRB=%04b on the wire, expected TKEEP=%04b TSTRB=%04b",
				what, beat, tr.keep_beats[beat][3:0], tr.strb_beats[beat][3:0], keep, strb))
	endfunction

	task main_phase(uvm_phase phase);
		ovip_axi_stream_trans keep_only = ovip_axi_stream_trans::type_id::create("keep_only");
		ovip_axi_stream_trans neither   = ovip_axi_stream_trans::type_id::create("neither");
		ovip_axi_stream_trans both      = ovip_axi_stream_trans::type_id::create("both");
		super.main_phase(phase);
		phase.raise_objection(this);

		keep_only.data_beats = '{32'h0000_BEEF, 32'hAABB_CCDD};
		keep_only.keep_beats = '{4'b0011};
		neither.data_beats   = '{32'hCAFE_F00D};
		both.data_beats      = '{32'h1234_5678};
		both.keep_beats      = '{4'b1111};
		both.strb_beats      = '{4'b0101};
		send_items('{keep_only, neither, both});
		repeat(10) @(posedge tx_vif.aclk);

		if(rx_log.q.size() != 3)
			`uvm_error("BYTE_QUAL_TEST", $sformatf("the receiver's monitor published %0d packets, 3 sent", rx_log.q.size()))
		else
		begin
			check_beat("keep_beats only",     0, 0, 4'b0011, 4'b0011);
			check_beat("keep_beats only",     0, 1, 4'b1111, 4'b1111);
			check_beat("no qualifier queue",  1, 0, 4'b1111, 4'b1111);
			check_beat("both queues",         2, 0, 4'b1111, 4'b0101);
		end
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_byte_qual_default_test

`endif
