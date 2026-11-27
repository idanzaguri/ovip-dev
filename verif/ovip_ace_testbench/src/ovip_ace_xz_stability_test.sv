`ifndef OVIP_ACE_XZ_STABILITY_TEST__SV
`define OVIP_ACE_XZ_STABILITY_TEST__SV

// ACE signal stability and X/Z checks on passive monitors:
//   master_agent = passive ACE (tag "ACE"), slave_agent = passive ACE-Lite (tag "LITE").
//   - All simulators (including Verilator):
//     * AR stability on ARDOMAIN, ARSNOOP, ARBAR (reported once per transfer);
//     * AW stability on AWDOMAIN, AWSNOOP, AWBAR (ACE + LITE) and AWUNIQUE (ACE only);
//     * R stability on RRESP[3:2] (ACE only);
//     * AC/CR/CD stability (masked to acaddr_width / cddata_width, once per transfer)
//       and AC/CR/CD VALID deassertion before READY (ACE only).
//   - 4-state simulators (`ifndef VERILATOR):
//     * RRESP[3:2] = 2'bzz and AWUNIQUE = 1'bz pass on ACE-Lite and fail on ACE;
//     * steady X on ARDOMAIN across wait cycles triggers XZ_CHECK at handshake
//       without false STABILITY_CHECK;
//     * X on RACK, WACK, and AC/CR/CD payloads at their handshakes triggers XZ_CHECK.

