`ifndef OVIP_AXI_STREAM_BASE_TEST__SV
`define OVIP_AXI_STREAM_BASE_TEST__SV

// Keeps every packet a monitor publishes, in order.
class ovip_axi_stream_packet_log extends uvm_subscriber#(ovip_axi_stream_trans);
	`uvm_component_utils(ovip_axi_stream_packet_log)
	ovip_axi_stream_trans q[$];

	function new(string name = "ovip_axi_stream_packet_log", uvm_component parent = null);
		super.new(name, parent);
	endfunction

	function void write(ovip_axi_stream_trans t);
		q.push_back(t);
	endfunction
endclass : ovip_axi_stream_packet_log


// Catches the reports of one message ID and counts them, so a report that a
// test expects stays out of the report summary. Add it with
// uvm_report_cb::add(null, catcher) and take it out with uvm_report_cb::delete.
class ovip_axi_stream_id_catcher extends uvm_report_catcher;
	string id;
	int    caught;

	function new(string name = "ovip_axi_stream_id_catcher", string id = "");
		super.new(name);
		this.id = id;
	endfunction

	function action_e catch();
		if(get_id() == id)
		begin
			caught++;
			return CAUGHT;
		end
		return THROW;
	endfunction
endclass : ovip_axi_stream_id_catcher


// Sends the items of `items`, in order.
class ovip_axi_stream_items_seq extends ovip_axi_stream_base_master_sequence;
	`uvm_object_utils(ovip_axi_stream_items_seq)
	ovip_axi_stream_trans items[$];

	function new(string name = "ovip_axi_stream_items_seq");
		super.new(name);
	endfunction

	virtual task body();
		foreach(items[ii]) send(items[ii]);
	endtask
endclass : ovip_axi_stream_items_seq


