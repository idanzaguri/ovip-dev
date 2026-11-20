`include "uvm_macros.svh"

package ovip_apb_tests_pkg;
	timeunit 1ns; timeprecision 1ps;
	import uvm_pkg::*;
	import ovip_global_pkg::*;
	import ovip_mem_pkg::*;
	import ovip_apb_pkg::*;

	`include "ovip_apb_expected_errors_report_server.sv"
	`include "ovip_apb_base_test.sv"
	`include "ovip_apb_smoke_test.sv"
	`include "ovip_apb_wait_states_test.sv"
	`include "ovip_apb_error_response_test.sv"
	`include "ovip_apb_strobe_test.sv"
	`include "ovip_apb_check_reports_test.sv"
	`include "ovip_apb_slave_out_of_range_test.sv"
	`include "ovip_apb_mid_test_reset_test.sv"
	`include "ovip_apb_mid_test_reset_gap_test.sv"
	`include "ovip_apb_idle_payload_test.sv"
	`include "ovip_apb_fsm_violation_test.sv"
	`include "ovip_apb_undefined_data_lanes_test.sv"
	`include "ovip_apb_narrow_bus_test.sv"
	`include "ovip_apb_read_strb_test.sv"
	`include "ovip_apb_slave_seq_knobs_test.sv"
	`include "ovip_apb_trans_log_test.sv"
	`include "ovip_apb_reset_on_setup_test.sv"
	`include "ovip_apb_agent_config_test.sv"
endpackage : ovip_apb_tests_pkg
