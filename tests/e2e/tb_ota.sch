v {xschem version=3.4.8RC file_version=1.3}
G {}
K {}
V {}
S {}
F {}
E {}
C {ota5t.sym} 0 0 0 0 {name=x1}
C {lab_pin.sym} -150 -20 0 0 {name=l1 sig_type=std_logic lab=vinp}
C {lab_pin.sym} -150 0 0 0 {name=l2 sig_type=std_logic lab=vinn}
C {lab_pin.sym} -150 20 0 0 {name=l3 sig_type=std_logic lab=vbias}
C {lab_pin.sym} 150 -20 0 1 {name=l4 sig_type=std_logic lab=vout}
C {lab_pin.sym} 150 0 0 1 {name=l5 sig_type=std_logic lab=vdd}
C {lab_pin.sym} 150 20 0 1 {name=l6 sig_type=std_logic lab=0}
C {vsource.sym} -400 0 0 0 {name=VDD value=1.8 savecurrent=false}
C {lab_pin.sym} -400 -30 0 0 {name=l7 sig_type=std_logic lab=vdd}
C {lab_pin.sym} -400 30 0 0 {name=l8 sig_type=std_logic lab=0}
C {vsource.sym} -500 0 0 0 {name=VB value=0.8 savecurrent=false}
C {lab_pin.sym} -500 -30 0 0 {name=l9 sig_type=std_logic lab=vbias}
C {lab_pin.sym} -500 30 0 0 {name=l10 sig_type=std_logic lab=0}
C {vsource.sym} -600 0 0 0 {name=VP value="dc 0.9 ac 0.5 pulse(0.89 0.91 1u 1n 1n 5u 10u)" savecurrent=false}
C {lab_pin.sym} -600 -30 0 0 {name=l11 sig_type=std_logic lab=vinp}
C {lab_pin.sym} -600 30 0 0 {name=l12 sig_type=std_logic lab=0}
C {vsource.sym} -700 0 0 0 {name=VN value="dc 0.9 ac -0.5" savecurrent=false}
C {lab_pin.sym} -700 -30 0 0 {name=l13 sig_type=std_logic lab=vinn}
C {lab_pin.sym} -700 30 0 0 {name=l14 sig_type=std_logic lab=0}
C {capa.sym} 250 30 0 0 {name=CL m=1 value=1p footprint=1206 device="ceramic capacitor"}
C {lab_pin.sym} 250 0 0 0 {name=l15 sig_type=std_logic lab=vout}
C {lab_pin.sym} 250 60 0 0 {name=l16 sig_type=std_logic lab=0}
