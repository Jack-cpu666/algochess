import subprocess
cases=[('startpos',5,4865609),('fen r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1',4,4085603),('fen 8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1',5,674624),('fen r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1',4,422333)]
def run(s):return subprocess.check_output(['./ember'],input=s+'\n',text=True).strip()
for pos,d,n in cases:
 result=run(f'position {pos}\nperft {d}')
 print(result,n)
 assert int(result)==n
for pos,end in [('startpos moves f2f3 e7e5 g2g4 d8h4','mate'),('startpos moves '+'g1f3 g8f6 f3g1 f6g8 '*2,'draw'),('fen 7k/5Q2/6K1/8/8/8/8/8 b - - 0 1','stalemate')]:
 assert run('position '+pos+'\nstatus')==end
assert run('position startpos moves f2f3 e7e5 g2g4\ngo depth 2').endswith('bestmove d8h4')
print('Passed')
