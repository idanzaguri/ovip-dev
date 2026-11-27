// Unit test for ovip_mem_space, the memory built from memories with an
// address map. Standalone, no AXI agents. Checks the three ways a region
// maps to a sub (the system address, the offset, packed), an alias, a
// striped region, accesses that cross a map boundary, the word helpers, the
// random fill, the compare, the refusal of a hole and of an overlapping
// region, and the valid ranges every region puts on its sub-memory. Then the
// corners: a boundary inside a memory word, the top of the address space,
// byte enables of another length than the data, a sub listed twice in a stripe.

// Swallows one message id (an error or a fatal) and counts it.
class ovip_mem_space_catcher extends uvm_report_catcher;
	string id;
	int caught;
	function new(string name = "ovip_mem_space_catcher", string id = "");
		super.new(name);
		this.id = id;
	endfunction
	function action_e catch();
		if (get_id() == id) begin caught++; return CAUGHT; end
		return THROW;
	endfunction
endclass : ovip_mem_space_catcher


class ovip_mem_space_test extends uvm_test;
	typedef ovip_mem_space::addr_t addr_t;

	ovip_mem       a, b, c, d, s[4];
	ovip_mem_space space;
	int ia, ib, ic, id, is[4];
	// the shadow (same map, fresh subs) and an untouched space, for compare;
	// components, so they are built in build_phase like everything else
	ovip_mem       a2, b2, c2, d2, s2[4], e[8];
	ovip_mem_space shadow, empty;
	ovip_mem       pstripe[3];      // the partial-stripe case
	ovip_mem_space pspace;
	ovip_mem       cmem[8];         // the corner cases
	ovip_mem_space cspace[4];
	int checks;

	`uvm_component_utils(ovip_mem_space_test)

	function new(string name = "ovip_mem_space_test", uvm_component parent);
		super.new(name, parent);
	endfunction : new

	function void build_phase(uvm_phase phase);
		super.build_phase(phase);
		a = ovip_mem::type_id::create("a", this);
		b = ovip_mem::type_id::create("b", this);
		c = ovip_mem::type_id::create("c", this);
		d = ovip_mem::type_id::create("d", this);
		foreach (s[i]) s[i] = ovip_mem::type_id::create($sformatf("s%0d", i), this);
		space = ovip_mem_space::type_id::create("space", this);
		a2 = ovip_mem::type_id::create("a2", this); b2 = ovip_mem::type_id::create("b2", this);
		c2 = ovip_mem::type_id::create("c2", this); d2 = ovip_mem::type_id::create("d2", this);
		foreach (s2[i]) s2[i] = ovip_mem::type_id::create($sformatf("s2_%0d", i), this);
		foreach (e[i])  e[i]  = ovip_mem::type_id::create($sformatf("e%0d", i), this);
		shadow = ovip_mem_space::type_id::create("shadow", this);
		empty  = ovip_mem_space::type_id::create("empty", this);
		foreach (pstripe[i]) pstripe[i] = ovip_mem::type_id::create($sformatf("p%0d", i), this);
		pspace = ovip_mem_space::type_id::create("pspace", this);
		foreach (cmem[i])   cmem[i]   = ovip_mem::type_id::create($sformatf("cmem%0d", i), this);
		foreach (cspace[i]) cspace[i] = ovip_mem_space::type_id::create($sformatf("cspace%0d", i), this);
	endfunction : build_phase

	// A byte that depends on its system address, so a misplaced byte shows.
	function byte pat(addr_t addr);
		return byte'(addr[7:0] ^ addr[15:8] ^ 8'h5A);
	endfunction

	function ovip_bytestream pattern(addr_t addr, int size);
		ovip_bytestream q;
		for (int i = 0; i < size; i++) q.push_back(pat(addr + i));
		return q;
	endfunction

	function void expect_ok(bit ok, string what);
		checks++;
		if (!ok) `uvm_error("MEM_SPACE_TEST", what)
	endfunction

	function void build_map(ovip_mem_space sp, ovip_mem ma, ovip_mem mb, ovip_mem mc, ovip_mem md, ovip_mem ms[4], output int xa, output int xb, output int xc, output int xd, output int xs[4]);
		int stripe[$];
		xa = sp.add_sub(ma, "A"); xb = sp.add_sub(mb, "B"); xc = sp.add_sub(mc, "C"); xd = sp.add_sub(md, "D");
		foreach (ms[i]) begin xs[i] = sp.add_sub(ms[i]); stripe.push_back(xs[i]); end
		sp.add_region("ram",    'h1000, 'h1000, xa, 'h1000);   // A sees the system address
		sp.add_region("ram2",   'h2000, 'h1000, xd, 0);        // D sees the offset; contiguous with ram
		sp.add_region("alias0", 'h8000, 'h100,  xb, 0);        // two system ranges on B's first 256 bytes
		sp.add_region("alias1", 'h9000, 'h100,  xb, 0);
		sp.add_region("cmp0",   'hA000, 'h200,  xc, 0);        // C's regions packed back to back
		sp.add_region("cmp1",   'hC000, 'h100,  xc, 'h200);
		sp.add_striped_region("ddr", 'h10000, 'h1000, stripe, 512);
	endfunction

	task run_phase(uvm_phase phase);
		super.run_phase(phase);
		phase.raise_objection(this);
		build_map(space, a, b, c, d, s, ia, ib, ic, id, is);
		`uvm_info("MEM_SPACE_TEST", {"the map:\n", space.map2string()}, UVM_LOW)

		// resolve, covers
		begin
			int sub; addr_t sa, run;
			expect_ok(space.num_regions() == 7, "7 regions");
			expect_ok(space.resolve('h1234, sub, sa, run) && sub == ia && sa == 'h1234 && run == 'h1000 - 'h234, "resolve inside ram");
			expect_ok(space.resolve('h2010, sub, sa, run) && sub == id && sa == 'h10 && run == 'hFF0, "resolve inside ram2 (offset view)");
			expect_ok(!space.resolve('h3000, sub, sa, run), "0x3000 is a hole");
			expect_ok(space.resolve('hC010, sub, sa, run) && sub == ic && sa == 'h210, "resolve inside cmp1 (packed view)");
			expect_ok(space.resolve('h10000 + 512*5 + 7, sub, sa, run) && sub == is[1] && sa == 512 + 7 && run == 512 - 7, "resolve chunk 5 of the stripe");
			expect_ok(space.covers('h1FF8, 16), "ram + ram2 cover 0x1FF8..0x2007");
			expect_ok(!space.covers('h2FF8, 16), "0x2FF8..0x3007 runs into the hole");
		end

		// a write that crosses from ram (A) into ram2 (D)
		begin
			ovip_bytestream w = pattern('h1FF8, 16), r;
			space.write_bytestream('h1FF8, w);
			r = a.read_bytestream('h1FF8, 8); expect_ok(r == w[0:7],  "A holds the first 8 bytes at its own address");
			r = d.read_bytestream(0, 8);      expect_ok(r == w[8:15], "D holds the last 8 bytes at offset 0");
			r = space.read_bytestream('h1FF8, 16); expect_ok(r == w, "the parent gathers the 16 bytes back");
		end

		// an alias: two system ranges on the same B bytes
		begin
			ovip_bytestream w = pattern('h8010, 4), r;
			space.write_bytestream('h8010, w);
			r = space.read_bytestream('h9010, 4); expect_ok(r == w, "written through alias0, read back through alias1");
			r = b.read_bytestream('h10, 4);       expect_ok(r == w, "B holds it at offset 0x10");
		end

		// the packed view
		begin
			ovip_bytestream w = pattern('hC010, 4), r;
			space.write_bytestream('hC010, w);
			r = c.read_bytestream('h210, 4); expect_ok(r == w, "cmp1 lands on C after cmp0's 0x200 bytes");
		end

		// the striped region: 4 KiB over four subs, 512 bytes a chunk
		begin
			ovip_bytestream w = pattern('h10000, 'h1000), r;
			space.write_bytestream('h10000, w);
			foreach (s[k])
				for (int cc = 0; cc < 2; cc++)
				begin
					int chunk = 4*cc + k;
					r = s[k].read_bytestream(cc*512, 512);
					expect_ok(r == w[chunk*512 : chunk*512 + 511], $sformatf("sub %0d holds chunk %0d at its offset %0d", k, chunk, cc*512));
				end
			r = space.read_bytestream('h10000, 'h1000); expect_ok(r == w, "the parent gathers the 4 KiB in order");
			r = space.read_bytestream('h10000 + 512 - 32, 64); expect_ok(r == w[512-32 : 512+31], "a read across a chunk boundary");
		end

		// the word helpers, across the ram/ram2 boundary, with byte enables
		begin
			ovip_bytestream r;
			space.write('h1FFE, 32'h11223344);
			expect_ok(space.read('h1FFE) == 32'h11223344, "word read back across the boundary");
			r = a.read_bytestream('h1FFE, 2); expect_ok(r[0] == 8'h44 && r[1] == 8'h33, "A got the low two bytes");
			r = d.read_bytestream(0, 2);      expect_ok(r[0] == 8'h22 && r[1] == 8'h11, "D got the high two bytes");
			space.write('h1FFE, 32'hAABBCCDD, 4'b0101);
			expect_ok(space.read('h1FFE) == 32'h11BB33DD, "byte enables keep bytes 1 and 3");
		end

		// a random fill reads back the same twice, and lives in the sub
		begin
			ovip_bytestream r1, r2, r3;
			space.fill_random('hA000, 64);
			r1 = space.read_bytestream('hA000, 64);
			r2 = space.read_bytestream('hA000, 64);
			r3 = c.read_bytestream(0, 64);
			expect_ok(r1 == r2 && r1 == r3 && r1.size() == 64, "fill_random is stable and lands on C");
		end

		// compare against a shadow with the same map
		begin
			int xa, xb, xc, xd, xs[4];
			int lines = 0;
			build_map(shadow, a2, b2, c2, d2, s2, xa, xb, xc, xd, xs);
			for (int i = 0; i < space.num_regions(); i++)
			begin
				ovip_mem_space::region_t rg = space.get_region(i);
				ovip_bytestream w = space.read_bytestream(rg.base, int'(rg.size));
				shadow.write_bytestream(rg.base, w);
			end
			expect_ok(space.compare(shadow) == 0, "a copy compares equal");
			begin
				ovip_bytestream one = '{8'hFF};
				shadow.write_bytestream('h1010, one);
				expect_ok(space.compare(shadow, "poked", 0) == 1, "one changed byte is one mismatch");
			end
			foreach (e[i]) void'(empty.add_sub(e[i]));
			foreach (space.subs[i]) lines += space.subs[i].num_lines();
			expect_ok(space.compare(empty, "empty", 0) == lines, "every touched line is a mismatch against an untouched space");
		end

		// a hole is refused, with nothing done
		begin
			ovip_mem_space_catcher catcher = new("hole", "MEM_SPACE/HOLE");
			ovip_bytestream w = pattern('h3000, 4), r;
			uvm_report_cb::add(null, catcher);
			space.write_bytestream('h3000, w);
			r = space.read_bytestream('h2FFE, 4);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 2, "a write into a hole and a read across one each report MEM_SPACE/HOLE");
			expect_ok(r.size() == 0, "the refused read returns nothing");
		end

		// a region that overlaps one in the map is refused, and the map is untouched
		begin
			ovip_mem_space_catcher catcher = new("overlap", "MEM_SPACE/OVERLAP");
			uvm_report_cb::add(null, catcher);
			space.add_region("bad", 'h1800, 'h100, ia, 0);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 1, "an overlapping region reports MEM_SPACE/OVERLAP");
			expect_ok(space.num_regions() == 7, "the refused region is not in the map");
		end

		// every sub is bounded to what the map put on it
		begin
			ovip_mem_space_catcher catcher = new("range", "MEM/OUT_OF_RANGE");
			ovip_bytestream w = pattern('h2000, 4), r;
			expect_ok(a.num_valid_ranges() == 1 && a.is_valid('h1000, 'h1000) && !a.is_valid('h0FFF, 2) && !a.is_valid('h2000, 1), "A is valid on [0x1000, 0x2000) only");
			expect_ok(d.num_valid_ranges() == 1 && d.is_valid(0, 'h1000) && !d.is_valid('h1000, 1), "D is valid on [0, 0x1000)");
			expect_ok(b.num_valid_ranges() == 2 && b.is_valid(0, 'h100) && !b.is_valid('h100, 1), "B's two aliases give one valid span");
			expect_ok(c.num_valid_ranges() == 2 && c.is_valid('h180, 'h100) && !c.is_valid('h2FF, 2), "C's packed regions touch, so a span across them is valid");
			foreach (s[k])
				expect_ok(s[k].num_valid_ranges() == 1 && s[k].is_valid(0, 1024) && !s[k].is_valid(1024, 1), $sformatf("stripe sub %0d is valid on its two chunks, [0, 1024)", k));
			uvm_report_cb::add(null, catcher);
			a.write_bytestream('h2000, w);        // one past A's region
			r = a.read_bytestream('h0FFE, 4);      // starts below it
			void'(a.read('h2000));
			a.write('h0FFC, 32'h1);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 4, "a write, a byte read, a word read and a word write outside the range each report MEM/OUT_OF_RANGE");
			expect_ok(!a.line_exists('h2000) && !a.line_exists('h0FFC) && r.size() == 0, "nothing was created or read outside the range");
		end

		// a striped region whose last chunk is partial bounds its subs exactly
		begin
			ovip_mem p0, p1, p2;
			ovip_mem_space part;
			int stripe[$];
			p0 = pstripe[0]; p1 = pstripe[1]; p2 = pstripe[2]; part = pspace;
			stripe.push_back(part.add_sub(p0)); stripe.push_back(part.add_sub(p1)); stripe.push_back(part.add_sub(p2));
			part.add_striped_region("odd", 'h100000, 7 * 64 + 16, stripe, 64);   // 8 chunks, the last 16 bytes
			expect_ok(p0.is_valid(0, 3 * 64) && !p0.is_valid(3 * 64, 1), "sub 0 holds chunks 0, 3, 6: 192 bytes");
			expect_ok(p1.is_valid(0, 2 * 64 + 16) && !p1.is_valid(2 * 64 + 16, 1), "sub 1 holds chunks 1, 4 and the partial 7: 144 bytes");
			expect_ok(p2.is_valid(0, 2 * 64) && !p2.is_valid(2 * 64, 1), "sub 2 holds chunks 2, 5: 128 bytes");
		end

		// a boundary inside a memory word: the bytes inside the valid ranges
		// read back, with no MEM/OUT_OF_RANGE
		begin
			ovip_mem_space_catcher catcher = new("inside", "MEM/OUT_OF_RANGE");
			ovip_bytestream w = '{8'h11, 8'h22}, r;
			uvm_report_cb::add(null, catcher);
			cmem[0].add_valid_range('h1002, 2);
			cmem[0].write_bytestream('h1002, w);
			r = cmem[0].read_bytestream('h1002, 2);
			expect_ok(r == w, "a valid range inside one word reads back what was written");
			begin
				int stripe[$];
				ovip_bytestream w16 = pattern('h20000, 16), w21 = pattern('h30000, 21);
				ovip_mem_space sp = cspace[0];
				sp.add_region("lo", 'h20000, 6,  sp.add_sub(cmem[1]), 0);
				sp.add_region("hi", 'h20006, 10, sp.add_sub(cmem[2]), 0);
				sp.write_bytestream('h20000, w16);
				r = sp.read_bytestream('h20000, 16);
				expect_ok(r == w16, "a read across two regions that meet inside a word");
				sp = cspace[1];
				stripe.push_back(sp.add_sub(cmem[3])); stripe.push_back(sp.add_sub(cmem[4]));
				sp.add_striped_region("s6", 'h30000, 21, stripe, 6);
				sp.write_bytestream('h30000, w21);
				r = sp.read_bytestream('h30000, 21);
				expect_ok(r == w21, "a stripe of 6-byte chunks reads back");
			end
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 0, "no MEM/OUT_OF_RANGE on bytes inside the valid ranges");
		end

		// the top of the address space: a region that ends at 2^64 takes
		// accesses and refuses a region that overlaps it, and an access that
		// ends at 2^64 is still checked
		begin
			ovip_mem_space_catcher catcher = new("top", "MEM_SPACE/OVERLAP");
			ovip_mem_space sp = cspace[2];
			ovip_bytestream w = pattern(64'hFFFF_FFFF_FFFF_FFF0, 16), r;
			int it = sp.add_sub(cmem[5]);
			sp.add_region("top", 64'hFFFF_FFFF_FFFF_F000, 'h1000, it, 64'hFFFF_FFFF_FFFF_F000);
			uvm_report_cb::add(null, catcher);
			sp.add_region("bad", 64'hFFFF_FFFF_FFFF_F800, 'h100, it, 0);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 1 && sp.num_regions() == 1, "a region that overlaps one ending at 2^64 is refused");
			sp.write_bytestream(64'hFFFF_FFFF_FFFF_FFF0, w);
			r = sp.read_bytestream(64'hFFFF_FFFF_FFFF_FFF0, 16);
			expect_ok(r == w, "the last 16 bytes of the address space read back");
			expect_ok(cmem[5].is_valid(64'hFFFF_FFFF_FFFF_F000, 'h1000) && !cmem[5].is_valid(64'hFFFF_FFFF_FFFF_EFFF, 2), "the sub is valid up to 2^64 and not below its range");
			expect_ok(!a.is_valid(64'hFFFF_FFFF_FFFF_FFFC, 4), "an access that ends at 2^64 outside every range is not valid");
			sp.add_region("bot", 0, 'h1000, it, 0);
			expect_ok(!sp.covers(64'hFFFF_FFFF_FFFF_FFF8, 16), "covers() refuses a span that wraps past 2^64 into a region at 0");
			expect_ok(!cmem[5].is_valid(64'hFFFF_FFFF_FFFF_FFF8, 16), "is_valid() refuses a span that wraps past 2^64 into a range at 0");
			begin
				ovip_mem_space_catcher bad_range = new("wrap_range", "MEM/BAD_RANGE");
				ovip_mem_space_catcher bad_reg   = new("wrap_sub",   "MEM_SPACE/BAD_REGION");
				uvm_report_cb::add(null, bad_range);
				cmem[5].add_valid_range(64'hFFFF_FFFF_FFFF_F000, 'h2000);
				uvm_report_cb::delete(null, bad_range);
				expect_ok(bad_range.caught == 1 && cmem[5].num_valid_ranges() == 2, "add_valid_range refuses a range that wraps past 2^64");
				uvm_report_cb::add(null, bad_reg);
				sp.add_region("subwrap", 'h5000, 'h2000, it, 64'hFFFF_FFFF_FFFF_F000);
				uvm_report_cb::delete(null, bad_reg);
				expect_ok(bad_reg.caught == 1 && sp.num_regions() == 2, "add_region refuses a sub_base + size that wraps past 2^64");
			end
		end

		// byte enables of another length than the data, or a negative read size, are refused
		begin
			ovip_mem_space_catcher catcher = new("be", "MEM/BAD_ACCESS");
			ovip_mem_space_catcher sp_catcher = new("sp_neg", "MEM_SPACE/BAD_ACCESS");
			ovip_bytestream w = pattern('h100, 8), r1, r2;
			ovip_bitstream  be = '{1, 1, 1, 1};
			uvm_report_cb::add(null, catcher);
			cmem[6].write_bytestream('h100, w, be);
			r1 = cmem[6].read_bytestream('h100, -4);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 2 && r1.size() == 0 && cmem[6].num_lines() == 0, "mismatched byte enables and negative read size report MEM/BAD_ACCESS and touch nothing");
			uvm_report_cb::add(null, sp_catcher);
			r2 = space.read_bytestream('h1000, -4);
			uvm_report_cb::delete(null, sp_catcher);
			expect_ok(sp_catcher.caught == 1 && r2.size() == 0, "ovip_mem_space::read_bytestream with negative size reports MEM_SPACE/BAD_ACCESS");
		end

		// a sub listed twice in a stripe is refused
		begin
			ovip_mem_space_catcher catcher = new("dup", "MEM_SPACE/BAD_REGION");
			ovip_mem_space sp = cspace[3];
			int stripe[$];
			int i0 = sp.add_sub(cmem[6]);
			int i1 = sp.add_sub(cmem[7]);
			stripe = '{i0, i1, i0};
			uvm_report_cb::add(null, catcher);
			sp.add_striped_region("dup", 'h40000, 12, stripe, 4);
			uvm_report_cb::delete(null, catcher);
			expect_ok(catcher.caught == 1 && sp.num_regions() == 0, "a stripe that lists a sub twice reports MEM_SPACE/BAD_REGION");
		end

		`uvm_info("MEM_SPACE_TEST", $sformatf("%0d checks", checks), UVM_LOW)
		phase.drop_objection(this);
	endtask : run_phase
endclass : ovip_mem_space_test
