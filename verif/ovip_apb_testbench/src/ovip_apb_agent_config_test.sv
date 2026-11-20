`ifndef OVIP_APB_AGENT_CONFIG_TEST__SV
`define OVIP_APB_AGENT_CONFIG_TEST__SV

// ovip_apb_agent_config as a uvm_object, and as the source of an agent's
// active state. No traffic.
//   - A clone carries every field: the test gives each field of a config a
//     value that is not its default, clones it, and compares field by field.
//   - cfg.is_active decides alone whether an agent is active. The cfg of
//     the completer says UVM_PASSIVE while the config DB gives the agent
//     is_active = UVM_ACTIVE: the agent must be passive, with no driver and
//     no sequencer, like its monitor, which reads the cfg.
class ovip_apb_agent_config_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_agent_config_test)

	function new(string name = "ovip_apb_agent_config_test", uvm_component parent);
		super.new(name, parent);
		is_comp_active = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		uvm_config_db#(uvm_active_passive_enum)::set(this, "comp_agent", "is_active", UVM_ACTIVE);
		super.build_phase(phase);
	endfunction

	// The names of the fields that differ between `a` and `b`.
	function void differing_fields(ovip_apb_agent_config a, ovip_apb_agent_config b, ref string names[$]);
		names.delete();
		if(a.is_active                    != b.is_active)                    names.push_back("is_active");
		if(a.agent_type                   != b.agent_type)                   names.push_back("agent_type");
		if(a.protocol_type                != b.protocol_type)                names.push_back("protocol_type");
		if(a.agent_tag                    != b.agent_tag)                    names.push_back("agent_tag");
		if(a.addr_width                   != b.addr_width)                   names.push_back("addr_width");
		if(a.data_width                   != b.data_width)                   names.push_back("data_width");
		if(a.pstrb_en                     != b.pstrb_en)                     names.push_back("pstrb_en");
		if(a.pprot_en                     != b.pprot_en)                     names.push_back("pprot_en");
		if(a.pslverr_en                   != b.pslverr_en)                   names.push_back("pslverr_en");
		if(a.drive_reset_values_when_idle != b.drive_reset_values_when_idle) names.push_back("drive_reset_values_when_idle");
		if(a.randomize_idle_payload       != b.randomize_idle_payload)       names.push_back("randomize_idle_payload");
		if(a.check_undefined_data_lanes   != b.check_undefined_data_lanes)   names.push_back("check_undefined_data_lanes");
		if(a.default_min_wait_states      != b.default_min_wait_states)      names.push_back("default_min_wait_states");
		if(a.default_max_wait_states      != b.default_max_wait_states)      names.push_back("default_max_wait_states");
		if(a.enable_trans_log             != b.enable_trans_log)             names.push_back("enable_trans_log");
		if(a.trans_log_file               != b.trans_log_file)               names.push_back("trans_log_file");
		if(a.trans_log_combined_file      != b.trans_log_combined_file)      names.push_back("trans_log_combined_file");
		if(a.trans_log_format             != b.trans_log_format)             names.push_back("trans_log_format");
		if(a.check_reports == b.check_reports || a.check_reports.severities != b.check_reports.severities || a.check_reports.actions != b.check_reports.actions) names.push_back("check_reports");
	endfunction

	task main_phase(uvm_phase phase);
		ovip_apb_agent_config src      = ovip_apb_agent_config::type_id::create("src");
		ovip_apb_agent_config defaults = ovip_apb_agent_config::type_id::create("defaults");
		ovip_apb_agent_config dst;
		string names[$];
		super.main_phase(phase);
		phase.raise_objection(this);

		src.is_active                    = UVM_ACTIVE;
		src.agent_type                   = OVIP_APB_COMPLETER;
		src.protocol_type                = OVIP_APB_PROTOCOL_APB3;
		src.agent_tag                    = "TAG";
		src.addr_width                   = 12;
		src.data_width                   = 2;
		src.pstrb_en                     = 1;
		src.pprot_en                     = 1;
		src.pslverr_en                   = 0;
		src.drive_reset_values_when_idle = 0;
		src.randomize_idle_payload       = 1;
		src.check_undefined_data_lanes   = 1;
		src.default_min_wait_states      = 5;
		src.default_max_wait_states      = 9;
		src.enable_trans_log             = 1;
		src.trans_log_file               = "a.log";
		src.trans_log_combined_file      = "b.log";
		src.trans_log_format             = OVIP_APB_TRANS_LOG_RAW;
		src.set_check_severity("APB_SLAVE_SEQ/UNALIGNED_PADDR", UVM_INFO);
		src.set_check_action("APB_MON/READ_STRB", UVM_NO_ACTION);

		// the 19 fields, each away from its default
		differing_fields(src, defaults, names);
		if(names.size() != 19)
			`uvm_error("CFG_TEST", $sformatf("the test must set every field away from its default; %0d of 19 differ: %p", names.size(), names))

		if(!$cast(dst, src.clone()))
			`uvm_fatal("CFG_TEST", "clone() of an ovip_apb_agent_config is not an ovip_apb_agent_config")
		differing_fields(src, dst, names);
		if(names.size() != 0)
			`uvm_error("CFG_TEST", $sformatf("a clone of the config differs from it in %0d field(s): %p", names.size(), names))
		else
			`uvm_info("CFG_TEST", "a clone of the config has the 19 fields of the original", UVM_LOW)

		if(comp_agent.get_is_active() != UVM_PASSIVE || comp_agent.slave_drv != null || comp_agent.slave_sqr != null || comp_agent.mon.response_req_port != null)
		begin
			string drv  = "built";
			string sqr  = "built";
			string port = "built";
			if(comp_agent.slave_drv == null)             drv  = "null";
			if(comp_agent.slave_sqr == null)             sqr  = "null";
			if(comp_agent.mon.response_req_port == null) port = "null";
			`uvm_error("CFG_TEST", $sformatf("the completer's cfg.is_active is %s, but the agent has get_is_active() = %s, slave_drv %s, slave_sqr %s, and its monitor a response_req_port that is %s",
				comp_cfg.is_active.name(), comp_agent.get_is_active().name(), drv, sqr, port))
		end

		phase.drop_objection(this);
	endtask
endclass : ovip_apb_agent_config_test

`endif
