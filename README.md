# SSH Butang

App Android untuk jalankan arahan SSH dengan sekali tekan butang.

## Ciri
- Senarai server (password atau private key PEM)
- Butang arahan untuk setiap server (4 contoh ditambah automatik)
- Pengesahan sebelum jalankan arahan berisiko
- Output langsung (stdout + stderr) dan exit code, boleh salin
- Semua data disimpan dalam Android Keystore (flutter_secure_storage)
- Host key disimpan kali pertama; sambungan ditolak jika ia berubah (lindungi daripada MITM)

## Build

### Cara A: Codemagic (tanpa Flutter di PC)
1. Push folder ini ke repo GitHub baru (cth: `nurzaly/ssh-butang`).
2. Tambah repo itu dalam Codemagic, pilih workflow `android-apk`.
3. Codemagic akan jana folder `android/`, tambah kebenaran INTERNET dan build APK.

### Cara B: Di PC
```bash
flutter create --org my.nurzaly --project-name ssh_butang --platforms android .
rm -rf test
```
Tambah baris ini dalam `android/app/src/main/AndroidManifest.xml`, di atas `<application`:
```xml
<uses-permission android:name="android.permission.INTERNET"/>
```
Kemudian:
```bash
flutter pub get
flutter build apk --release
```

## Tip arahan
- `sudo` tidak boleh minta password secara interaktif. Untuk arahan tertentu sahaja, tetapkan NOPASSWD dalam sudoers:
  `deploy ALL=(ALL) NOPASSWD: /bin/systemctl restart nginx`
- Gabungkan beberapa langkah dengan `&&`:
  `cd /var/www/app && git pull && php artisan migrate --force && php artisan optimize`
- Untuk private key, guna user khas yang kebenarannya terhad, bukan root.
