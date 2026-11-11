`ifndef OVIP_AXI_STREAM_RESPONSE_REQ_TEST__SV
`define OVIP_AXI_STREAM_RESPONSE_REQ_TEST__SV

// The monitor with a view on the queue behind its response_req_port.
class ovip_axi_stream_test_monitor extends ovip_axi_stream_monitor;
	`uvm_component_utils(ovip_axi_stream_test_monitor)

	function new(string name = "ovip_axi_stream_test_monitor", uvm_component parent);
		super.new(name, parent);
	endfunction

	function int num_pending_rsp_req();
		return pending_rsp_req.size();
	endfunction
endclass : ovip_axi_stream_test_monitor


// Counts the packets the receiver's monitor hands to a slave sequence.
class ovip_axi_stream_count_slave_seq extends ovip_axi_stream_base_slave_sequence;
	`uvm_object_utils(ovip_axi_stream_count_slave_seq)
	int n;

	function new(string name = "ovip_axi_stream_count_slave_seq");
		super.new(name);
	endfunction

	virtual task process_request(ovip_axi_stream_trans req);
		n++;
	endtask
endclass : ovip_axi_stream_count_slave_seq


// The queue behind the monitor's response_req_port, on the active receiver.
//   1. No slave sequence: 20 packets leave nothing in the queue.
//   2. A slave sequence is started and then 5 packets are sent: it gets
//      those 5, not the 20 from before its first get(), and the queue is
//      empty again.
class ovip_axi_stream_response_req_test extends ovip_axi_stream_base_test;
	`uvm_component_utils(ovip_axi_stream_response_req_test)

	function new(string name = "ovip_axi_stream_response_req_test", uvm_component parent);
		super.new(name, parent);
	endfunction

	function void build_phase(uvm_phase phase);
		ovip_axi_stream_monitor::type_id::set_type_override(ovip_axi_stream_test_monitor::get_type());
		super.build_phase(phase);
	endfunction

	task send_packets(int n);
		ovip_axi_stream_simple_packet_seq seq = ovip_axi_stream_simple_packet_seq::type_id::create("seq");
		seq.tdata_width      = 4;
		seq.num_packets      = n;
		seq.beats_per_packet = 2;
		seq.start(tx_agent.master_sqr);
		repeat(4) @(posedge tx_vif.aclk);
	endtask

	task main_phase(uvm_phase phase);
		ovip_axi_stream_count_slave_seq slave_seq = ovip_axi_stream_count_slave_seq::type_id::create("slave_seq");
		ovip_axi_stream_test_monitor    mon;
		super.main_phase(phase);
		phase.raise_objection(this);
		if(!$cast(mon, rx_agent.mon))
			`uvm_fatal("RSP_REQ_TEST", "the receiver's monitor is not an ovip_axi_stream_test_monitor")

		// 1. no reader
		send_packets(20);
		if(rx_log.q.size() != 20)
			`uvm_error("RSP_REQ_TEST", $sformatf("the receiver's monitor published %0d packets, 20 sent", rx_log.q.size()))
		if(mon.num_pending_rsp_req() != 0)
			`uvm_error("RSP_REQ_TEST", $sformatf("no slave sequence runs, and the monitor holds %0d packets for response_req_port", mon.num_pending_rsp_req()))

		// 2. a reader
		fork slave_seq.start(rx_agent.slave_sqr); join_none
		repeat(2) @(posedge tx_vif.aclk);
		send_packets(5);
		if(slave_seq.n != 5)
			`uvm_error("RSP_REQ_TEST", $sformatf("the slave sequence got %0d packets, 5 sent after it started", slave_seq.n))
		if(mon.num_pending_rsp_req() != 0)
			`uvm_error("RSP_REQ_TEST", $sformatf("the slave sequence reads, and the monitor still holds %0d packets", mon.num_pending_rsp_req()))

		disable fork;
		phase.drop_objection(this);
	endtask
endclass : ovip_axi_stream_response_req_test

`endif
