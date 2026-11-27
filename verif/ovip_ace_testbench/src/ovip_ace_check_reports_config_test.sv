`ifndef OVIP_ACE_CHECK_REPORTS_CONFIG_TEST__SV
`define OVIP_ACE_CHECK_REPORTS_CONFIG_TEST__SV

// Per-agent check report overrides (set_check_severity / set_check_action) and
// ovip_ace_agent_config::do_copy / clone / check_config validation:
//   - master_cfg ("M") sets ACE_MON/AXDOMAIN to UVM_INFO; slave_cfg ("S") sets
//     it to UVM_NO_ACTION: driving an illegal AxDOMAIN produces 1 report on M
//     (at UVM_INFO), 0 on S, 0 UVM_ERRORs, and sets monitor_error = 1 on both.
//   - check_config_clone() flips all 10 ACE-specific config fields plus AXI base
//     fields and check_reports away from defaults and verifies clone() matches.
//   - check_config_errors() exercises all 9 ACE_CFG error branches.

class ovip_ace_check_reports_config_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_check_reports_config_test)

	function new(string name = "ovip_ace_check_reports_config_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.agent_tag = "M";
		slave_cfg.agent_tag  = "S";
		master_cfg.set_check_severity("ACE_MON/AXDOMAIN", UVM_INFO);
		slave_cfg.set_check_action("ACE_MON/AXDOMAIN", UVM_NO_ACTION);
	endfunction

	function void differing_ace_fields(ovip_ace_agent_config a, ovip_ace_agent_config b, ref string names[$]);
		names.delete();
		if(a.profile                  != b.profile)                  names.push_back("profile");
		if(a.cache_line_size          != b.cache_line_size)          names.push_back("cache_line_size");
		if(a.acaddr_width             != b.acaddr_width)             names.push_back("acaddr_width");
		if(a.cddata_width             != b.cddata_width)             names.push_back("cddata_width");
		if(a.supports_snoop_filter    != b.supports_snoop_filter)    names.push_back("supports_snoop_filter");
		if(a.supports_write_evict     != b.supports_write_evict)     names.push_back("supports_write_evict");
		if(a.cache_model              != b.cache_model)              names.push_back("cache_model");
		if(a.broadcast_inner_en       != b.broadcast_inner_en)       names.push_back("broadcast_inner_en");
		if(a.broadcast_outer_en       != b.broadcast_outer_en)       names.push_back("broadcast_outer_en");
		if(a.broadcast_cache_maint_en != b.broadcast_cache_maint_en) names.push_back("broadcast_cache_maint_en");
		if(a.agent_tag                != b.agent_tag)                names.push_back("agent_tag");
		if(a.bus_width                != b.bus_width)                names.push_back("bus_width");
		if(a.check_reports == b.check_reports ||
		   a.check_reports.severities != b.check_reports.severities ||
		   a.check_reports.actions    != b.check_reports.actions)    names.push_back("check_reports");
	endfunction

	function void check_config_clone();
		ovip_ace_agent_config src      = ovip_ace_agent_config::type_id::create("src");
		ovip_ace_agent_config defaults = ovip_ace_agent_config::type_id::create("defaults");
		ovip_ace_agent_config dst;
		string                names[$];

		src.profile                  = OVIP_ACE_PROFILE_ACE_LITE;
		src.cache_line_size          = 128;
		src.acaddr_width             = 40;
		src.cddata_width             = 64;
		src.supports_snoop_filter    = 1;
		src.supports_write_evict     = 1;
		src.cache_model              = OVIP_ACE_CACHE_MODEL_TRACK;
		src.broadcast_inner_en       = 0;
		src.broadcast_outer_en       = 0;
		src.broadcast_cache_maint_en = 0;
		src.agent_tag                = "TAG";
		src.bus_width                = OVIP_AXI_BUS_WIDTH_16B;
		src.set_check_severity("ACE_MON/RACK", UVM_INFO);
		src.set_check_action("ACE_MON/WACK", UVM_NO_ACTION);

		differing_ace_fields(src, defaults, names);
		expect_ok(names.size() == 13,
			$sformatf("expected 13 differing fields from defaults, got %0d: %p", names.size(), names));

		if(!$cast(dst, src.clone()))
			`uvm_fatal("ACE_CFG_TEST", "clone() did not return ovip_ace_agent_config")
		differing_ace_fields(src, dst, names);
		expect_ok(names.size() == 0,
			$sformatf("cloned config differs in %0d field(s): %p", names.size(), names));
	endfunction

	function void check_config_errors();
		ovip_ace_agent_config bad = ovip_ace_agent_config::type_id::create("bad");
		bad.bus_width   = OVIP_AXI_BUS_WIDTH_4B; // 16 * 4B = 64B max line
		bad.addr_width  = 32;
		bad.acaddr_width = 32;
		bad.cddata_width = 64;

		// 1. cache_line_size < 16 (8)
		expect_errors(1, "ACE_CFG.*must be >= 16B");
		bad.cache_line_size = 8;
		void'(bad.check_config());

		// 2. cache_line_size non-power-of-two (48)
		expect_errors(1, "ACE_CFG.*power of two");
		bad.cache_line_size = 48;
		void'(bad.check_config());

		// 3. cache_line_size > 16 * bus_width (128 > 64)
		expect_errors(1, "ACE_CFG.*exceeds 16 \\* bus_width");
		bad.cache_line_size = 128;
		void'(bad.check_config());

		// 4. cache_line_size > 2048 (4096 on 128B bus -> wait: use 4096 on 16B bus gives both >2048 and >16*bus_width)
		bad.bus_width = OVIP_AXI_BUS_WIDTH_128B;
		if(128 * 8 <= `OVIP_AXI_MAX_DATA_WIDTH)
		begin
			expect_errors(2, "ACE_CFG.*cache_line_size\\(4096\\)");
			bad.cache_line_size = 4096;
			void'(bad.check_config());
		end
		bad.bus_width       = OVIP_AXI_BUS_WIDTH_8B;
		bad.cache_line_size = 64;

		// 5. acaddr_width & cddata_width > MAX
		expect_errors(1, "ACE_CFG.*acaddr_width");
		expect_errors(1, "ACE_CFG.*cddata_width");
		bad.acaddr_width = `OVIP_ACE_MAX_ACADDR_WIDTH + 8;
		bad.cddata_width = `OVIP_ACE_MAX_CDDATA_WIDTH + 64;
		void'(bad.check_config());
		bad.acaddr_width = 32;
		bad.cddata_width = 64;

		// 6. ACE-Lite restrictions (snoop filter, write_evict, cache_model=TRACK)
		expect_errors(1, "ACE_CFG.*snoop filters");
		expect_errors(1, "ACE_CFG.*WriteEvict");
		expect_errors(1, "ACE_CFG.*no cache to track");
		bad.profile               = OVIP_ACE_PROFILE_ACE_LITE;
		bad.supports_snoop_filter = 1;
		bad.supports_write_evict  = 1;
		bad.cache_model           = OVIP_ACE_CACHE_MODEL_TRACK;
		void'(bad.check_config());
	endfunction

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		check_config_clone();
		check_config_errors();

		@(master_vif.master_cb);
		// Drive ReadShared in NON_SHAREABLE -> M downgrades to UVM_INFO, S suppresses
		passive_read('h00, 7, OVIP_AXI_SIZE_8B, OVIP_AXI_BURST_INCR,
		             OVIP_ACE_DOMAIN_NON_SHAREABLE, OVIP_ACE_ARSNOOP_READ_SHARED);

		expect_ok(custom_report_server.get_id_count("M/ACE_MON/AXDOMAIN") == 1,
			"M/ACE_MON/AXDOMAIN must be reported once (at UVM_INFO)");
		expect_ok(custom_report_server.get_id_count("S/ACE_MON/AXDOMAIN") == 0,
			"S/ACE_MON/AXDOMAIN must be suppressed by UVM_NO_ACTION");
		expect_ok(master_log.q.size() == 1 && master_log.q[0].monitor_error == 1 &&
		          slave_log.q.size()  == 1 && slave_log.q[0].monitor_error  == 1,
			"check report overrides must leave monitor_error=1 intact");

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_check_reports_config_test

`endif
