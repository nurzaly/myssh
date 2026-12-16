# SSH Butang

App Android untuk jalankan arahan SSH dengan sekali tekan butang.

## Ciri
- Senarai server (password atau private key PEM)
- Butang arahan untuk setiap server (4 contoh ditambah automatik)
- Pengesahan sebelum jalankan arahan berisiko
- Output langsung (stdout + stderr) dan exit code, boleh salin
- Semua data disimpan dalam Android Keystore (flutter_secure_storage)
- Host key (SHA-256) disahkan oleh anda kali pertama; sambungan ditolak jika ia berubah (lindungi daripada MITM)
- Butang Henti untuk arahan yang lama (cth. `tail -f`); sambungan ditutup bila keluar dari skrin output
- Login password menyokong kaedah `password` dan `keyboard-interactive`

## Build

Perlu Flutter 3.47 atau lebih baru (UI guna pakej `material_ui`).

### Cara A: Codemagic (tanpa Flutter di PC)
1. Push folder ini ke repo GitHub baru (cth: `nurzaly/ssh-butang`).
2. Tambah repo itu dalam Codemagic, pilih workflow `android-apk`.
3. Codemagic akan jana folder `android/`, tambah kebenaran INTERNET, matikan auto-backup, jalankan ujian dan build APK.

### Cara B: Di PC
```bash
flutter create --org my.nurzaly --project-name ssh_butang --platforms android .
rm -f test/widget_test.dart
```
Dalam `android/app/src/main/AndroidManifest.xml`:
1. Tambah baris ini di atas `<application`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```
2. Tambah atribut `android:allowBackup="false"` pada tag `<application ...>`.
   Data app disulitkan dengan kunci Android Keystore yang tidak ikut backup,
   jadi data yang dipulihkan ke telefon lain tidak boleh dibaca.
Kemudian:
```bash
flutter pub get
flutter test
flutter build apk --release
```

## Tip arahan
- `sudo` tidak boleh minta password secara interaktif. Untuk arahan tertentu sahaja, tetapkan NOPASSWD dalam sudoers:
  `deploy ALL=(ALL) NOPASSWD: /bin/systemctl restart nginx`
- Gabungkan beberapa langkah dengan `&&`:
  `cd /var/www/app && git pull && php artisan migrate --force && php artisan optimize`
- Untuk private key, guna user khas yang kebenarannya terhad, bukan root.
