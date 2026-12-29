"""Run from this project directory. Python 3, standard library only."""
import math as m
from pathlib import Path

def save(name, vals):
    vals += [0]*((1 << (len(vals)-1).bit_length())-len(vals)) # ROM padding
    assert all(-32768 <= x <= 32767 for x in vals)
    Path("rtl",name+".hex").write_text("".join("%04x\n"%(x & 65535) for x in vals),encoding="ascii")

for name,func in [("cos",m.cos),("negsin",lambda t:-m.sin(t))]:
    save(name,[round(16384*func(2*m.pi*n/100)) for n in range(100)])

# 50 kS/s, 5 kHz half-amplitude cutoff, Blackman window.
# Compensate the quadratic CIC passband droop with [-1,10,-1]/8.
h=[]
for n in range(-80,81):
    sinc=m.sin(0.2*m.pi*n)/(m.pi*n) if n else 0.2
    h.append(sinc*(0.42+0.5*m.cos(m.pi*n/80)+0.08*m.cos(m.pi*n/40)))
hp=[1.25*v-0.125*((h[k-1] if k else 0)+(h[k+1] if k<160 else 0)) for k,v in enumerate(h)]
gain=65536*256/250
b=[round(v*gain/sum(hp)) for v in hp]
b[80]+=round(gain)-sum(b)
save("lp",b)
