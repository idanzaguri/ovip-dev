`ifndef OVIP_ACE_EXPECTED_ERRORS_REPORT_SERVER__SV
`define OVIP_ACE_EXPECTED_ERRORS_REPORT_SERVER__SV

// Custom UVM report server used by ovip_ace_base_test. Tests register regexes
// of UVM_ERRORs they expect to fire via expected_errors.push_back; matching
// errors are absorbed without incrementing UVM_ERROR, and any leftover pattern
// at final_phase is flagged as ACE_TEST/MISSING_EXP_ERROR.
class ovip_ace_expected_errors_report_server extends uvm_default_report_server;
	string message_queue[$];
	string expected_errors[$];
	bit    in_order;

	virtual function void execute_report_message(uvm_report_message report_message, string composed_message);
		if(report_message.get_severity() == UVM_ERROR && expected_errors.size())
		begin
			message_queue.push_back(composed_message);
			foreach(expected_errors[ii])
			begin
				if(uvm_re_match(expected_errors[ii], composed_message) == 0)
				begin
					expected_errors.delete(ii);
					return;
				end
				if(in_order) break;
			end
		end
		super.execute_report_message(report_message, composed_message);
	endfunction
endclass : ovip_ace_expected_errors_report_server

`endif