// Common base for every ovip_axi_stream test:
//   - builds one transmitter agent (`tx_agent`) and one receiver agent
//     (`rx_agent`), both default ACTIVE; subclasses override via
//     is_tx_active / is_rx_active in `new`
//   - installs ovip_axi_stream_expected_errors_report_server so tests can
//     register expected errors via custom_report_server.expected_errors
//   - reports every expected error that never fired as a UVM_ERROR at
//     final_phase
//   - keeps the packets each monitor publishes in `tx_log.q` and `rx_log.q`
//   - send_items() sends a queue of items on the transmitter's sequencer
//   - with the transmitter agent passive, the test is the transmitter: it
//     drives the wires through master_cb with wire_idle() and
//     wire_transfer(), for traffic the master driver cannot produce
//     (interleaved streams, protocol violations)
class ovip_axi_stream_base_test extends uvm_test;
	ovip_axi_stream_expected_errors_report_server custom_report_server;

	ovip_axi_stream_agent_config tx_cfg;
	ovip_axi_stream_agent_config rx_cfg;

	ovip_axi_stream_agent tx_agent;
	ovip_axi_stream_agent rx_agent;

	ovip_axi_stream_packet_log tx_log;
	ovip_axi_stream_packet_log rx_log;

	virtual ovip_axi_stream_agent_if tx_vif;
	virtual ovip_axi_stream_agent_if rx_vif;

	uvm_active_passive_enum is_tx_active;
	uvm_active_passive_enum is_rx_active;

	`uvm_component_utils(ovip_axi_stream_base_test)

	function new(string name = "ovip_axi_stream_base_test", uvm_component parent);
		super.new(name, parent);
		is_tx_active = UVM_ACTIVE;
		is_rx_active = UVM_ACTIVE;
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);

		tx_cfg = ovip_axi_stream_agent_config::type_id::create("tx_cfg");
		rx_cfg = ovip_axi_stream_agent_config::type_id::create("rx_cfg");

		tx_cfg.agent_type  = OVIP_AXI_STREAM_TRANSMITTER;
		tx_cfg.is_active   = is_tx_active;
		tx_cfg.tdata_width = 4;
		tx_cfg.tlast_en    = 1;
		tx_cfg.tkeep_en    = 1;
		tx_cfg.tstrb_en    = 1;
		tx_cfg.tid_en      = 1;  tx_cfg.tid_width   = 8;
		tx_cfg.tdest_en    = 1;  tx_cfg.tdest_width = 8;

		rx_cfg.agent_type  = OVIP_AXI_STREAM_RECEIVER;
		rx_cfg.is_active   = is_rx_active;
		rx_cfg.tdata_width = 4;
		rx_cfg.tlast_en    = 1;
		rx_cfg.tkeep_en    = 1;
		rx_cfg.tstrb_en    = 1;
		rx_cfg.tid_en      = 1;  rx_cfg.tid_width   = 8;
		rx_cfg.tdest_en    = 1;  rx_cfg.tdest_width = 8;

		tx_agent = ovip_axi_stream_agent::type_id::create("tx_agent", this);
		tx_agent.cfg = tx_cfg;
		rx_agent = ovip_axi_stream_agent::type_id::create("rx_agent", this);
		rx_agent.cfg = rx_cfg;

		tx_log = ovip_axi_stream_packet_log::type_id::create("tx_log", this);
		rx_log = ovip_axi_stream_packet_log::type_id::create("rx_log", this);

		custom_report_server = new;
		custom_report_server.in_order = 1;
		uvm_report_server::set_server(custom_report_server);
	endfunction : build_phase

	function void connect_phase(uvm_phase phase);
		super.connect_phase(phase);
		tx_vif = tx_agent.mon.vif;
		rx_vif = rx_agent.mon.vif;
		tx_agent.mon.analysis_port.connect(tx_log.analysis_export);
		rx_agent.mon.analysis_port.connect(rx_log.analysis_export);
	endfunction : connect_phase

	task reset_phase(uvm_phase phase);
		super.reset_phase(phase);
		phase.raise_objection(this);
		@(posedge tx_agent.mon.vif.aresetn);
		phase.drop_objection(this);
	endtask

	// Sends the items on the transmitter's sequencer and returns when the
	// driver has completed the last one.
	task send_items(ovip_axi_stream_trans items[$]);
		ovip_axi_stream_items_seq seq = ovip_axi_stream_items_seq::type_id::create("items_seq");
		seq.items = items;
		seq.start(tx_agent.master_sqr);
	endtask

	// A passive transmitter agent has no driver, so TVALID is LOW from time 0
	// here, as the master driver has it.
	task run_phase(uvm_phase phase);
		super.run_phase(phase);
		if(is_tx_active == UVM_PASSIVE) wire_idle();
	endtask

	// TVALID LOW and the payload at 0, the idle values of the master driver.
	function void wire_idle();
		tx_vif.master_cb.tvalid  <= 1'b0;
		tx_vif.master_cb.tdata   <= '0;
		tx_vif.master_cb.tstrb   <= '0;
		tx_vif.master_cb.tkeep   <= '0;
		tx_vif.master_cb.tlast   <= 1'b0;
		tx_vif.master_cb.tid     <= '0;
		tx_vif.master_cb.tdest   <= '0;
		tx_vif.master_cb.tuser   <= '0;
		tx_vif.master_cb.twakeup <= 1'b0;
	endfunction

	// One transfer: TVALID HIGH with these values until the handshake, then
	// the idle values. Call it from a thread that is aligned to master_cb
	// (after @(tx_vif.master_cb) or after another wire_transfer). Transfers
	// called in a row are back to back. `data` is 4-state, so a test can put
	// X on a byte lane.
	task wire_transfer(ovip_axi_stream_id_t tid, ovip_axi_stream_dest_t tdest,
	                   logic [$bits(ovip_axi_stream_data_t)-1:0] data, bit last,
	                   ovip_axi_stream_keep_t keep = 4'hF, ovip_axi_stream_strb_t strb = 4'hF);
		tx_vif.master_cb.tvalid <= 1'b1;
		tx_vif.master_cb.tdata  <= data;
		tx_vif.master_cb.tkeep  <= keep;
		tx_vif.master_cb.tstrb  <= strb;
		tx_vif.master_cb.tlast  <= last;
		tx_vif.master_cb.tid    <= tid;
		tx_vif.master_cb.tdest  <= tdest;
		@(tx_vif.master_cb iff tx_vif.master_cb.tready === 1'b1);
		wire_idle();
	endtask

	// The packet the receiver's monitor publishes for beats that
	// wire_transfer drove with its default TKEEP and TSTRB: the expected side
	// for a scoreboard.
	function ovip_axi_stream_trans wire_packet(ovip_axi_stream_id_t tid, ovip_axi_stream_dest_t tdest, ovip_axi_stream_data_t beats[$]);
		ovip_axi_stream_trans tr = ovip_axi_stream_trans::type_id::create("wire_packet");
		tr.id         = tid;
		tr.dest       = tdest;
		tr.data_beats = beats;
		foreach(beats[ii])
		begin
			if(rx_cfg.tkeep_en) tr.keep_beats.push_back(4'hF);
			if(rx_cfg.tstrb_en) tr.strb_beats.push_back(4'hF);
		end
		return tr;
	endfunction

	function void final_phase(uvm_phase phase);
		super.final_phase(phase);
		begin
			string expected_errors[$] = custom_report_server.expected_errors;
			custom_report_server.expected_errors.delete();
			foreach(expected_errors[ii])
				`uvm_error("AXIS_TEST/MISSING_EXP_ERROR", expected_errors[ii])
		end
	endfunction
endclass : ovip_axi_stream_base_test

`endif
