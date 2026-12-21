;; autosim.il -- simulate any cell with no testbench and no Maestro.
;;
;;   autosimRoot = "<unzipped folder>"   load(strcat(autosimRoot "/scripts/autosim.il"))
;;
;; ---------------------------------------------------------------------------
;; autosim(cell)  : truth table + waveforms + propagation delay of every arc
;; ---------------------------------------------------------------------------
;;   autosim("XOR2")
;;   autosim("XOR2" ?probes '("net8" "net16") ?expect (lambda (a b) list(if(a != b 1 0))))
;;   autosim("XOR3" ?T 2n ?vdd 0.9 ?corner "ss" ?temp 100)
;;   defaults: VDD = 1.0 V, corner tt, 25 C  (the paper's TT simulation / measurement conditions)
;;   autosim("XOR2X1" ?lib "gsclib045")                ; stock cell, same bench
;;
;;   1. functional run : ideal binary-count pulses on the inputs -> truth table, PNG, waves.txt
;;   2. delay run      : every input driven through 2 x INV (390n/260n = gsclib INVX1), outputs
;;                       loaded with INV + cload. Each input is toggled up and down for every
;;                       combination of the other inputs; tpd = 50%-in -> 50%-out.
;;                       -> table, per-output worst tpLH / tpHL / mean, delay.csv
;;
;;   keys: ?lib ?probes ?T ?vdd ?corner ?temp ?tr ?cload ?expect ?plotIt ?delay(t)
;;
;; ---------------------------------------------------------------------------
;; autoro(cell)   : ring oscillator -> f, stage delay, power, energy/cycle, EDP vs a stock cell
;; ---------------------------------------------------------------------------
;;   autoro("XOR2" ?ref "XOR2X1")                       ; all paths, all side values
;;   autoro("XOR2" ?ref "XOR2X1" ?path "A" ?side '(0)) ; one path / one side value only
;;   autoro("AND2" ?ref "AND2X1" ?vdd 0.9 ?corner "ss" ?temp 100 ?tstop 60n)
;;   autoro("HA" ?ref "ADDHX1")                         ; every output (Cout, Sout vs CO, S), one folder
;;   autoro("HA" ?ref "ADDHX1" ?out "Sout" ?refOut "S") ; only one output
;;
;;   The cell exactly as drawn in hpsc_cells vs the stock cell (?ref, gsclib045), for every output, every
;;   input path and every side-input value that makes that output follow that input. Outputs pair with
;;   the stock cell's in alphabetical order unless ?out/?refOut are given. The final line averages every
;;   timing path of every output (the paper's Table III, one number per cell).
;;   Ring = NAND2 enable + N (even) copies; side inputs tied to the cell's own VDD/VSS (paper Fig. 5a);
;;   only the cells' own supply current is counted. All rings run in parallel.
;;     f from rising VDD/2 crossings of the middle node after tstop/4 (whole periods)
;;     P = VDD * mean(I_DUT) over the same periods, t_stage = 1/(2 N f), E = P/f, EDP = P/f^2
;;   Output (overwritten every call): results/autoro/<cell>/ro.csv, ro_summary.txt, and one folder
;;   per cell / path / side with the ring netlist and spectre log.

;; ---- PORTABLE SETUP (added for the zip) -------------------------------------
;; Before load(), optionally set:   autosimRoot = "/path/to/DCMOS_hpsc_design"
;; and, if your PDK/python are elsewhere:  autosimModel = "..."   autosimPython = "..."
unless(boundp('autosimRoot) autosimRoot = "/home/asicuser1/Desktop/DCMOS_supervth")
unless(boundp('autosimModel) autosimModel = "/home/asicuser1/cadence_pdks/gpdk045_v_6_0/models/spectre/gpdk045.scs")
unless(boundp('autosimPython) autosimPython = "env -u LD_PRELOAD -u LD_LIBRARY_PATH python3")
;; -----------------------------------------------------------------------------
autosimOutDir = strcat(autosimRoot "/results/autosim")
autoroOutDir  = strcat(autosimRoot "/results/autoro")
autosimScript = strcat(autosimRoot "/scripts/autosim_plot.py")
autosimLast   = nil   ; list(ins outs table) of the last autosim run; table = list((inBits outBits) ...)

autosimInvSubckt = strcat(
  "subckt as_inv in out vp vn\n"
  "  MP (out in vp vp) g45p1svt w=390n l=45n nf=1 as=54.6f ad=54.6f ps=1.06u pd=1.06u sa=140n sb=140n sd=160n\n"
  "  MN (out in vn vn) g45n1svt w=260n l=45n nf=1 as=36.4f ad=36.4f ps=800n pd=800n sa=140n sb=140n sd=160n\n"
  "ends as_inv\n")
autosimNandSubckt = strcat(
  "subckt as_nand2 a b y vp vn\n"
  "  MP1 (y a vp vp) g45p1svt w=390n l=45n nf=1 as=54.6f ad=54.6f ps=1.06u pd=1.06u sa=140n sb=140n sd=160n\n"
  "  MP2 (y b vp vp) g45p1svt w=390n l=45n nf=1 as=54.6f ad=54.6f ps=1.06u pd=1.06u sa=140n sb=140n sd=160n\n"
  "  MN1 (y a x vn) g45n1svt w=260n l=45n nf=1 as=36.4f ad=36.4f ps=800n pd=800n sa=140n sb=140n sd=160n\n"
  "  MN2 (x b vn vn) g45n1svt w=260n l=45n nf=1 as=36.4f ad=36.4f ps=800n pd=800n sa=140n sb=140n sd=160n\n"
  "ends as_nand2\n")

;; ------------------------------------------------------------------ helpers
procedure(autosimSum(lst) let((s) s = 0.0 foreach(x lst s = s + x) s))   ; works for 1 element too
procedure(autosimNet(n) if(substring(n 1 1) == "/" n strcat("/" n)))

procedure(autosimIndex(name lst)
  let((i r) i = 0
    foreach(x lst when(x == name && !r r = i) i++)
    r))

procedure(autosimDrop(lst i)          ; lst without element i
  let((r j) j = 0
    foreach(x lst unless(j == i r = append1(r x)) j++)
    r))

procedure(autosimInsert(lst i x)      ; lst with x inserted at position i
  let((r j) j = 0
    foreach(y lst when(j == i r = append1(r x)) r = append1(r y) j++)
    when(j <= i r = append1(r x))
    r))

procedure(autosimReadLines(path)
  let((p line lines)
    p = infile(path)
    unless(p error("autosim: cannot read %s" path))
    while(gets(line p) lines = cons(line lines))
    close(p)
    reverse(lines)))

;; pins of <lib>/<cell>/schematic -> list(ins outs sup gnd)   (sup/gnd nil if no such pin)
procedure(autosimPins(lib cell)
  let((cv ins outs sup gnd)
    cv = dbOpenCellViewByType(lib cell "schematic" "" "r")
    unless(cv error("autosim: cannot open %s/%s/schematic" lib cell))
    foreach(term cv~>terminals
      let((nm up) nm = term~>name  up = upperCase(nm)
        cond(
          (member(up '("VDD" "VCC" "VPWR" "VDD!")) sup = nm)
          (member(up '("VSS" "GND" "VGND" "VSS!" "GND!")) gnd = nm)
          (term~>direction == "input" ins = cons(nm ins))
          (t outs = cons(nm outs)))))
    dbClose(cv)
    list(sort(ins 'alphalessp) sort(outs 'alphalessp) sup gnd)))

;; supply sources. Also drives the global nets (gsclib cells use VDD!/VSS! internally)
;; and a net literally called VDD/VSS when the cell has no such pin (e.g. MAC2 has no VSS pin).
procedure(autosimSupplies(p sup gnd)
  fprintf(p "V_SUP (%s 0) vsource dc=VDD type=dc\n" sup || "VDD")
  fprintf(p "V_GND (%s 0) vsource dc=0 type=dc\n" gnd || "VSS")
  fprintf(p "V_GVDD (VDD! 0) vsource dc=VDD type=dc\nV_GVSS (VSS! 0) vsource dc=0 type=dc\n")
  fprintf(p "V_gvdd (vdd! 0) vsource dc=VDD type=dc\nV_ggnd (gnd! 0) vsource dc=0 type=dc\n"))

procedure(autosimSetup(lib cell rdir stim vdd corner temp stop)
  simulator('spectre)
  design(lib cell "schematic")
  resultsDir(rdir)
  modelFile(list(autosimModel corner))
  definitionFile(stim)
  desVar("VDD" vdd)
  temp(temp)
  analysis('tran ?stop stop ?errpreset "moderate"))

procedure(autosimCross(w t1 t2 thr)
  car(errset(cross(clip(w t1 t2) thr 1 'either) nil)))

procedure(autosimSideTxt(ins i vec)
  let((s j) j = 0
    foreach(nm ins unless(j == i s = append1(s sprintf(nil "%s=%d" nm nth(j vec)))) j++)
    if(s buildString(s " ") "-")))

procedure(autosimFmtMax(lst) if(lst sprintf(nil "%.1f" apply('max lst)*1e12) "-"))

;; ------------------------------------------------------------------ autosim
procedure(autosim(cell @key (lib "hpsc_cells") (probes nil) (T 1e-9) (vdd 1.0)
                  (corner "tt") (temp 25) (tr 20e-12) (cload 1e-15)
                  (expect nil) (plotIt t) (delay t))
  let((pins ins outs sup gnd n nStates stop dir stim p k w bits okAll table
       sigs names tm val outBits want txt gui win png row)
    vdd = float(vdd)  temp = float(temp)  T = float(T)  tr = float(tr)  cload = float(cload)
    pins = autosimPins(lib cell)
    ins = car(pins)  outs = cadr(pins)  sup = caddr(pins)  gnd = cadddr(pins)
    n = length(ins)  nStates = expt(2 n)  stop = nStates * T
    printf("\nautosim %s/%s : inputs %L  outputs %L  supply %s/%s  stop %gs\n"
           lib cell ins outs sup || "(VDD net)" gnd || "(VSS net)" stop)

    ;; ---------- functional stimulus ----------
    dir = strcat(autosimOutDir "/" cell)
    system(sprintf(nil "mkdir -p %s" dir))
    stim = strcat(dir "/stimulus.scs")
    p = outfile(stim "w")
    fprintf(p "// generated by autosim.il for %s/%s (functional)\n" lib cell)
    autosimSupplies(p sup gnd)
    k = 0
    foreach(in ins
      w = T * expt(2 k)
      fprintf(p "V_%s (%s 0) vsource type=pulse val0=0 val1=VDD delay=%g period=%g width=%g rise=%g fall=%g\n"
              in in w 2*w w-tr tr tr)
      k++)
    foreach(o outs fprintf(p "C_%s (%s 0) capacitor c=%g\n" o o cload))
    close(p)

    autosimSetup(lib cell strcat(dir "/sim") stim vdd corner temp stop)
    run()
    unless(selectResult('tran) error("autosim: no tran results -- see %s/sim/psf/spectre.out" dir))

    ;; ---------- truth table ----------
    printf("\n%s  |  %s%s\n" buildString(ins " ") buildString(outs " ") if(expect "  | check" ""))
    okAll = t  table = nil
    for(s 0 nStates-1
      tm = (s + 0.8) * T
      bits = nil
      for(i 0 n-1 bits = append1(bits mod(xquotient(s expt(2 i)) 2)))
      outBits = nil  row = ""
      foreach(o outs
        val = value(v(autosimNet(o)) tm)
        outBits = append1(outBits if(val > vdd/2 1 0))
        row = strcat(row sprintf(nil "%d(%.2f) " car(last(outBits)) val)))
      table = append1(table list(bits outBits))
      txt = ""
      when(expect
        want = apply(expect bits)
        if(equal(want outBits) then txt = "  | OK" else txt = sprintf(nil "  | FAIL want %L" want) okAll = nil))
      printf("%s  |  %s%s\n" buildString(mapcar(lambda((b) sprintf(nil "%d" b)) bits) " ") row txt))
    when(expect printf(if(okAll "ALL STATES PASS\n" "*** SOME STATES FAIL ***\n")))
    autosimLast = list(ins outs table)

    ;; ---------- plot (always files; window too when in the GUI) ----------
    when(plotIt
      names = append(append(ins outs) probes)
      sigs  = mapcar(lambda((nm) v(autosimNet(nm))) names)
      png = strcat(dir "/" cell "_tran.png")
      gui = isCallable('hiGraphicMode) && hiGraphicMode()
      apply('ocnPrint append(sigs list(?output strcat(dir "/waves.txt") ?numberNotation 'scientific
                                      ?from 0 ?to stop ?step stop/2000)))
      system(sprintf(nil "%s %s %s/waves.txt %s '%s' %s" autosimPython autosimScript dir png buildString(names ",") cell))
      printf("waves: %s/waves.txt\nplot saved: %s\n" dir png)
      when(gui
        win = newWindow()
        apply('plot append(sigs list(?expr names)))
        printf("plotted in window\n")))

    ;; ---------- delay ----------
    when(delay && n > 0
      autosimDelay(lib cell ins outs sup gnd dir T vdd corner temp tr cload))
    okAll))

;; ------------------------------------------------------------------ delay bench
procedure(autosimDelay(lib cell ins outs sup gnd dir T vdd corner temp tr cload)
  let((n seq arcs k v0 v1 jj stim p prev cur pts nm stop rows tk te tin w b0 b1 tout
       sideTxt csv vec i0 lh hl all)
    n = length(ins)
    ;; sequence of input vectors: for every input i and every side combination:
    ;;   (i=0) -> (i=1) [rising arc] -> (i=0) [falling arc]
    k = 0
    for(i 0 n-1
      for(s 0 expt(2 n-1)-1
        v0 = nil  v1 = nil  jj = 0
        for(j 0 n-1
          if(j == i then
            v0 = append1(v0 0)  v1 = append1(v1 1)
          else
            v0 = append1(v0 mod(xquotient(s expt(2 jj)) 2))
            v1 = append1(v1 mod(xquotient(s expt(2 jj)) 2))
            jj++))
        seq  = append(seq list(v0 v1 v0))
        arcs = append(arcs list(list(k+1 i "rise" v0) list(k+2 i "fall" v0)))
        k = k + 3))
    stop = length(seq) * T

    stim = strcat(dir "/stimulus_delay.scs")
    p = outfile(stim "w")
    fprintf(p "// autosim delay bench for %s/%s: every input arc x every side-input combination\n" lib cell)
    fprintf(p "%s" autosimInvSubckt)
    autosimSupplies(p sup gnd)
    fprintf(p "V_AUX (vaux 0) vsource dc=VDD type=dc\n")
    for(j 0 n-1
      nm = nth(j ins)
      prev = nth(j car(seq))
      pts = list(sprintf(nil "0 %g" prev*vdd))
      k = 0
      foreach(vec seq
        cur = nth(j vec)
        when(cur != prev
          pts = append1(pts sprintf(nil "%.6e %g %.6e %g" k*T prev*vdd k*T+tr cur*vdd))
          prev = cur)
        k++)
      fprintf(p "V_%s_s (%s_s 0) vsource type=pwl wave=[ %s ]\n" nm nm buildString(pts " \\\n    "))
      fprintf(p "XD1_%s (%s_s %s_m vaux 0) as_inv\nXD2_%s (%s_m %s vaux 0) as_inv\n" nm nm nm nm nm nm))
    foreach(o outs
      fprintf(p "XL_%s (%s %s_ld vaux 0) as_inv\nC_%s (%s 0) capacitor c=%g\n" o o o o o cload))
    close(p)

    autosimSetup(lib cell strcat(dir "/sim_delay") stim vdd corner temp stop)
    run()
    unless(selectResult('tran) error("autosim: delay run failed -- see %s/sim_delay/psf/spectre.out" dir))

    foreach(a arcs
      tk = car(a) * T   te = tk + T
      i0 = cadr(a)  vec = cadddr(a)
      sideTxt = autosimSideTxt(ins i0 vec)
      tin = autosimCross(v(autosimNet(nth(i0 ins))) tk te vdd/2)
      foreach(o outs
        w  = v(autosimNet(o))
        b0 = value(w tk) > vdd/2
        b1 = value(w tk + 0.9*T) > vdd/2
        when(tin && b0 != b1
          tout = autosimCross(w tk te vdd/2)
          when(tout
            rows = append1(rows list(nth(i0 ins) caddr(a) sideTxt o if(b1 "rise" "fall") tout - tin))))))

    printf("\nDelay  (inputs via 2 x INV 390n/260n, load INV + %gfF, VDD=%g, %s, %gC)\n"
           cload*1e15 vdd corner temp)
    printf("%-6s %-5s %-16s %-6s %-5s %9s\n" "input" "edge" "side inputs" "output" "edge" "tpd(ps)")
    foreach(r rows
      printf("%-6s %-5s %-16s %-6s %-5s %9.1f\n" nth(0 r) nth(1 r) nth(2 r) nth(3 r) nth(4 r) nth(5 r)*1e12))
    foreach(o outs
      lh = mapcar(lambda((r) nth(5 r)) setof(r rows nth(3 r) == o && nth(4 r) == "rise"))
      hl = mapcar(lambda((r) nth(5 r)) setof(r rows nth(3 r) == o && nth(4 r) == "fall"))
      all = append(lh hl)
      when(all
        printf("%s: worst tpLH %s ps | worst tpHL %s ps | mean tpd %.1f ps | worst %s ps  (%d arcs)\n"
               o autosimFmtMax(lh) autosimFmtMax(hl) autosimSum(all)/length(all)*1e12
               autosimFmtMax(all) length(all))))

    csv = outfile(strcat(dir "/delay.csv") "w")
    fprintf(csv "cell,input,edge,side,output,out_edge,tpd_ps,vdd,corner,temp\n")
    foreach(r rows
      fprintf(csv "%s,%s,%s,%s,%s,%s,%.3f,%g,%s,%g\n" cell nth(0 r) nth(1 r) nth(2 r) nth(3 r) nth(4 r)
              nth(5 r)*1e12 vdd corner temp))
    close(csv)
    printf("delay table: %s/delay.csv\n" dir)
    autosimDelaySummary(cell lib outs rows strcat(dir "/delay_summary.txt") vdd corner temp cload)
    rows))

;; ------------------------------------------------------------------ delay summary file
procedure(autosimWorstRow(rs)          ; row with the largest delay
  let((best) foreach(r rs when(!best || nth(5 r) > nth(5 best) best = r)) best))
procedure(autosimBestRow(rs)           ; row with the smallest delay
  let((best) foreach(r rs when(!best || nth(5 r) < nth(5 best) best = r)) best))
procedure(autosimArcTxt(r)
  if(r sprintf(nil "%7.1f ps  (%s %s, %s -> %s %s)" nth(5 r)*1e12 nth(0 r) nth(1 r) nth(2 r) nth(3 r) nth(4 r)) "      -"))
procedure(autosimMean(rs)
  if(rs sprintf(nil "%7.1f ps" autosimSum(mapcar(lambda((r) nth(5 r)) rs))/length(rs)*1e12) "      -"))

procedure(autosimDelaySummary(cell lib outs rows file vdd corner temp cload)
  let((p lh hl all)
    p = outfile(file "w")
    fprintf(p "Delay summary: %s/%s\n" lib cell)
    fprintf(p "Conditions: VDD = %g V, corner %s, %g C, inputs via 2 x INV (390n/260n), load INV + %g fF\n"
            vdd corner temp cload*1e15)
    fprintf(p "tpLH = output rising, tpHL = output falling, tpd = 50%% input -> 50%% output\n")
    foreach(o outs
      lh  = setof(r rows nth(3 r) == o && nth(4 r) == "rise")
      hl  = setof(r rows nth(3 r) == o && nth(4 r) == "fall")
      all = setof(r rows nth(3 r) == o)
      fprintf(p "\n==== output %s  (%d arcs) ====\n" o length(all))
      fprintf(p "worst tpLH : %s\n" autosimArcTxt(autosimWorstRow(lh)))
      fprintf(p "worst tpHL : %s\n" autosimArcTxt(autosimWorstRow(hl)))
      fprintf(p "worst tpd  : %s\n" autosimArcTxt(autosimWorstRow(all)))
      fprintf(p "best tpd   : %s\n" autosimArcTxt(autosimBestRow(all)))
      fprintf(p "mean tpLH  : %s\n" autosimMean(lh))
      fprintf(p "mean tpHL  : %s\n" autosimMean(hl))
      fprintf(p "mean tpd   : %s\n" autosimMean(all)))
    fprintf(p "\n==== every arc ====\n%-6s %-5s %-16s %-6s %-5s %9s\n" "input" "edge" "side inputs" "output" "edge" "tpd(ps)")
    foreach(r rows
      fprintf(p "%-6s %-5s %-16s %-6s %-5s %9.1f\n" nth(0 r) nth(1 r) nth(2 r) nth(3 r) nth(4 r) nth(5 r)*1e12))
    close(p)
    printf("delay summary: %s\n" file)
    t))

;; ------------------------------------------------------------------ autoro
procedure(autoroSense(tbl i o sideBits)      ; -> list(sideBits inverting?) or nil
  let((e0 e1)
    foreach(e tbl
      when(autosimDrop(car(e) i) == sideBits
        if(nth(i car(e)) == 0 e0 = e e1 = e)))
    when(e0 && e1 && nth(o cadr(e0)) != nth(o cadr(e1))
      list(sideBits nth(o cadr(e1)) == 0))))

procedure(autoroAuto(tbl i o)
  let((r)
    foreach(e tbl
      when(!r && nth(i car(e)) == 0
        r = autoroSense(tbl i o autosimDrop(car(e) i))))
    r))

;; netlist the cell and wrap its top level into "subckt DUT <pins>"
procedure(autoroNetlistDUT(lib cell pins outFile)
  let((nd lines hdr h p i)
    simulator('spectre)
    design(lib cell "schematic")
    modelFile(list(autosimModel "tt"))
    createNetlist(?recreateAll t ?display nil)
    nd = asiGetNetlistDir(asiGetCurrentSession())
    lines = autosimReadLines(strcat(nd "/netlist"))
    hdr = strcat("// Cell name: " cell "\n")
    i = 0
    foreach(l lines when(l == hdr h = i) i++)
    unless(h error("autoro: top cell header not found in %s/netlist" nd))
    p = outfile(outFile "w")
    i = 0
    foreach(l lines
      fprintf(p "%s" l)
      when(i == h + 1 fprintf(p "subckt DUT %s\n" buildString(pins " ")))
      i++)
    fprintf(p "ends DUT\n")
    close(p)
    t))

procedure(autoroSig(nm)
  car(errset(getData(nm) nil)) || car(errset(getData(strcat("/" nm)) nil)))

;; ------------------------------------------------------------------ autoro: rings
autoroTools = strcat(autosimRoot "/scripts/autoro_tools.py")
autoroJobs  = 4      ; spectre runs in parallel

;; every side-input combination (bits of the other inputs) for which output o follows input i
procedure(autoroAllSides(tbl i o)
  let((r s)
    foreach(e tbl
      when(nth(i car(e)) == 0
        s = autoroSense(tbl i o autosimDrop(car(e) i))
        when(s && !member(car(s) mapcar('car r)) r = append1(r s))))
    r))

procedure(autoroBits(sb) strcat("s" buildString(mapcar(lambda((b) sprintf(nil "%d" b)) sb) "")))

;; write one ring netlist: NAND2 enable + N x DUT (from dutFile), path input i, output o, side bits sb
procedure(autoroWriteRing(ro dutFile ins outs sup gnd i o sb N vdd corner temp tstop)
  let((pins others p mid conn)
    pins   = append(append(ins outs) list(sup || "VDD" gnd || "VSS"))
    others = autosimDrop(ins i)
    mid = N / 2
    p = outfile(ro "w")
    fprintf(p "// autoro ring: NAND2 enable + %d x DUT (%s), path %s -> %s, side %L\n"
            N dutFile nth(i ins) nth(o outs) sb)
    fprintf(p "simulator lang=spectre\nglobal 0 VDD! VSS! vdd! gnd!\n")
    fprintf(p "include \"%s\" section=%s\n" autosimModel corner)
    fprintf(p "parameters VDD=%g\n" vdd)
    fprintf(p "include \"%s\"\n" dutFile)
    fprintf(p "%s" autosimNandSubckt)
    fprintf(p "V_DUT (vdd_dut 0) vsource dc=VDD type=dc\n")
    fprintf(p "V_DUTG (VDD! 0) vsource dc=VDD type=dc\nV_DUTg (vdd! 0) vsource dc=VDD type=dc\n")
    fprintf(p "V_GSS (VSS! 0) vsource dc=0 type=dc\nV_Ggnd (gnd! 0) vsource dc=0 type=dc\n")
    fprintf(p "V_AUX (vaux 0) vsource dc=VDD type=dc\n")
    fprintf(p "V_EN (en 0) vsource type=pwl wave=[0 0 100p 0 120p %g]\n" vdd)
    fprintf(p "XEN (en n%d n0 vaux 0) as_nand2\n" N)
    for(k 1 N
      conn = mapcar(
        lambda((nm)
          cond(
            (nm == nth(i ins)  sprintf(nil "n%d" k-1))
            (nm == nth(o outs) sprintf(nil "n%d" k))
            (member(nm ins) if(nth(autosimIndex(nm others) sb) == 1 "vdd_dut" "0"))
            (member(nm outs) sprintf(nil "x%d_%s" k nm))
            (nm == (sup || "VDD") "vdd_dut")
            (t "0")))
        pins)
      fprintf(p "X%d (%s) DUT\n" k buildString(conn " ")))
    fprintf(p "opts options temp=%g tnom=27 reltol=1e-4 save=selected\n" temp)
    fprintf(p "tran tran stop=%g errpreset=moderate\n" tstop)
    fprintf(p "save n0 n%d V_DUT:p V_DUTG:p V_DUTg:p\n" mid)
    close(p)
    t))

;; result.txt of one run -> list(f P periods) or nil
procedure(autoroReadResult(dir)
  let((p line f)
    p = infile(strcat(dir "/result.txt"))
    when(p
      gets(line p)  close(p)
      f = parseString(line)
      when(length(f) == 3
        list(atof(car(f)) atof(cadr(f)) atoi(caddr(f)))))))

procedure(autoroPct(ratio)   ; 1.123 -> "+12.3%"
  let((x) x = (ratio - 1.0) * 100.0
    sprintf(nil "%s%.1f%%" if(x >= 0 "+" "") x)))

procedure(autoroLog(port fmt @rest args)      ; print to CIW and to the summary file
  apply('printf cons(fmt args))
  apply('fprintf cons(port cons(fmt args))))

procedure(autoroMean(lst) if(lst autosimSum(lst) / length(lst) 0.0))

procedure(autoroAsList(x) if(listp(x) x list(x)))

procedure(autoroLine(txt csv tag cell N vdd corner temp lst)      ; one average line (CIW + summary + csv)
  autoroLog(txt "%-14s %8s %8s %8s %8s %6d\n" tag
            autoroPct(1+autoroMean(nth(0 lst))/100) autoroPct(1+autoroMean(nth(1 lst))/100)
            autoroPct(1+autoroMean(nth(2 lst))/100) autoroPct(1+autoroMean(nth(3 lst))/100) length(nth(0 lst)))
  fprintf(csv "mean,%s,%s,,,%d,%g,%s,%g,,,,,,,%.2f,%.2f,%.2f,%.2f\n" cell tag N vdd corner temp
          autoroMean(nth(0 lst)) autoroMean(nth(1 lst)) autoroMean(nth(2 lst)) autoroMean(nth(3 lst))))



autoroRefVt = "hvt"   ; Vth flavour forced on the stock reference cell (nil = leave as svt)
autoroTblCache = nil
autoroDutDone  = nil

procedure(autoroTable(lib cell vdd corner temp check)
  let((key hit tb)
    key = strcat(lib "/" cell)
    hit = assoc(key autoroTblCache)
    if(hit && !check then cadr(hit)
    else
      autosim(cell ?lib lib ?vdd vdd ?corner corner ?temp temp ?plotIt nil ?delay nil)
      tb = caddr(autosimLast)
      autoroTblCache = cons(list(key tb) setof(e autoroTblCache car(e) != key))
      tb)))

procedure(autoroNetlistDUTcached(lib cell pins dest)
  let((key store)
    key = strcat(lib "/" cell)
    store = sprintf(nil "%s/_dut/%s__%s.scs" autoroOutDir lib cell)
    unless(member(key autoroDutDone)
      system(sprintf(nil "mkdir -p %s/_dut" autoroOutDir))
      autoroNetlistDUT(lib cell pins store)
      when(lib == "gsclib045" && autoroRefVt
        system(sprintf(nil "sed -i 's/g45n1svt/g45n1%s/g; s/g45p1svt/g45p1%s/g' %s" autoroRefVt autoroRefVt store)))
      autoroDutDone = cons(key autoroDutDone))
    system(sprintf(nil "cp %s %s" store dest))
    t))
    
procedure(autoro(cell @key (lib "hpsc_cells") (ref nil) (refLib "gsclib045") (path nil) (out nil)
                 (refOut nil) (side nil) (N 50) (vdd 1.0) (corner "tt") (temp 25) (tstop 40e-9) (check t))
  let((pins ins outs sup gnd tbl oList roList paths rLib rCell rpins rtbl cdir dutRef jobs sides sb tag d
       jf res r rr f P E D fr Pr Er Dr csv txt kinds row allS perO multi oName roName sideSel)
    when(oddp(N) N = N + 1)
    vdd = float(vdd)  temp = float(temp)  tstop = float(tstop)
    pins = autosimPins(lib cell)
    ins = car(pins)  outs = cadr(pins)  sup = caddr(pins)  gnd = cadddr(pins)
    cdir = strcat(autoroOutDir "/" cell)
    system(sprintf(nil "rm -rf %s; mkdir -p %s" cdir cdir))     ; every autoro call starts clean (overwrite)

    ;; ---- truth tables -> which side values make each output follow each input
    tbl = autoroTable(lib cell vdd corner temp check)
    ;; outputs: ?out (one name or a list); default every output of the cell
    oList = if(out mapcar(lambda((nm) autosimIndex(nm outs)) autoroAsList(out))
                   let((l) for(k 0 length(outs)-1 l = append1(l k)) l))
    when(memq(nil oList) error("autoro: %s has no output %L (outputs %L)" cell out outs))
    multi = length(oList) > 1
    if(path then
      paths = list(autosimIndex(path ins))
      unless(car(paths) error("autoro: %s has no input %s" cell path))
    else
      for(i 0 length(ins)-1 paths = append1(paths i)))
    when(ref
      rpins = parseString(ref "/")
      if(cdr(rpins) then rLib = car(rpins) rCell = cadr(rpins) else rLib = refLib rCell = ref)
      rpins = autosimPins(rLib rCell)
      unless(length(car(rpins)) == length(ins)
        error("autoro: %s has %d inputs, %s has %d" cell length(ins) rCell length(car(rpins))))
      rtbl = autoroTable(rLib rCell vdd corner temp check)
      ;; reference outputs: ?refOut (name or list, same order as ?out); default: same position
      ;; in alphabetical order (HA Cout/Sout <-> ADDHX1 CO/S), or the only output
      roList = if(refOut mapcar(lambda((nm) autosimIndex(nm cadr(rpins))) autoroAsList(refOut))
                         mapcar(lambda((oi) if(length(cadr(rpins)) == 1 0
                                               if(length(cadr(rpins)) == length(outs) oi nil))) oList))
      unless(length(roList) == length(oList) && !memq(nil roList)
        error("autoro: cannot pair outputs %L of %s with %L of %s -- give ?out and ?refOut" outs cell
              cadr(rpins) rCell)))

    ;; ---- netlists: the cell as drawn and the reference cell
    autoroNetlistDUTcached(lib cell append(append(ins outs) list(sup || "VDD" gnd || "VSS")) strcat(cdir "/dut_cell.scs"))
    when(ref
      dutRef = strcat(cdir "/dut_ref.scs")
      autoroNetlistDUTcached(rLib rCell append(append(car(rpins) cadr(rpins))
                       list(caddr(rpins) || "VDD" cadddr(rpins) || "VSS")) dutRef))

    ;; ---- one ring per (output, path, side) for the cell + the same for the reference
    sideSel = lambda((i o) if(side then (autoroSense(tbl i o side) && list(autoroSense(tbl i o side)))
                                  else autoroAllSides(tbl i o)))
    for(n 0 length(oList)-1
      let((o ro)
        o = nth(n oList)  ro = ref && nth(n roList)
        foreach(i paths
          sides = funcall(sideSel i o)
          unless(sides printf("autoro: %s output %s does not follow input %s -- skipped\n" cell nth(o outs) nth(i ins)))
          foreach(s sides
            sb  = car(s)
            tag = sprintf(nil "%s%s_%s" if(multi strcat(nth(o outs) "/") "") nth(i ins) autoroBits(sb))
            d = sprintf(nil "%s/%s/%s" cdir cell tag)
            system(sprintf(nil "mkdir -p %s" d))
            autoroWriteRing(strcat(d "/ro.scs") strcat(cdir "/dut_cell.scs") ins outs sup gnd i o sb N vdd corner temp tstop)
            jobs = append1(jobs list("cell" i sb d o))
            when(ref
              if(autoroSense(rtbl i ro sb) then
                d = sprintf(nil "%s/ref_%s/%s" cdir rCell tag)
                system(sprintf(nil "mkdir -p %s" d))
                autoroWriteRing(strcat(d "/ro.scs") dutRef car(rpins) cadr(rpins) caddr(rpins) cadddr(rpins)
                                i ro sb N vdd corner temp tstop)
                jobs = append1(jobs list("ref" i sb d o))
              else
                printf("autoro: %s output %s does not follow %s with side %L -- no reference for this path\n"
                       rCell nth(ro cadr(rpins)) nth(i car(rpins)) sb)))))))

    ;; ---- run every ring in parallel, then measure
    jf = outfile(strcat(cdir "/jobs.txt") "w")
    foreach(j jobs fprintf(jf "%s\n" nth(3 j)))
    close(jf)
    printf("\nautoro: running %d rings (%d in parallel) ...\n" length(jobs) autoroJobs)
    system(sprintf(nil "cat %s/jobs.txt | xargs -P %d -I{} sh -c 'cd {} && spectre +escchars -format psfascii -raw psf +log spectre.log ro.scs > spectre.stdout 2>&1'"
                   cdir autoroJobs))
    system(sprintf(nil "%s %s measure %s/jobs.txt" autosimPython autoroTools cdir))
    foreach(j jobs res = cons(list(list(car(j) cadr(j) caddr(j) nth(4 j)) autoroReadResult(nth(3 j))) res))

    ;; ---- report: per output, per path/side; averages per output; final average over every path
    csv = outfile(strcat(cdir "/ro.csv") "w")
    fprintf(csv "role,cell,path,side,out,N,vdd,corner,temp,f_GHz,t_stage_ps,P_uW,E_cycle_fJ,EDP_fJps,periods,df_pct,dP_pct,dE_pct,dEDP_pct\n")
    txt = outfile(strcat(cdir "/ro_summary.txt") "w")
    autoroLog(txt "\nautoro %s/%s vs %s   N=%d, VDD=%g V, %s, %g C\n" lib cell if(ref rCell "(no reference)") N vdd corner temp)
    when(multi
      autoroLog(txt "%s has %d outputs: %s -- each output's timing paths are listed separately,\n"
                cell length(oList) buildString(mapcar(lambda((oi) nth(oi outs)) oList) ", "))
      autoroLog(txt "and the final result averages every timing path of every output (as the paper's Table III).\n"))
    autoroLog(txt "change = (cell / reference - 1): f + is faster; P, E, EDP - is better\n")
    kinds = if(ref list("ref" "cell") list("cell"))
    allS = list(nil nil nil nil)
    for(n 0 length(oList)-1
      let((o ro)
        o = nth(n oList)  ro = ref && nth(n roList)
        perO = list(nil nil nil nil)
        when(multi autoroLog(txt "\n######## output %s%s ########\n" nth(o outs)
                             if(ref sprintf(nil " (vs %s %s)" rCell nth(ro cadr(rpins))) "")))
        foreach(i paths
          foreach(s funcall(sideSel i o)
            sb = car(s)
            autoroLog(txt "\npath %s -> %s, side %s (%s)\n" nth(i ins) nth(o outs)
                      autosimSideTxt(ins i autosimInsert(sb i 0)) if(cadr(s) "inverting" "non-inverting"))
            autoroLog(txt "%-10s %8s %8s %9s %10s %12s %8s %8s %8s %8s\n" "" "f(GHz)" "P(uW)" "E(fJ)" "EDP(fJps)"
                      "t_stage(ps)" "df" "dP" "dE" "dEDP")
            rr = cadr(assoc(list("ref" i sb o) res))
            foreach(k kinds
              r = cadr(assoc(list(k i sb o) res))
              cond(
                (!r autoroLog(txt "%-10s  no oscillation / no result\n" if(k == "ref" rCell cell)))
                (t
                  f = car(r)  P = cadr(r)  E = P/f  D = P/(f*f)
                  row = sprintf(nil "%-10s %8.4f %8.2f %9.2f %10.0f %12.2f" if(k == "ref" rCell cell)
                                f*1e-9 P*1e6 E*1e15 D*1e27 1e12/(2.0*N*f))
                  if(rr && k != "ref" then
                    fr = car(rr)  Pr = cadr(rr)  Er = Pr/fr  Dr = Pr/(fr*fr)
                    autoroLog(txt "%s %8s %8s %8s %8s\n" row autoroPct(f/fr) autoroPct(P/Pr) autoroPct(E/Er) autoroPct(D/Dr))
                    foreach(acc list(perO allS)
                      rplaca(nthcdr(0 acc) cons((f/fr-1)*100 nth(0 acc)))
                      rplaca(nthcdr(1 acc) cons((P/Pr-1)*100 nth(1 acc)))
                      rplaca(nthcdr(2 acc) cons((E/Er-1)*100 nth(2 acc)))
                      rplaca(nthcdr(3 acc) cons((D/Dr-1)*100 nth(3 acc))))
                    fprintf(csv "cell,%s,%s,%s,%s,%d,%g,%s,%g,%.5g,%.5g,%.5g,%.5g,%.6g,%d,%.2f,%.2f,%.2f,%.2f\n"
                            cell nth(i ins) autoroBits(sb) nth(o outs) N vdd corner temp f*1e-9 1e12/(2.0*N*f)
                            P*1e6 E*1e15 D*1e27 caddr(r) (f/fr-1)*100 (P/Pr-1)*100 (E/Er-1)*100 (D/Dr-1)*100)
                  else
                    autoroLog(txt "%s\n" row)
                    fprintf(csv "%s,%s,%s,%s,%s,%d,%g,%s,%g,%.5g,%.5g,%.5g,%.5g,%.6g,%d,,,,\n"
                            k if(k == "ref" rCell cell) nth(i ins) autoroBits(sb)
                            if(k == "ref" nth(ro cadr(rpins)) nth(o outs))
                            N vdd corner temp f*1e-9 1e12/(2.0*N*f) P*1e6 E*1e15 D*1e27 caddr(r))))))))
        when(multi && car(perO)
          autoroLog(txt "\naverage, output %s only:\n%-14s %8s %8s %8s %8s %6s\n" nth(o outs) "" "df" "dP" "dE" "dEDP" "paths")
          autoroLine(txt csv sprintf(nil "%s %s" cell nth(o outs)) cell N vdd corner temp perO))))
    when(car(allS)
      autoroLog(txt "\n==== FINAL: average over all %d timing paths%s (what the paper reports) ====\n"
                length(car(allS)) if(multi sprintf(nil " of %d outputs" length(oList)) ""))
      autoroLog(txt "%-14s %8s %8s %8s %8s %6s\n" "cell" "df" "dP" "dE" "dEDP" "paths")
      autoroLine(txt csv cell cell N vdd corner temp allS))
    close(csv)  close(txt)
    printf("\nwritten: %s/ro.csv and %s/ro_summary.txt (overwritten on every autoro call)\n" cdir cdir)
    allS))
