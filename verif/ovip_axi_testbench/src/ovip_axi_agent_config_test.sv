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

class ovip_axi_agent_config_test extends ovip_axi_base_test;

	int checks = 0;

	`uvm_component_utils(ovip_axi_agent_config_test)

	function new(string name = "ovip_axi_agent_config_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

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

	function void agent_factory_name();
		uvm_factory factory = uvm_factory::get();
		expect_ok(master_agent.get_type_name() == "ovip_axi_agent", {"the type name of the agent is ", master_agent.get_type_name()});
		expect_ok(factory.find_wrapper_by_name("ovip_axi_agent") != null, "the factory has no type of the name ovip_axi_agent");
	endfunction : agent_factory_name

	task main_phase(uvm_phase phase);
		super.main_phase(phase);
		phase.raise_objection(this);

		defaults();
		lite_bus_width();
		agent_factory_name();

		`uvm_info("CFG_TEST", $sformatf("%0d expect_ok(s) passed", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : main_phase

endclass : ovip_axi_agent_config_test

`endif
