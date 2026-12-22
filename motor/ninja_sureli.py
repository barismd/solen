#!/usr/bin/env python3
"""ninja'yı süre sınırıyla çalıştırır. Süre dolarsa düzgünce durdurur ki sonraki tur kaldığı yerden sürsün.
Kullanım: ninja_sureli.py <bitiş epoch saniyesi> <komut...>
Çıkış: 0 bitti, 75 süre doldu, diğer: derleme hatası."""
import signal, subprocess, sys, time
bitis, komut = float(sys.argv[1]), sys.argv[2:]
p = subprocess.Popen(komut)
try:
    sys.exit(p.wait(timeout=max(1, bitis - time.time())))
except subprocess.TimeoutExpired:
    p.send_signal(signal.SIGINT)  # ninja yarım kalan çıktıları siler, günlüğünü yazar.
    try: p.wait(timeout=120)
    except subprocess.TimeoutExpired: p.kill(); p.wait()
    sys.exit(75)
