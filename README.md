# Solen

iPhone ve iPad için gerçek Chromium (Blink) motorunu kullanan, JIT istemeyen tarayıcı çalışması. Henüz erken aşamada; kurulabilir bir tarayıcı yok.

- `probe/`: cihazın bellek, adres alanı ve yardımcı süreç sınırlarını ölçen küçük deneme uygulaması.
- `motor/`: Chromium sürümü, derleme ayarları ve derleme turu betiği.
- `.github/workflows/motor.yml`: motoru GitHub'ın Mac'lerinde derleyen iş akışı (elle başlatılır).
