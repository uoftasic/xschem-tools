v {xschem version=3.4.8RC file_version=1.3}
G {}
K {}
V {}
S {}
F {}
E {}
C {inv.sym} 0 0 0 0 {name=x1 WN=\{wn\}}
C {lab_pin.sym} -40 0 0 0 {name=l1 sig_type=std_logic lab=in}
C {lab_pin.sym} 40 0 0 1 {name=l2 sig_type=std_logic lab=out}
C {lab_pin.sym} 0 -40 0 0 {name=l3 sig_type=std_logic lab=vdd}
C {lab_pin.sym} 0 40 0 0 {name=l4 sig_type=std_logic lab=0}
C {capa.sym} 100 30 0 0 {name=C1 m=1 value=20f footprint=1206 device="ceramic capacitor"}
C {lab_pin.sym} 100 0 0 0 {name=l9 sig_type=std_logic lab=out}
C {lab_pin.sym} 100 60 0 0 {name=l10 sig_type=std_logic lab=0}
C {vsource.sym} -300 0 0 0 {name=VDD value=1.8 savecurrent=false}
C {lab_pin.sym} -300 -30 0 0 {name=l5 sig_type=std_logic lab=vdd}
C {lab_pin.sym} -300 30 0 0 {name=l6 sig_type=std_logic lab=0}
C {xschem_tools/vpulse.sym} -200 0 0 0 {name=VIN v1=0 v2=1.8 td=1n tr=100p tf=100p pw=5n per=10n}
C {lab_pin.sym} -200 -30 0 0 {name=l7 sig_type=std_logic lab=in}
C {lab_pin.sym} -200 30 0 0 {name=l8 sig_type=std_logic lab=0}
C {code_shown.sym} -300 -200 0 0 {name=PARAMS only_toplevel=true value=".param wn=1"}
