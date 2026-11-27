`ifndef OVIP_ACE_TESTS_PKG__SV
`define OVIP_ACE_TESTS_PKG__SV

`include "uvm_macros.svh"

package ovip_ace_tests_pkg;
	timeunit 1ns; timeprecision 1ps;
	import uvm_pkg::*;
	import ovip_global_pkg::*;
	import ovip_mem_pkg::*;
	import ovip_axi_pkg::*;
	import ovip_ace_pkg::*;

	`include "ovip_ace_expected_errors_report_server.sv"
	`include "ovip_ace_base_test.sv"
	`include "ovip_ace_smoke_test.sv"
	`include "ovip_ace_snoop_handshake_test.sv"
	`include "ovip_ace_snoop_checks_test.sv"
	`include "ovip_ace_rack_wack_test.sv"
	`include "ovip_ace_read_checks_test.sv"
	`include "ovip_ace_write_checks_test.sv"
	`include "ovip_ace_lite_test.sv"
	`include "ovip_ace_xz_stability_test.sv"
	`include "ovip_ace_mid_test_reset_test.sv"
	`include "ovip_ace_rand_compare_test.sv"
	`include "ovip_ace_mixed_axi_test.sv"
	`include "ovip_ace_check_reports_config_test.sv"
endpackage : ovip_ace_tests_pkg

`endif
