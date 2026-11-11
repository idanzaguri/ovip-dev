// The transaction log and the phase time stamps of ovip_axi_trans.
//   - An item stamped by hand at 17.5 ns, 18.25 ns, 19.125 ns and 20 ns prints
//     these four times in log_line() as 17.500ns, 18.250ns, 19.125ns and
//     20.000ns: the fields hold a fraction of a ns, and the columns are the
//     same whatever $timeformat is (tb.sv sets one decimal).
//   - The master agent logs a write and a read. Every line that its logger
//     writes carries the end time and the four phase times in that form, the
//     phases are in order, and the end time of a line is its response time.

// The logger of the master agent, with a copy of every line it writes. The
// test reads the copies, not the file: the file is open until final_phase.
class ovip_axi_trans_log_test_logger extends ovip_axi_trans_logger;
	string lines[$];

	`uvm_component_utils(ovip_axi_trans_log_test_logger)

	function new(string name = "ovip_axi_trans_log_test_logger", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	virtual function void write(ovip_axi_trans t);
		lines.push_back(format_line(t));
		super.write(t);
	endfunction : write
endclass : ovip_axi_trans_log_test_logger


class ovip_axi_trans_log_test extends ovip_axi_base_test;

	`uvm_component_utils(ovip_axi_trans_log_test)

	function new(string name = "ovip_axi_trans_log_test", uvm_component parent);
		super.new(name, parent);
		set_type_override_by_type(ovip_axi_trans_logger::get_type(), ovip_axi_trans_log_test_logger::get_type());
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.enable_trans_log = 1;
		master_cfg.agent_tag        = "master0";
		master_cfg.trans_log_file   = "ovip_axi_trans_log_test_master.log";
	endfunction : build_phase

	// The time that `s` holds when it is a time as the log prints it (digits,
	// a point, three digits, "ns"), else -1.
	function real log_time(string s);
		int point = -1;
		real t;
		if(s.len() < 7 || s.substr(s.len()-2, s.len()-1) != "ns") return -1;
		for(int ii = 0; ii < s.len()-2; ii++)
		begin
			if(s[ii] == ".")
			begin
				if(point != -1) return -1;
				point = ii;
			end
			else if(s[ii] < "0" || s[ii] > "9") return -1;
		end
		if(point < 1 || point != s.len()-6) return -1;
		if($sscanf(s, "%f", t) != 1) return -1;
		return t;
	endfunction : log_time

	// The four time columns of an item stamped by hand.
	function void check_log_line();
		ovip_axi_trans tr = ovip_axi_trans::type_id::create("stamped");
		string f[11];
		string expected[4] = '{"17.500ns", "18.250ns", "19.125ns", "20.000ns"};
		tr.tr_type = OVIP_AXI_WRITE_TRANS;
		tr.burst   = OVIP_AXI_BURST_INCR;
		tr.addr_phase_time       = 17.5;
		tr.data_phase_begin_time = 18.25;
		tr.data_phase_time       = 19.125;
		tr.resp_phase_time       = 20.0;
		if($sscanf(tr.log_line(), "%s %s %s %s %s %s %s %s %s %s %s", f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10]) != 11)
			`uvm_error("TRANS_LOG", $sformatf("log_line() has not 11 columns: '%s'", tr.log_line()))
		else
			foreach(expected[ii])
				if(f[7+ii] != expected[ii])
					`uvm_error("TRANS_LOG", $sformatf("log_line() time column %0d is '%s', expected '%s'", ii, f[7+ii], expected[ii]))
	endfunction : check_log_line

	// The lines that the master's logger wrote: a write and a read.
	function void check_log_lines();
		ovip_axi_trans_log_test_logger logger;
		string f[13];
		real t[5];
		if(!$cast(logger, master_agent.trans_logger))
		begin
			`uvm_error("TRANS_LOG", "the logger of the master agent is not the logger of this test")
			return;
		end
		foreach(logger.lines[ll])
		begin
			string line = logger.lines[ll];
			if($sscanf(line, "%s %s %s %s %s %s %s %s %s %s %s %s %s", f[0], f[1], f[2], f[3], f[4], f[5], f[6], f[7], f[8], f[9], f[10], f[11], f[12]) != 13)
			begin
				`uvm_error("TRANS_LOG", $sformatf("line %0d of the log has not 13 columns: '%s'", ll, line))
				continue;
			end
			// end_time, addr@, dbeg@, dend@, resp@
			t[0] = log_time(f[0]);
			for(int ii = 1; ii < 5; ii++) t[ii] = log_time(f[8+ii]);
			foreach(t[ii])
				if(t[ii] < 0)
					`uvm_error("TRANS_LOG", $sformatf("line %0d of the log: time %0d is not in the form 17.500ns: '%s'", ll, ii, line))
			if(f[1] != "master0")
				`uvm_error("TRANS_LOG", $sformatf("line %0d of the log: the agent label is '%s', expected 'master0'", ll, f[1]))
			if(!(t[1] > 0 && t[2] > 0 && t[3] >= t[2] && t[4] >= t[3] && t[4] >= t[1]))
				`uvm_error("TRANS_LOG", $sformatf("line %0d of the log: the phase times are not in order: '%s'", ll, line))
			if(f[0] != f[12])
				`uvm_error("TRANS_LOG", $sformatf("line %0d of the log: end time '%s' is not the response time '%s'", ll, f[0], f[12]))
		end
		if(logger.lines.size() != 2)
			`uvm_error("TRANS_LOG", $sformatf("the logger wrote %0d lines, expected a write and a read", logger.lines.size()))
	endfunction : check_log_lines

	task main_phase(uvm_phase phase);
		ovip_axi_simple_wr_bursts_seq wr = ovip_axi_simple_wr_bursts_seq::type_id::create("wr");
		ovip_axi_simple_rd_bursts_seq rd = ovip_axi_simple_rd_bursts_seq::type_id::create("rd");
		super.main_phase(phase);
		phase.raise_objection(this);

		check_log_line();

		wr.num_trans = 1;
		wr.addr.push_back('h100);
		wr.start(master_agent.sqr);
		rd.num_trans = 1;
		rd.addr.push_back('h100);
		rd.start(master_agent.sqr);
		repeat(4) @(master_vif.monitor_cb);

		check_log_lines();
		`uvm_info("TRANS_LOG", "transaction log: the time columns of log_line() and of the logged lines checked", UVM_LOW)

		phase.drop_objection(this);
	endtask : main_phase
endclass : ovip_axi_trans_log_test
