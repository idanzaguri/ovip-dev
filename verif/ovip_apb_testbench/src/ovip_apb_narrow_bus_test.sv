`ifndef OVIP_APB_NARROW_BUS_TEST__SV
`define OVIP_APB_NARROW_BUS_TEST__SV

// Counts and absorbs the master driver's APB_DRV/TR_CHK/WIDTH warnings.
class ovip_apb_tr_chk_catcher extends uvm_report_catcher;
	int caught;

	function new(string name = "ovip_apb_tr_chk_catcher");
		super.new(name);
	endfunction

	function action_e catch();
		if(get_severity() == UVM_WARNING && get_id() == "REQ/APB_DRV/TR_CHK/WIDTH")
		begin
			caught++;
			return CAUGHT;
		end
		return THROW;
	endfunction
endclass : ovip_apb_tr_chk_catcher


// Eight writes with apb_write's default strb argument, one bus word each,
// then a read of every word, checked.
class ovip_apb_narrow_bus_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_narrow_bus_seq)

	int unsigned data_width = 4;   // the agent's cfg.data_width, in bytes

	function new(string name = "ovip_apb_narrow_bus_seq");
		super.new(name);
	endfunction

	function ovip_apb_data_t word(int ii);
		return (32'hA1B2_C3D4 + ii*32'h0101_0101) & ((ovip_apb_data_t'(1) << data_width*8) - 1);
	endfunction

	virtual task body();
		ovip_apb_data_t rdata;
		bit slverr;
		for(int ii = 0; ii < 8; ii++)
		begin
			apb_write('h40 + ii*data_width, word(ii), , , slverr);
			if(slverr) `uvm_error("NARROW_TEST", $sformatf("SLVERR on the write to 0x%0h", 'h40 + ii*data_width))
		end
		for(int ii = 0; ii < 8; ii++)
		begin
			apb_read('h40 + ii*data_width, rdata, slverr);
			if(slverr || rdata !== word(ii))
				`uvm_error("NARROW_TEST", $sformatf("read of 0x%0h returned 0x%0h, slverr=%0b, expected 0x%0h", 'h40 + ii*data_width, rdata, slverr, word(ii)))
		end
	endtask
endclass : ovip_apb_narrow_bus_seq


// A write and a read of the last bus word below `limit`, which must be OKAY
// and return the data, and of the bus word at `limit`, which must be PSLVERR
// with read data 0.
class ovip_apb_range_edge_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_range_edge_seq)

	int unsigned    data_width = 4;   // the agent's cfg.data_width, in bytes
	ovip_apb_addr_t limit;

	function new(string name = "ovip_apb_range_edge_seq");
		super.new(name);
	endfunction

	virtual task body();
		ovip_apb_data_t word = 32'hCAFE_F00D & ((ovip_apb_data_t'(1) << data_width*8) - 1);
		ovip_apb_data_t rdata;
		bit slverr;
		apb_write(limit - data_width, word, , , slverr);
		if(slverr) `uvm_error("NARROW_TEST", $sformatf("SLVERR on the write to 0x%0h, the last bus word inside the valid range", limit - data_width))
		apb_read(limit - data_width, rdata, slverr);
		if(slverr || rdata !== word)
			`uvm_error("NARROW_TEST", $sformatf("read of 0x%0h, the last bus word inside the valid range, returned 0x%0h, slverr=%0b, expected 0x%0h", limit - data_width, rdata, slverr, word))
		apb_write(limit, word, , , slverr);
		if(!slverr) `uvm_error("NARROW_TEST", $sformatf("no SLVERR on the write to 0x%0h, the first bus word outside the valid range", limit))
		apb_read(limit, rdata, slverr);
		if(!slverr || rdata !== 0)
			`uvm_error("NARROW_TEST", $sformatf("read of 0x%0h, the first bus word outside the valid range, returned 0x%0h, slverr=%0b", limit, rdata, slverr))
	endtask
endclass : ovip_apb_range_edge_seq


// Sends the one item it is given.
class ovip_apb_one_item_seq extends ovip_apb_base_master_sequence;
	`uvm_object_utils(ovip_apb_one_item_seq)

	ovip_apb_trans tr;

	function new(string name = "ovip_apb_one_item_seq");
		super.new(name);
	endfunction

	virtual task body();
		send(tr);
	endtask
endclass : ovip_apb_one_item_seq


// A 16-bit data bus (cfg.data_width = 2), APB4 with PSTRB.
//   - apb_write with its default strb argument, all ones, is a write of
//     every lane of the bus: no APB_DRV/TR_CHK/WIDTH warning, and the data reads
//     back.
//   - A strobe with a bit above the bus width that is not that default
//     still gets the warning.
//   - The completer's memory has the valid range [0, 0x102), which ends
//     inside a 4-byte word of the memory. The last bus word inside it is
//     written and read back, the first one outside is answered PSLVERR.
class ovip_apb_narrow_bus_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_narrow_bus_test)

	function new(string name = "ovip_apb_narrow_bus_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		req_cfg.data_width  = 2;
		comp_cfg.data_width = 2;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		mem.add_valid_range('h0, 'h102);
	endfunction

	task main_phase(uvm_phase phase);
		ovip_apb_narrow_bus_seq seq     = ovip_apb_narrow_bus_seq::type_id::create("seq");
		ovip_apb_one_item_seq   one     = ovip_apb_one_item_seq::type_id::create("one");
		ovip_apb_range_edge_seq at_end  = ovip_apb_range_edge_seq::type_id::create("at_end");
		ovip_apb_tr_chk_catcher catcher = new();
		super.main_phase(phase);
		phase.raise_objection(this);
		uvm_report_cb::add(null, catcher);

		seq.data_width = req_cfg.data_width;
		seq.start(req_agent.master_sqr);
		if(catcher.caught != 0)
			`uvm_error("NARROW_TEST", $sformatf("%0d APB_DRV/TR_CHK/WIDTH warning(s) for writes with apb_write's default strb on a %0d-byte bus", catcher.caught, req_cfg.data_width))

		// one write whose strobe has the first bit above the bus width set
		catcher.caught = 0;
		one.tr       = ovip_apb_trans::type_id::create("tr");
		one.tr.addr  = 'h80;
		one.tr.write = 1;
		one.tr.wdata = 'h5A;
		one.tr.strb  = (ovip_apb_strb_t'(1) << req_cfg.data_width) | 1;
		one.start(req_agent.master_sqr);
		if(catcher.caught != (req_cfg.pstrb_en ? 1 : 0))
			`uvm_error("NARROW_TEST", $sformatf("%0d APB_DRV/TR_CHK/WIDTH warning(s) for strb=0x%0h on a %0d-byte bus with pstrb_en=%0b", catcher.caught, one.tr.strb, req_cfg.data_width, req_cfg.pstrb_en))

		uvm_report_cb::delete(null, catcher);

		// the two bus words at the end of the valid range
		slave_seq.report_out_of_range = 0;   // the second one is outside on purpose
		at_end.data_width = req_cfg.data_width;
		at_end.limit      = 'h102;
		at_end.start(req_agent.master_sqr);
		#200ns;
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_narrow_bus_test


// An 8-bit data bus (cfg.data_width = 1) on APB3 agents, which have no PSTRB
// and no PPROT. The item's strb is not driven, so no value of it gets the
// warning.
class ovip_apb_narrow_bus_apb3_test extends ovip_apb_narrow_bus_test;
	`uvm_component_utils(ovip_apb_narrow_bus_apb3_test)

	function new(string name = "ovip_apb_narrow_bus_apb3_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		req_cfg.data_width     = 1;
		req_cfg.protocol_type  = OVIP_APB_PROTOCOL_APB3;
		req_cfg.pstrb_en       = 0;
		req_cfg.pprot_en       = 0;
		comp_cfg.data_width    = 1;
		comp_cfg.protocol_type = OVIP_APB_PROTOCOL_APB3;
		comp_cfg.pstrb_en      = 0;
		comp_cfg.pprot_en      = 0;
	endfunction
endclass : ovip_apb_narrow_bus_apb3_test

`endif
