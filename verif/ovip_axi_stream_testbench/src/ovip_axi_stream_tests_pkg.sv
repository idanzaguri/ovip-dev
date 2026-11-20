`include "uvm_macros.svh"

package ovip_axi_stream_tests_pkg;
	timeunit 1ns; timeprecision 1ps;
	import uvm_pkg::*;
	import ovip_global_pkg::*;
	import ovip_mem_pkg::*;
	import ovip_axi_stream_pkg::*;

	`include "ovip_axi_stream_expected_errors_report_server.sv"
	`include "ovip_axi_stream_base_test.sv"
	`include "ovip_axi_stream_smoke_test.sv"
	`include "ovip_axi_stream_multibeat_test.sv"
	`include "ovip_axi_stream_backpressure_test.sv"
	`include "ovip_axi_stream_reserved_byte_qual_test.sv"
	`include "ovip_axi_stream_mid_test_reset_test.sv"
	`include "ovip_axi_stream_mid_test_reset_gap_test.sv"
	`include "ovip_axi_stream_interleave_test.sv"
	`include "ovip_axi_stream_continuous_packets_test.sv"
	`include "ovip_axi_stream_byte_qual_default_test.sv"
	`include "ovip_axi_stream_no_tready_test.sv"
	`include "ovip_axi_stream_compare_test.sv"
	`include "ovip_axi_stream_response_req_test.sv"
	`include "ovip_axi_stream_width_test.sv"
	`include "ovip_axi_stream_undefined_lanes_test.sv"
	`include "ovip_axi_stream_wakeup_reset_test.sv"
	`include "ovip_axi_stream_exit_from_reset_test.sv"
	`include "ovip_axi_stream_check_reports_test.sv"
	`include "ovip_axi_stream_tready_pattern_test.sv"
	`include "ovip_axi_stream_agent_tag_test.sv"
endpackage : ovip_axi_stream_tests_pkg