class ovip_ace_xz_stability_test extends ovip_ace_base_test;
	`uvm_component_utils(ovip_ace_xz_stability_test)

	function new(string name = "ovip_ace_xz_stability_test", uvm_component parent);
		super.new(name, parent);
		is_master_active = UVM_PASSIVE;
		is_slave_active  = UVM_PASSIVE;
	endfunction

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		master_cfg.agent_tag = "ACE";
		master_cfg.profile   = OVIP_ACE_PROFILE_ACE;
		slave_cfg.agent_tag  = "LITE";
		slave_cfg.profile    = OVIP_ACE_PROFILE_ACE_LITE;
	endfunction

	task finish_1beat_read_from_r(bit [3:0] id = 0, logic [3:0] rresp = 4'b0000);
		slave_vif.slave_cb.rvalid   <= 1'b1;
		slave_vif.slave_cb.rid      <= id;
		slave_vif.slave_cb.rdata    <= ovip_axi_data_t'(64'h1234);
		slave_vif.slave_cb.rresp    <= rresp;
		slave_vif.slave_cb.rlast    <= 1'b1;
		master_vif.master_cb.rready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.rvalid   <= 1'b0;
		slave_vif.slave_cb.rresp    <= 4'b0000;
		slave_vif.slave_cb.rlast    <= 1'b0;
		master_vif.master_cb.rready <= 1'b0;
		master_vif.master_cb.rack   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.rack   <= 1'b0;
		@(master_vif.master_cb);
	endtask

	task finish_1beat_write_from_w(bit [3:0] id = 0);
		master_vif.master_cb.wvalid <= 1'b1;
		master_vif.master_cb.wdata  <= ovip_axi_data_t'(64'h5678);
		master_vif.master_cb.wstrb  <= 'hFF;
		master_vif.master_cb.wlast  <= 1'b1;
		slave_vif.slave_cb.wready   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.wvalid <= 1'b0;
		master_vif.master_cb.wlast  <= 1'b0;
		slave_vif.slave_cb.wready   <= 1'b0;
		slave_vif.slave_cb.bvalid   <= 1'b1;
		slave_vif.slave_cb.bid      <= id;
		master_vif.master_cb.bready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.bvalid   <= 1'b0;
		master_vif.master_cb.bready <= 1'b0;
		master_vif.master_cb.wack   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.wack   <= 1'b0;
		@(master_vif.master_cb);
	endtask

	task main_phase(uvm_phase phase);
		ovip_ace_cddata_t cd_upper1, cd_upper2;
		super.main_phase(phase);
		phase.raise_objection(this);
		@(master_vif.master_cb);

		// 1. AR stability: change ARDOMAIN, ARSNOOP (within legal Lite subset), ARBAR once across 3 wait cycles
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*ARDOMAIN");
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*ARSNOOP");
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*ARBAR");
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.araddr   <= 'h00;
		master_vif.master_cb.arlen    <= 0;
		master_vif.master_cb.arsize   <= OVIP_AXI_SIZE_8B;
		master_vif.master_cb.arburst  <= OVIP_AXI_BURST_INCR;
		master_vif.master_cb.ardomain <= OVIP_ACE_DOMAIN_INNER_SHAREABLE;
		master_vif.master_cb.arsnoop  <= OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE;
		master_vif.master_cb.arbar    <= 2'b00;
		slave_vif.slave_cb.arready    <= 1'b0;
		@(master_vif.master_cb);
		master_vif.master_cb.ardomain <= OVIP_ACE_DOMAIN_OUTER_SHAREABLE;
		master_vif.master_cb.arsnoop  <= OVIP_ACE_ARSNOOP_DVM_MESSAGE;
		master_vif.master_cb.arbar    <= 2'b10;
		repeat(3) @(master_vif.master_cb);
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		master_vif.master_cb.arsnoop  <= 4'b0;
		master_vif.master_cb.arbar    <= 2'b0;
		slave_vif.slave_cb.arready    <= 1'b0;
		finish_1beat_read_from_r();

		// 2. AW stability: AWDOMAIN, AWSNOOP, AWBAR (ACE + LITE) and AWUNIQUE (ACE only!)
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*AWDOMAIN");
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*AWSNOOP");
		expect_errors(2, "AXI_MON/STABILITY_CHECK.*AWBAR");
		expect_errors(1, "ACE/AXI_MON/STABILITY_CHECK.*AWUNIQUE");
		master_vif.master_cb.awvalid  <= 1'b1;
		master_vif.master_cb.awaddr   <= 'h40;
		master_vif.master_cb.awlen    <= 0;
		master_vif.master_cb.awsize   <= OVIP_AXI_SIZE_8B;
		master_vif.master_cb.awburst  <= OVIP_AXI_BURST_INCR;
		master_vif.master_cb.awdomain <= OVIP_ACE_DOMAIN_INNER_SHAREABLE;
		master_vif.master_cb.awsnoop  <= OVIP_ACE_AWSNOOP_WRITE_LINE_UNIQUE;
		master_vif.master_cb.awbar    <= 2'b00;
		master_vif.master_cb.awunique <= 1'b0;
		slave_vif.slave_cb.awready    <= 1'b0;
		@(master_vif.master_cb);
		master_vif.master_cb.awdomain <= OVIP_ACE_DOMAIN_OUTER_SHAREABLE;
		master_vif.master_cb.awsnoop  <= OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE;
		master_vif.master_cb.awbar    <= 2'b10;
		master_vif.master_cb.awunique <= 1'b1;
		repeat(3) @(master_vif.master_cb);
		slave_vif.slave_cb.awready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.awvalid  <= 1'b0;
		master_vif.master_cb.awbar    <= 2'b00;
		master_vif.master_cb.awunique <= 1'b0;
		slave_vif.slave_cb.awready    <= 1'b0;
		finish_1beat_write_from_w();

		// 3. R stability on RRESP[3:2]: ACE reports, LITE ignores
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.araddr   <= 'h80;
		master_vif.master_cb.ardomain <= OVIP_ACE_DOMAIN_NON_SHAREABLE;
		master_vif.master_cb.arsnoop  <= OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE;
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		slave_vif.slave_cb.arready    <= 1'b0;

		expect_errors(1, "ACE/AXI_MON/STABILITY_CHECK.*RRESP\\[3:2\\]");
		slave_vif.slave_cb.rvalid     <= 1'b1;
		slave_vif.slave_cb.rlast      <= 1'b1;
		slave_vif.slave_cb.rresp      <= 4'b0000;
		master_vif.master_cb.rready   <= 1'b0;
		@(master_vif.master_cb);
		slave_vif.slave_cb.rresp      <= 4'b1100; // change [3:2] only
		repeat(2) @(master_vif.master_cb);
		master_vif.master_cb.rready   <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.rvalid     <= 1'b0;
		slave_vif.slave_cb.rlast      <= 1'b0;
		slave_vif.slave_cb.rresp      <= 4'b0000;
		master_vif.master_cb.rready   <= 1'b0;
		master_vif.master_cb.rack     <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.rack     <= 1'b0;
		@(master_vif.master_cb);

		// 4. Snoop AC/CR/CD valid deassertion and stability (ACE only; LITE ignores snoops)
		// 4a: ACVALID deasserted before ACREADY, and upper-bit ACADDR change ignored
		expect_errors(1, "ACE/ACE_MON/AC_VALID_DEASSERTED");
		slave_vif.slave_cb.acvalid   <= 1'b1;
		slave_vif.slave_cb.acaddr    <= ovip_ace_acaddr_t'(64'h1111_0000_0000_0100);
		slave_vif.slave_cb.acsnoop   <= OVIP_ACE_ACSNOOP_READ_SHARED;
		master_vif.master_cb.acready <= 1'b0;
		@(master_vif.master_cb);
		slave_vif.slave_cb.acaddr    <= ovip_ace_acaddr_t'(64'h2222_0000_0000_0100); // upper bits > 32b only: no error
		@(master_vif.master_cb);
		slave_vif.slave_cb.acvalid   <= 1'b0; // illegal drop
		@(master_vif.master_cb);

		// 4b: AC payload change within acaddr_width (reported once across 3 wait cycles), then handshake
		expect_errors(1, "ACE/ACE_MON/AC_STABILITY");
		slave_vif.slave_cb.acvalid   <= 1'b1;
		slave_vif.slave_cb.acaddr    <= 'h100;
		@(master_vif.master_cb);
		slave_vif.slave_cb.acaddr    <= 'h140;
		repeat(3) @(master_vif.master_cb);
		master_vif.master_cb.acready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.acvalid   <= 1'b0;
		master_vif.master_cb.acready <= 1'b0;

		// 4c: CRVALID deasserted, then CRRESP stability change, then handshake with DT=1
		expect_errors(1, "ACE/ACE_MON/CR_VALID_DEASSERTED");
		master_vif.master_cb.crvalid <= 1'b1;
		master_vif.master_cb.crresp  <= 5'b00001;
		slave_vif.slave_cb.crready   <= 1'b0;
		@(master_vif.master_cb);
		master_vif.master_cb.crvalid <= 1'b0;
		@(master_vif.master_cb);

		expect_errors(1, "ACE/ACE_MON/CR_STABILITY");
		master_vif.master_cb.crvalid <= 1'b1;
		master_vif.master_cb.crresp  <= 5'b00001;
		@(master_vif.master_cb);
		master_vif.master_cb.crresp  <= 5'b01001;
		repeat(3) @(master_vif.master_cb);
		slave_vif.slave_cb.crready   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.crvalid <= 1'b0;
		slave_vif.slave_cb.crready   <= 1'b0;

		// 4d: CD upper-bit change ignored, CDVALID deasserted, CDDATA stability change, then 8 beats
		cd_upper1 = '0; cd_upper1[63:0] = 64'h7000; cd_upper1[127:64] = 64'hAAAA;
		cd_upper2 = '0; cd_upper2[63:0] = 64'h7000; cd_upper2[127:64] = 64'hBBBB;
		expect_errors(1, "ACE/ACE_MON/CD_VALID_DEASSERTED");
		master_vif.master_cb.cdvalid <= 1'b1;
		master_vif.master_cb.cddata  <= cd_upper1;
		master_vif.master_cb.cdlast  <= 1'b0;
		slave_vif.slave_cb.cdready   <= 1'b0;
		@(master_vif.master_cb);
		master_vif.master_cb.cddata  <= cd_upper2; // upper bits > 64b only: no error
		@(master_vif.master_cb);
		master_vif.master_cb.cdvalid <= 1'b0;
		@(master_vif.master_cb);

		expect_errors(1, "ACE/ACE_MON/CD_STABILITY");
		master_vif.master_cb.cdvalid <= 1'b1;
		master_vif.master_cb.cddata  <= ovip_ace_cddata_t'(64'h7000);
		@(master_vif.master_cb);
		master_vif.master_cb.cddata  <= ovip_ace_cddata_t'(64'h7999);
		repeat(3) @(master_vif.master_cb);
		for(int i = 0; i < 8; i++)
		begin
			master_vif.master_cb.cdvalid <= 1'b1;
			master_vif.master_cb.cddata  <= ovip_ace_cddata_t'(64'h7999 + i);
			master_vif.master_cb.cdlast  <= (i == 7);
			slave_vif.slave_cb.cdready   <= 1'b1;
			@(master_vif.master_cb);
		end
		master_vif.master_cb.cdvalid <= 1'b0;
		master_vif.master_cb.cdlast  <= 1'b0;
		slave_vif.slave_cb.cdready   <= 1'b0;
		@(master_vif.master_cb);

`ifndef VERILATOR
		// 5a. RRESP = 4'bzz00: LITE passes, ACE reports XZ_CHECK
		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*RRESP");
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.araddr   <= 'h100;
		master_vif.master_cb.ardomain <= OVIP_ACE_DOMAIN_NON_SHAREABLE;
		master_vif.master_cb.arsnoop  <= OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE;
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		slave_vif.slave_cb.arready    <= 1'b0;
		finish_1beat_read_from_r(0, 4'bzz00);

		// 5b. AWUNIQUE = 1'bz: LITE passes, ACE reports XZ_CHECK
		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*AWUNIQUE");
		master_vif.master_cb.awvalid  <= 1'b1;
		master_vif.master_cb.awaddr   <= 'h140;
		master_vif.master_cb.awdomain <= OVIP_ACE_DOMAIN_NON_SHAREABLE;
		master_vif.master_cb.awsnoop  <= OVIP_ACE_AWSNOOP_WRITE_NO_SNOOP_OR_WRITE_UNIQUE;
		master_vif.master_cb.awunique <= 1'bz;
		slave_vif.slave_cb.awready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.awvalid  <= 1'b0;
		master_vif.master_cb.awunique <= 1'b0;
		slave_vif.slave_cb.awready    <= 1'b0;
		finish_1beat_write_from_w();

		// 5c. Steady X on ARDOMAIN across 2 wait cycles: no STABILITY_CHECK, XZ_CHECK on handshake
		expect_errors(2, "AXI_MON/XZ_CHECK.*ARDOMAIN");
		master_vif.master_cb.arvalid  <= 1'b1;
		master_vif.master_cb.araddr   <= 'h180;
		master_vif.master_cb.ardomain <= 2'b0x;
		master_vif.master_cb.arsnoop  <= OVIP_ACE_ARSNOOP_READ_NO_SNOOP_OR_READ_ONCE;
		slave_vif.slave_cb.arready    <= 1'b0;
		repeat(2) @(master_vif.master_cb);
		slave_vif.slave_cb.arready    <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.arvalid  <= 1'b0;
		master_vif.master_cb.ardomain <= 2'b00;
		slave_vif.slave_cb.arready    <= 1'b0;
		finish_1beat_read_from_r();

		// 5d. X on RACK, WACK, and AC/CR/CD payloads (ACE only)
		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*RACK");
		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*WACK");
		master_vif.master_cb.rack <= 1'bx;
		master_vif.master_cb.wack <= 1'bx;
		@(master_vif.master_cb);
		master_vif.master_cb.rack <= 1'b0;
		master_vif.master_cb.wack <= 1'b0;

		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*ACADDR");
		slave_vif.slave_cb.acvalid   <= 1'b1;
		slave_vif.slave_cb.acaddr    <= 32'h0000_01xx;
		slave_vif.slave_cb.acsnoop   <= OVIP_ACE_ACSNOOP_READ_ONCE;
		master_vif.master_cb.acready <= 1'b1;
		@(master_vif.master_cb);
		slave_vif.slave_cb.acvalid   <= 1'b0;
		slave_vif.slave_cb.acaddr    <= '0;
		master_vif.master_cb.acready <= 1'b0;

		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*CRRESP");
		master_vif.master_cb.crvalid <= 1'b1;
		master_vif.master_cb.crresp  <= 5'bx0001; // WasUnique=x, DT=1
		slave_vif.slave_cb.crready   <= 1'b1;
		@(master_vif.master_cb);
		master_vif.master_cb.crvalid <= 1'b0;
		master_vif.master_cb.crresp  <= '0;
		slave_vif.slave_cb.crready   <= 1'b0;

		expect_errors(1, "ACE/AXI_MON/XZ_CHECK.*CDDATA");
		for(int i = 0; i < 8; i++)
		begin
			master_vif.master_cb.cdvalid <= 1'b1;
			if(i == 0) master_vif.master_cb.cddata <= 64'h0000_0000_0000_00xx;
			else       master_vif.master_cb.cddata <= ovip_ace_cddata_t'(64'h8000 + i);
			master_vif.master_cb.cdlast  <= (i == 7);
			slave_vif.slave_cb.cdready   <= 1'b1;
			@(master_vif.master_cb);
		end
		master_vif.master_cb.cdvalid <= 1'b0;
		master_vif.master_cb.cddata  <= '0;
		master_vif.master_cb.cdlast  <= 1'b0;
		slave_vif.slave_cb.cdready   <= 1'b0;
		@(master_vif.master_cb);
`endif

		phase.drop_objection(this);
	endtask
endclass : ovip_ace_xz_stability_test

`endif
