v {xschem version=3.4.8RC file_version=1.2
}
G {}
K {}
V {}
S {}
E {}
C {sky130_fd_pr/nfet_01v8.sym} 300 0 0 0 {name=M1
W=5
L=1
nf=1
mult=1
ad="expr('int((@nf + 1)/2) * @W / @nf * 0.29')"
pd="expr('2*int((@nf + 1)/2) * (@W / @nf + 0.29)')"
as="expr('int((@nf + 2)/2) * @W / @nf * 0.29')"
ps="expr('2*int((@nf + 2)/2) * (@W / @nf + 0.29)')"
nrd="expr('0.29 / @W ')" nrs="expr('0.29 / @W ')"
sa=0 sb=0 sd=0
model=nfet_01v8
spiceprefix=X
}
C {lab_pin.sym} 280 0 0 0 {name=l1 sig_type=std_logic lab=gn}
C {lab_pin.sym} 320 -30 0 1 {name=l2 sig_type=std_logic lab=dn}
C {lab_pin.sym} 320 30 0 1 {name=l3 sig_type=std_logic lab=0}
C {lab_pin.sym} 320 0 0 1 {name=l4 sig_type=std_logic lab=0}
C {sky130_fd_pr/pfet_01v8.sym} 500 0 0 0 {name=M2
W=5
L=1
nf=1
mult=1
ad="expr('int((@nf + 1)/2) * @W / @nf * 0.29')"
pd="expr('2*int((@nf + 1)/2) * (@W / @nf + 0.29)')"
as="expr('int((@nf + 2)/2) * @W / @nf * 0.29')"
ps="expr('2*int((@nf + 2)/2) * (@W / @nf + 0.29)')"
nrd="expr('0.29 / @W ')" nrs="expr('0.29 / @W ')"
sa=0 sb=0 sd=0
model=pfet_01v8
spiceprefix=X
}
C {lab_pin.sym} 480 0 0 0 {name=l5 sig_type=std_logic lab=gp}
C {lab_pin.sym} 520 30 0 1 {name=l6 sig_type=std_logic lab=dp}
C {lab_pin.sym} 520 -30 0 1 {name=l7 sig_type=std_logic lab=vdd}
C {lab_pin.sym} 520 0 0 1 {name=l8 sig_type=std_logic lab=vdd}
C {vsource.sym} -300 0 0 0 {name=VDD value=1.8 savecurrent=false}
C {lab_pin.sym} -300 -30 0 0 {name=l9 sig_type=std_logic lab=vdd}
C {lab_pin.sym} -300 30 0 0 {name=l10 sig_type=std_logic lab=0}
C {vsource.sym} -200 0 0 0 {name=VGN value=0.9 savecurrent=false}
C {lab_pin.sym} -200 -30 0 0 {name=l11 sig_type=std_logic lab=gn}
C {lab_pin.sym} -200 30 0 0 {name=l12 sig_type=std_logic lab=0}
C {vsource.sym} -100 0 0 0 {name=VDN value=0.9 savecurrent=false}
C {lab_pin.sym} -100 -30 0 0 {name=l13 sig_type=std_logic lab=dn}
C {lab_pin.sym} -100 30 0 0 {name=l14 sig_type=std_logic lab=0}
C {vsource.sym} 0 0 0 0 {name=VGP value=0.6 savecurrent=false}
C {lab_pin.sym} 0 -30 0 0 {name=l15 sig_type=std_logic lab=gp}
C {lab_pin.sym} 0 30 0 0 {name=l16 sig_type=std_logic lab=0}
C {vsource.sym} 100 0 0 0 {name=VDP value=0.9 savecurrent=false}
C {lab_pin.sym} 100 -30 0 0 {name=l17 sig_type=std_logic lab=dp}
C {lab_pin.sym} 100 30 0 0 {name=l18 sig_type=std_logic lab=0}
