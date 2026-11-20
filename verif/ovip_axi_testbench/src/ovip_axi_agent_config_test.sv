`ifndef OVIP_AXI_AGENT_CONFIG_TEST__SV
`define OVIP_AXI_AGENT_CONFIG_TEST__SV

// ovip_axi_agent_config on its own: the test builds config objects by hand,
// calls check_config() on each and looks at the AXI_CFG errors. No traffic.
//
// The defaults. A new config is AXI3 with the full interface.
//
// AXI4-Lite bus width. AXI4-Lite has a data bus of 32 or 64 bits (spec
// B1.1.2), so check_config() takes 4B and 8B and reports every other width.
//
// The agent's factory name. ovip_axi_agent is in the factory under its name,
// so get_type_name() gives it and an override by name finds it.
//
// copy() and clone(). A clone of a config has every field of the original.
//
// Unset fields. check_config() reports an unset bus_width or addr_width and
// a depth below 1.
//
// A read-only interface. Both agents of this test have
// OVIP_AXI_READ_ONLY_INTERFACE, so neither driver drives the VALID and
// READY wires of the write channels, also not with reset values: they stay
// Z. (On Verilator, which has no Z, the check does not run.)

class ovip_axi_agent_config_test extends ovip_axi_base_test;

	int checks = 0;

	`uvm_component_utils(ovip_axi_agent_config_test)

	function new(string name = "ovip_axi_agent_config_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.interface_type = OVIP_AXI_READ_ONLY_INTERFACE;
		slave_cfg.interface_type  = OVIP_AXI_READ_ONLY_INTERFACE;
	endfunction : build_phase

	function void expect_ok(bit ok, string what);
		if(ok) checks++;
		else `uvm_error("CFG_TEST", what)
	endfunction : expect_ok

	// A config that check_config() takes: an active AXI4 master with an 8B bus
	function ovip_axi_agent_config good_cfg(string name);
		ovip_axi_agent_config cfg = ovip_axi_agent_config::type_id::create(name);
		cfg.agent_type    = OVIP_MASTER_AGENT;
		cfg.is_active     = UVM_ACTIVE;
		cfg.protocol_type = OVIP_PROTOCOL_AXI4;
		cfg.bus_width     = OVIP_AXI_BUS_WIDTH_8B;
		cfg.addr_width    = 32;
		return cfg;
	endfunction : good_cfg

	// check_config() of `cfg` gives the errors of `errors`, each once, and no
	// other: an error that is not in the list counts as a failure of the test
	function void expect_errors(ovip_axi_agent_config cfg, string errors[$], string what);
		custom_report_server.in_order = 0;
		foreach(errors[ii]) custom_report_server.expected_errors.push_back(errors[ii]);
		void'(cfg.check_config());
		expect_ok(custom_report_server.expected_errors.size() == 0,
			$sformatf("%s: %0d of the %0d expected AXI_CFG error(s) did not come", what, custom_report_server.expected_errors.size(), errors.size()));
		custom_report_server.expected_errors.delete();
	endfunction : expect_errors

	function void defaults();
		ovip_axi_agent_config cfg = ovip_axi_agent_config::type_id::create("fresh");
		string none[$];
		expect_ok(cfg.protocol_type == OVIP_PROTOCOL_AXI3, {"a new config has protocol_type ", cfg.protocol_type.name()});
		expect_ok(cfg.interface_type == OVIP_AXI_FULL_INTERFACE, {"a new config has interface_type ", cfg.interface_type.name()});
		expect_errors(good_cfg("good"), none, "a good config");
	endfunction : defaults

	function void lite_bus_width();
		ovip_axi_bus_width_t widths[$] = '{OVIP_AXI_BUS_WIDTH_1B, OVIP_AXI_BUS_WIDTH_2B, OVIP_AXI_BUS_WIDTH_4B, OVIP_AXI_BUS_WIDTH_8B,
		                                   OVIP_AXI_BUS_WIDTH_16B, OVIP_AXI_BUS_WIDTH_32B, OVIP_AXI_BUS_WIDTH_64B, OVIP_AXI_BUS_WIDTH_128B};
		foreach(widths[ii])
		begin
			ovip_axi_agent_config cfg = good_cfg("lite");
			string errors[$], none[$];
			cfg.protocol_type = OVIP_PROTOCOL_AXI4_LITE;
			cfg.bus_width     = widths[ii];
			if(!(widths[ii] inside {OVIP_AXI_BUS_WIDTH_4B, OVIP_AXI_BUS_WIDTH_8B}))
				errors.push_back("AXI_CFG.*bus_width.*must be OVIP_AXI_BUS_WIDTH_4B or OVIP_AXI_BUS_WIDTH_8B on AXI-Lite");
			expect_errors(cfg, errors, {"AXI4-Lite with ", widths[ii].name()});
			// the same width is fine on AXI4
			cfg.protocol_type = OVIP_PROTOCOL_AXI4;
			expect_errors(cfg, none, {"AXI4 with ", widths[ii].name()});
		end
	endfunction : lite_bus_width

	// Every field set away from its default, then clone(): the clone has
	// every value
	function void copy_all();
		ovip_axi_agent_config src = ovip_axi_agent_config::type_id::create("src");
		ovip_axi_agent_config dst;
		src.is_active                          = UVM_ACTIVE;
		src.agent_type                         = OVIP_SLAVE_AGENT;
		src.agent_tag                          = "copy_tag";
		src.protocol_type                      = OVIP_PROTOCOL_AXI4;
		src.interface_type                     = OVIP_AXI_READ_ONLY_INTERFACE;
		src.bus_width                          = OVIP_AXI_BUS_WIDTH_16B;
		src.addr_width                         = 40;
		src.wr_id_width                        = 5;
		src.rd_id_width                        = 6;
		src.len_width                          = 4;
		src.size_width                         = 2;
		src.awuser_width                       = 1;
		src.wuser_width                        = 2;
		src.buser_width                        = 3;
		src.aruser_width                       = 4;
		src.ruser_width                        = 5;
		src.awlock_en                          = 1;
		src.awcache_en                         = 1;
		src.awprot_en                          = 1;
		src.awqos_en                           = 1;
		src.awregion_en                        = 1;
		src.arlock_en                          = 1;
		src.arcache_en                         = 1;
		src.arprot_en                          = 1;
		src.arqos_en                           = 1;
		src.arregion_en                        = 1;
		src.drive_reset_values_when_idle       = 0;
		src.wr_out_of_order_depth              = 2;
		src.wr_resp_out_of_order_depth         = 3;
		src.rd_out_of_order_depth              = 4;
		src.wr_interleave_depth                = 5;
		src.rd_interleave_depth                = 6;
		src.wr_scheduling_alg                  = OVIP_AXI_SCH_ALG_ROUND_ROBIN;
		src.rd_scheduling_alg                  = OVIP_AXI_SCH_ALG_ALWAYS_LAST;
		src.allow_wdata_out_of_aw_order        = 1;
		src.num_outstanding_transactions       = 7;
		src.num_outstanding_wr_transactions    = 8;
		src.num_outstanding_rd_transactions    = 9;
		src.tr_timeout_us                      = 77;
		src.auto_byte_lanes_alignment          = 0;
		src.randomize_unstrobed_wdata          = 1;
		src.randomize_unused_rdata             = 1;
		src.check_undefined_data_lanes         = 1;
		src.randomize_idle_payload             = 1;
		src.awready_waits_for_wvalid           = 1;
		src.suppress_delayed_slave_seq_warning = 1;
		src.enable_trans_log                   = 1;
		src.trans_log_file                     = "copy_a.log";
		src.trans_log_combined_file            = "copy_b.log";
		src.trans_log_format                   = OVIP_AXI_TRANS_LOG_RAW;
		src.default_arready_pattern            = '{cycles:'{1, 2}, loop:1};
		src.default_awready_pattern            = '{cycles:'{3, 4, 5}, loop:0};
		src.default_wready_pattern             = '{cycles:'{6}, loop:1};
		src.default_rready_pattern             = '{cycles:'{7, 8}, loop:0};
		src.default_bready_pattern             = '{cycles:'{9, 10, 11, 12}, loop:1};
		src.set_check_severity("AXI_MON/AXCACHE_RESERVED", UVM_INFO);
		src.set_check_action("AXI_MON/BOUNDARY_4K", UVM_NO_ACTION);
		if(!$cast(dst, src.clone()))
			`uvm_fatal("CFG_TEST", "clone() of an ovip_axi_agent_config is not an ovip_axi_agent_config")
		expect_ok(dst.is_active == src.is_active, "clone() lost is_active");
		expect_ok(dst.agent_type == src.agent_type, "clone() lost agent_type");
		expect_ok(dst.agent_tag == src.agent_tag, "clone() lost agent_tag");
		expect_ok(dst.protocol_type == src.protocol_type, "clone() lost protocol_type");
		expect_ok(dst.interface_type == src.interface_type, "clone() lost interface_type");
		expect_ok(dst.bus_width == src.bus_width, "clone() lost bus_width");
		expect_ok(dst.addr_width == src.addr_width, "clone() lost addr_width");
		expect_ok(dst.wr_id_width == src.wr_id_width, "clone() lost wr_id_width");
		expect_ok(dst.rd_id_width == src.rd_id_width, "clone() lost rd_id_width");
		expect_ok(dst.len_width == src.len_width, "clone() lost len_width");
		expect_ok(dst.size_width == src.size_width, "clone() lost size_width");
		expect_ok(dst.awuser_width == src.awuser_width, "clone() lost awuser_width");
		expect_ok(dst.wuser_width == src.wuser_width, "clone() lost wuser_width");
		expect_ok(dst.buser_width == src.buser_width, "clone() lost buser_width");
		expect_ok(dst.aruser_width == src.aruser_width, "clone() lost aruser_width");
		expect_ok(dst.ruser_width == src.ruser_width, "clone() lost ruser_width");
		expect_ok(dst.awlock_en == src.awlock_en, "clone() lost awlock_en");
		expect_ok(dst.awcache_en == src.awcache_en, "clone() lost awcache_en");
		expect_ok(dst.awprot_en == src.awprot_en, "clone() lost awprot_en");
		expect_ok(dst.awqos_en == src.awqos_en, "clone() lost awqos_en");
		expect_ok(dst.awregion_en == src.awregion_en, "clone() lost awregion_en");
		expect_ok(dst.arlock_en == src.arlock_en, "clone() lost arlock_en");
		expect_ok(dst.arcache_en == src.arcache_en, "clone() lost arcache_en");
		expect_ok(dst.arprot_en == src.arprot_en, "clone() lost arprot_en");
		expect_ok(dst.arqos_en == src.arqos_en, "clone() lost arqos_en");
		expect_ok(dst.arregion_en == src.arregion_en, "clone() lost arregion_en");
		expect_ok(dst.drive_reset_values_when_idle == src.drive_reset_values_when_idle, "clone() lost drive_reset_values_when_idle");
		expect_ok(dst.wr_out_of_order_depth == src.wr_out_of_order_depth, "clone() lost wr_out_of_order_depth");
		expect_ok(dst.wr_resp_out_of_order_depth == src.wr_resp_out_of_order_depth, "clone() lost wr_resp_out_of_order_depth");
		expect_ok(dst.rd_out_of_order_depth == src.rd_out_of_order_depth, "clone() lost rd_out_of_order_depth");
		expect_ok(dst.wr_interleave_depth == src.wr_interleave_depth, "clone() lost wr_interleave_depth");
		expect_ok(dst.rd_interleave_depth == src.rd_interleave_depth, "clone() lost rd_interleave_depth");
		expect_ok(dst.wr_scheduling_alg == src.wr_scheduling_alg, "clone() lost wr_scheduling_alg");
		expect_ok(dst.rd_scheduling_alg == src.rd_scheduling_alg, "clone() lost rd_scheduling_alg");
		expect_ok(dst.allow_wdata_out_of_aw_order == src.allow_wdata_out_of_aw_order, "clone() lost allow_wdata_out_of_aw_order");
		expect_ok(dst.num_outstanding_transactions == src.num_outstanding_transactions, "clone() lost num_outstanding_transactions");
		expect_ok(dst.num_outstanding_wr_transactions == src.num_outstanding_wr_transactions, "clone() lost num_outstanding_wr_transactions");
		expect_ok(dst.num_outstanding_rd_transactions == src.num_outstanding_rd_transactions, "clone() lost num_outstanding_rd_transactions");
		expect_ok(dst.tr_timeout_us == src.tr_timeout_us, "clone() lost tr_timeout_us");
		expect_ok(dst.auto_byte_lanes_alignment == src.auto_byte_lanes_alignment, "clone() lost auto_byte_lanes_alignment");
		expect_ok(dst.randomize_unstrobed_wdata == src.randomize_unstrobed_wdata, "clone() lost randomize_unstrobed_wdata");
		expect_ok(dst.randomize_unused_rdata == src.randomize_unused_rdata, "clone() lost randomize_unused_rdata");
		expect_ok(dst.check_undefined_data_lanes == src.check_undefined_data_lanes, "clone() lost check_undefined_data_lanes");
		expect_ok(dst.randomize_idle_payload == src.randomize_idle_payload, "clone() lost randomize_idle_payload");
		expect_ok(dst.awready_waits_for_wvalid == src.awready_waits_for_wvalid, "clone() lost awready_waits_for_wvalid");
		expect_ok(dst.suppress_delayed_slave_seq_warning == src.suppress_delayed_slave_seq_warning, "clone() lost suppress_delayed_slave_seq_warning");
		expect_ok(dst.enable_trans_log == src.enable_trans_log, "clone() lost enable_trans_log");
		expect_ok(dst.trans_log_file == src.trans_log_file, "clone() lost trans_log_file");
		expect_ok(dst.trans_log_combined_file == src.trans_log_combined_file, "clone() lost trans_log_combined_file");
		expect_ok(dst.trans_log_format == src.trans_log_format, "clone() lost trans_log_format");
		expect_ok(dst.default_arready_pattern.cycles == src.default_arready_pattern.cycles && dst.default_arready_pattern.loop == src.default_arready_pattern.loop, "clone() lost default_arready_pattern");
		expect_ok(dst.default_awready_pattern.cycles == src.default_awready_pattern.cycles && dst.default_awready_pattern.loop == src.default_awready_pattern.loop, "clone() lost default_awready_pattern");
		expect_ok(dst.default_wready_pattern.cycles == src.default_wready_pattern.cycles && dst.default_wready_pattern.loop == src.default_wready_pattern.loop, "clone() lost default_wready_pattern");
		expect_ok(dst.default_rready_pattern.cycles == src.default_rready_pattern.cycles && dst.default_rready_pattern.loop == src.default_rready_pattern.loop, "clone() lost default_rready_pattern");
		expect_ok(dst.default_bready_pattern.cycles == src.default_bready_pattern.cycles && dst.default_bready_pattern.loop == src.default_bready_pattern.loop, "clone() lost default_bready_pattern");
		expect_ok(dst.check_reports != src.check_reports && dst.check_reports.severities == src.check_reports.severities && dst.check_reports.actions == src.check_reports.actions, "clone() lost check_reports");
	endfunction : copy_all

	// An unset bus_width or addr_width, and every depth at 0, each give
	// their error. AXI4-Lite gives no second error for the same value.
	function void unset_fields();
		ovip_axi_agent_config cfg;
		string errors[$];
		string depths[$] = '{"wr_out_of_order_depth", "wr_resp_out_of_order_depth", "rd_out_of_order_depth", "wr_interleave_depth", "rd_interleave_depth"};
		foreach(depths[ii])
		begin
			cfg = good_cfg("depth");
			case(ii)
				0: cfg.wr_out_of_order_depth      = 0;
				1: cfg.wr_resp_out_of_order_depth = 0;
				2: cfg.rd_out_of_order_depth      = 0;
				3: cfg.wr_interleave_depth        = 0;
				4: cfg.rd_interleave_depth        = 0;
			endcase
			errors.delete();
			errors.push_back({"AXI_CFG.*", depths[ii], "\\(0\\) must be 1 or more"});
			expect_errors(cfg, errors, {depths[ii], " 0 on AXI4"});
			cfg.protocol_type = OVIP_PROTOCOL_AXI4_LITE;
			expect_errors(cfg, errors, {depths[ii], " 0 on AXI4-Lite"});
		end

		cfg = ovip_axi_agent_config::type_id::create("no_widths");
		errors.delete();
		errors.push_back("AXI_CFG.*bus_width is not set");
		errors.push_back("AXI_CFG.*addr_width\\(0\\) is not set");
		expect_errors(cfg, errors, "bus_width and addr_width unset");

		cfg = good_cfg("lite_no_bus");
		cfg.protocol_type = OVIP_PROTOCOL_AXI4_LITE;
		cfg.bus_width     = ovip_axi_bus_width_t'(0);
		errors.delete();
		errors.push_back("AXI_CFG.*bus_width is not set");
		expect_errors(cfg, errors, "bus_width unset on AXI4-Lite");
	endfunction : unset_fields

	function void agent_factory_name();
		uvm_factory factory = uvm_factory::get();
		expect_ok(master_agent.get_type_name() == "ovip_axi_agent", {"the type name of the agent is ", master_agent.get_type_name()});
		expect_ok(factory.find_wrapper_by_name("ovip_axi_agent") != null, "the factory has no type of the name ovip_axi_agent");
	endfunction : agent_factory_name

	task read_only_interface();
		repeat(2) @(master_vif.monitor_cb);
`ifndef VERILATOR
		expect_ok(master_vif.awvalid === 1'bz, $sformatf("read-only master: AWVALID is %b, nothing should drive it", master_vif.awvalid));
		expect_ok(master_vif.wvalid  === 1'bz, $sformatf("read-only master: WVALID is %b, nothing should drive it",  master_vif.wvalid));
		expect_ok(master_vif.bready  === 1'bz, $sformatf("read-only master: BREADY is %b, nothing should drive it",  master_vif.bready));
		expect_ok(slave_vif.awready  === 1'bz, $sformatf("read-only slave: AWREADY is %b, nothing should drive it",  slave_vif.awready));
		expect_ok(slave_vif.wready   === 1'bz, $sformatf("read-only slave: WREADY is %b, nothing should drive it",   slave_vif.wready));
		expect_ok(slave_vif.bvalid   === 1'bz, $sformatf("read-only slave: BVALID is %b, nothing should drive it",   slave_vif.bvalid));
`endif
	endtask : read_only_interface

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		defaults();
		lite_bus_width();
		agent_factory_name();
		copy_all();
		unset_fields();
		read_only_interface();

		`uvm_info("CFG_TEST", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_agent_config_test

`endif
