`ifndef OVIP_APB_TRANS_LOG_TEST__SV
`define OVIP_APB_TRANS_LOG_TEST__SV

// The transaction log (cfg.enable_trans_log), TABLE format. Both agents
// write their own file, REQ_trans.log and COMP_trans.log, in the run
// directory, through 8 writes and their read-backs with 3 wait states each.
//   - A line of ovip_apb_trans::log_line() has its waits column and its
//     setup_time column where their names start in log_header().
//   - The resp column of an OKAY transfer starts with OKAY where "resp"
//     starts in the header, and convert2string() has "resp=OKAY".
//   - The time stamps of a transaction are in ns with their fraction: a
//     setup_time of 7.5 is printed as 7.500ns.
//   - The loggers print the times themselves and leave the %t format of
//     the simulation as tb.sv set it, one decimal and "ns".
//   - The test reads the two files back: each has the header line and one
//     line per transfer, with the columns under their names. This part is
//     not run on Verilator, where the files cannot be read back before
//     they are closed.
class ovip_apb_trans_log_test extends ovip_apb_base_test;
	`uvm_component_utils(ovip_apb_trans_log_test)

	function new(string name = "ovip_apb_trans_log_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	virtual function void configure_agents();
		req_cfg.enable_trans_log  = 1;
		comp_cfg.enable_trans_log = 1;
	endfunction

	virtual function ovip_apb_base_slave_sequence create_slave_seq();
		ovip_apb_base_slave_sequence seq = super.create_slave_seq();
		seq.set_wait_states(3, 3);
		return seq;
	endfunction

	// The lines of a text file, without their newlines.
	function void read_lines(string file_name, ref string lines[$]);
		string line;
		int fd = $fopen(file_name, "r");
		lines.delete();
		if(fd == 0)
		begin
			`uvm_error("LOG_TEST", $sformatf("cannot open %s", file_name))
			return;
		end
		while($fgets(line, fd) != 0)
		begin
			if(line.len() > 0 && line[line.len()-1] == "\n") line = line.substr(0, line.len()-2);
			lines.push_back(line);
		end
		$fclose(fd);
	endfunction

	// Where `sub` starts in `s`, or -1.
	function int find(string s, string sub);
		for(int ii = 0; ii + sub.len() <= s.len(); ii++)
			if(s.substr(ii, ii + sub.len() - 1) == sub) return ii;
		return -1;
	endfunction

	// 1 when a column of `line` starts at `pos`: a space before it, none on it.
	function bit column_starts_at(string line, int pos);
		if(pos < 1 || pos >= line.len()) return 0;
		return line[pos-1] == " " && line[pos] != " ";
	endfunction

	// The waits and setup_time columns of `line` start where their names
	// start in `header`.
	function void check_columns(string what, string header, string line);
		int waits_pos = find(header, "waits");
		int setup_pos = find(header, "setup_time");
		if(waits_pos < 0 || setup_pos < 0)
			`uvm_error("LOG_TEST", $sformatf("%s: no waits or setup_time column in the header '%s'", what, header))
		else if(!column_starts_at(line, waits_pos) || !column_starts_at(line, setup_pos))
			`uvm_error("LOG_TEST", $sformatf("%s: the waits and setup_time columns are not under their names in the header:\n%s\n%s", what, header, line))
	endfunction

	function void check_log(string file_name, int transfers);
		string lines[$];
		read_lines(file_name, lines);
		if(lines.size() != transfers + 1)
		begin
			`uvm_error("LOG_TEST", $sformatf("%s has %0d line(s), expected the header and %0d transfers", file_name, lines.size(), transfers))
			return;
		end
		for(int ii = 1; ii < lines.size(); ii++)
			check_columns($sformatf("%s line %0d", file_name, ii + 1), lines[0], lines[ii]);
		`uvm_info("LOG_TEST", $sformatf("%s: the header and %0d lines", file_name, transfers), UVM_LOW)
	endfunction

	task main_phase(uvm_phase phase);
		ovip_apb_narrow_bus_seq seq = ovip_apb_narrow_bus_seq::type_id::create("seq");
		super.main_phase(phase);
		phase.raise_objection(this);

		// 8 writes and 8 reads (the sequence of ovip_apb_narrow_bus_test.sv)
		seq.data_width = req_cfg.data_width;
		seq.start(req_agent.master_sqr);
		#200ns;

		// a line under its header, with a time stamp between two whole ns
		begin
			ovip_apb_trans tr = ovip_apb_trans::type_id::create("tr");
			string line;
			tr.num_wait_states = 3;
			tr.setup_time      = 7.5;
			line = tr.log_line();
			check_columns("log_line()", tr.log_header(), line);
			if(find(line, " 7.500ns") < 0)
				`uvm_error("LOG_TEST", $sformatf("a setup_time of 7.5 ns is not in the log line as 7.500ns: '%s'", line))
			begin
				int resp_pos = find(tr.log_header(), "resp");
				if(line.substr(resp_pos, resp_pos + 3) != "OKAY")
					`uvm_error("LOG_TEST", $sformatf("the resp column of an OKAY transfer does not start with OKAY under its name: '%s'", line))
				if(find(tr.convert2string(), "resp=OKAY ") < 0)
					`uvm_error("LOG_TEST", $sformatf("convert2string() of an OKAY transfer has no 'resp=OKAY': '%s'", tr.convert2string()))
			end
		end

		// the %t format of tb.sv
		begin
			string now      = $sformatf("%0t", $realtime);
			string expected = $sformatf("%0.1fns", $realtime);
			if(now != expected)
				`uvm_error("LOG_TEST", $sformatf("%%0t prints the time as '%s', expected '%s': the %%t format of the simulation was changed", now, expected))
		end

`ifndef VERILATOR
		// the two files; the loggers keep them open until final_phase
		$fflush();
		check_log("REQ_trans.log", 16);
		check_log("COMP_trans.log", 16);
`endif
		phase.drop_objection(this);
	endtask
endclass : ovip_apb_trans_log_test

`endif
