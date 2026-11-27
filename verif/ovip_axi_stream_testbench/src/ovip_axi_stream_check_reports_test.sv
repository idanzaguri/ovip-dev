`ifndef OVIP_AXI_STREAM_CHECK_REPORTS_TEST__SV
`define OVIP_AXI_STREAM_CHECK_REPORTS_TEST__SV

// cfg.set_check_severity() and cfg.set_check_action() change the report of
// one check of one agent. The transmitter agent is passive and the test
// drives TVALID, as ovip_axi_stream_exit_from_reset_test does.
//
// A reset with TVALID HIGH on the edge where ARESETn is first sampled HIGH.
// The transmitter agent reports AXIS_MON/VALID_AT_RESET_EXIT as UVM_INFO and
// the receiver agent gives it UVM_NO_ACTION: no UVM_ERROR, one UVM_INFO line
// of the transmitter monitor, nothing from the receiver monitor.
class ovip_axi_stream_check_reports_test extends ovip_axi_stream_exit_from_reset_test;
	`uvm_component_utils(ovip_axi_stream_check_reports_test)

	function new(string name = "ovip_axi_stream_check_reports_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		tx_cfg.agent_tag = "TX";
		rx_cfg.agent_tag = "RX";
		tx_cfg.set_check_severity("AXIS_MON/VALID_AT_RESET_EXIT", UVM_INFO);
		rx_cfg.set_check_action("AXIS_MON/VALID_AT_RESET_EXIT", UVM_NO_ACTION);
	endfunction : build_phase

	// The number of reports with the message ID `id` must be `n`.
	function void expect_id_count(string id, int n);
		int got = custom_report_server.get_id_count(id);
		if(got != n)
			`uvm_error("CHECK_REPORTS", $sformatf("%0d report(s) with the ID %s, %0d expected", got, id, n))
	endfunction : expect_id_count

	function void differing_fields(ovip_axi_stream_agent_config a, ovip_axi_stream_agent_config b, ref string names[$]);
		names.delete();
		if(a.is_active                    != b.is_active)                    names.push_back("is_active");
		if(a.agent_type                   != b.agent_type)                   names.push_back("agent_type");
		if(a.protocol_type                != b.protocol_type)                names.push_back("protocol_type");
		if(a.agent_tag                    != b.agent_tag)                    names.push_back("agent_tag");
		if(a.tdata_width                  != b.tdata_width)                  names.push_back("tdata_width");
		if(a.tid_width                    != b.tid_width)                    names.push_back("tid_width");
		if(a.tdest_width                  != b.tdest_width)                  names.push_back("tdest_width");
		if(a.tuser_bits_per_byte          != b.tuser_bits_per_byte)          names.push_back("tuser_bits_per_byte");
		if(a.tready_en                    != b.tready_en)                    names.push_back("tready_en");
		if(a.tstrb_en                     != b.tstrb_en)                     names.push_back("tstrb_en");
		if(a.tkeep_en                     != b.tkeep_en)                     names.push_back("tkeep_en");
		if(a.tlast_en                     != b.tlast_en)                     names.push_back("tlast_en");
		if(a.tid_en                       != b.tid_en)                       names.push_back("tid_en");
		if(a.tdest_en                     != b.tdest_en)                     names.push_back("tdest_en");
		if(a.tuser_en                     != b.tuser_en)                     names.push_back("tuser_en");
		if(a.twakeup_en                   != b.twakeup_en)                   names.push_back("twakeup_en");
		if(a.parity_en                    != b.parity_en)                    names.push_back("parity_en");
		if(a.continuous_packets           != b.continuous_packets)           names.push_back("continuous_packets");
		if(a.check_undefined_data_lanes   != b.check_undefined_data_lanes)   names.push_back("check_undefined_data_lanes");
		if(a.drive_reset_values_when_idle != b.drive_reset_values_when_idle) names.push_back("drive_reset_values_when_idle");
		if(a.num_outstanding_transactions != b.num_outstanding_transactions) names.push_back("num_outstanding_transactions");
		if(a.tr_timeout_us                != b.tr_timeout_us)                names.push_back("tr_timeout_us");
		if(a.default_tready_pattern       != b.default_tready_pattern)       names.push_back("default_tready_pattern");
		if(a.check_reports == b.check_reports || a.check_reports.severities != b.check_reports.severities || a.check_reports.actions != b.check_reports.actions) names.push_back("check_reports");
	endfunction : differing_fields

	function void check_config_clone();
		ovip_axi_stream_agent_config src      = ovip_axi_stream_agent_config::type_id::create("src");
		ovip_axi_stream_agent_config defaults = ovip_axi_stream_agent_config::type_id::create("defaults");
		ovip_axi_stream_agent_config dst;
		string names[$];

		src.is_active                    = UVM_ACTIVE;
		src.agent_type                   = OVIP_AXI_STREAM_RECEIVER;
		src.protocol_type                = OVIP_AXI_STREAM_PROTOCOL_AXI5S;
		src.agent_tag                    = "TAG";
		src.tdata_width                  = 8;
		src.tid_width                    = 4;
		src.tdest_width                  = 3;
		src.tuser_bits_per_byte          = 2;
		src.tready_en                    = 0;
		src.tstrb_en                     = 1;
		src.tkeep_en                     = 1;
		src.tlast_en                     = 1;
		src.tid_en                       = 1;
		src.tdest_en                     = 1;
		src.tuser_en                     = 1;
		src.twakeup_en                   = 1;
		src.parity_en                    = 1;
		src.continuous_packets           = 1;
		src.check_undefined_data_lanes   = 1;
		src.drive_reset_values_when_idle = 0;
		src.num_outstanding_transactions = 16;
		src.tr_timeout_us                = 100;
		src.default_tready_pattern       = '{cycles:'{2, 3}, loop:1};
		src.set_check_severity("AXIS_MON/BYTE_QUAL", UVM_INFO);
		src.set_check_action("AXIS_DRV/EMPTY_ITEM", UVM_NO_ACTION);

		differing_fields(src, defaults, names);
		if(names.size() != 24)
			`uvm_error("CFG_CLONE", $sformatf("the test must set every field away from its default; %0d of 24 differ: %p", names.size(), names))

		if(!$cast(dst, src.clone()))
			`uvm_fatal("CFG_CLONE", "clone() of an ovip_axi_stream_agent_config is not an ovip_axi_stream_agent_config")
		differing_fields(src, dst, names);
		if(names.size() != 0)
			`uvm_error("CFG_CLONE", $sformatf("a clone of the config differs from it in %0d field(s): %p", names.size(), names))
	endfunction : check_config_clone

	task main_phase(uvm_phase phase);
		phase.raise_objection(this);
		check_config_clone();
		repeat(4) @(tx_vif.master_cb);

		set_aresetn(0);
		repeat(4) @(tx_vif.master_cb);
		set_aresetn(1);
		tx_vif.master_cb.tvalid <= 1'b1;
		@(tx_vif.master_cb);      // the monitors sample ARESETn HIGH and TVALID HIGH here
		wire_idle();
		repeat(6) @(tx_vif.master_cb);

		expect_id_count("TX/AXIS_MON/VALID_AT_RESET_EXIT", 1);
		expect_id_count("RX/AXIS_MON/VALID_AT_RESET_EXIT", 0);

		phase.drop_objection(this);
	endtask
endclass

`endif
