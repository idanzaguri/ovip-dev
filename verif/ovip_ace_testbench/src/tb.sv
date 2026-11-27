`timescale 1ns/1ps

module tb;
	import uvm_pkg::*;
	import ovip_global_pkg::*;
	import ovip_mem_pkg::*;
	import ovip_axi_pkg::*;
	import ovip_ace_pkg::*;
	import ovip_ace_tests_pkg::*;

	logic aclk, aresetn;

	// Master and interconnect/slave agents share a single ACE interface.
	ovip_ace_agent_if ace_if(aclk, aresetn);

	// Plain AXI interface: satisfies Questa vsim-8451 for the unparameterized
	// ovip_axi base classes and backs ovip_ace_mixed_axi_test.
	ovip_axi_agent_if axi_if(aclk, aresetn);

	initial uvm_config_db#(virtual ovip_ace_agent_if)::set(null, "*.master_agent*", "vif", ace_if);
	initial uvm_config_db#(virtual ovip_ace_agent_if)::set(null, "*.slave_agent*",  "vif", ace_if);
	initial uvm_config_db#(virtual ovip_axi_agent_if)::set(null, "*.axi_master*",   "vif", axi_if);
	initial uvm_config_db#(virtual ovip_axi_agent_if)::set(null, "*.axi_slave*",    "vif", axi_if);

	`ifdef TEST_NAME // used when running simulation via EDA-Playground
		initial begin
			$dumpfile("dump.vcd"); $dumpvars;
			run_test(`TEST_NAME);
		end
	`else
		initial run_test();
	`endif

	initial
	begin
		$timeformat(-9, 1, "ns");
		aclk    = 1;
		aresetn = 0;
		fork forever #500ps aclk = ~aclk; join_none;
		repeat(4) @(posedge aclk);
		aresetn = 1;
	end

endmodule : tb
