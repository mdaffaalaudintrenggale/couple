# Couple Locator

Aplikasi pelacak lokasi pasangan **berbasis persetujuan (mutual consent)** untuk Android dan iOS, dibangun dengan Flutter + Firebase (Authentication + Cloud Firestore). Antarmuka sepenuhnya berbahasa Indonesia.

Aplikasi ini sengaja **tidak** memiliki fitur stalkerware: tidak ada pelacakan tersembunyi, tidak ada penyalakan ulang paksa setelah pengguna menjeda, dan tidak ada alarm ketika target mematikan lokasi atau menolak berbagi.

## Prinsip

1. **Persetujuan eksplisit dua pihak.** Pairing hanya terjadi bila satu pihak membuat kode undangan dan pihak lain memasukkannya, masing-masing setelah mencentang pernyataan persetujuan.
2. **Saling berbagi (dua arah).** Setelah terhubung, keduanya bisa melihat lokasi dan riwayat perjalanan satu sama lain. Tidak ada mode "hanya mengintip".
3. **Transparan, tanpa penyembunyian.** Selama berbagi aktif, Android menampilkan notifikasi permanen di channel "Berbagi Lokasi" yang menyebut ke siapa lokasi dibagikan; iOS menampilkan indikator lokasi sistem.
4. **Jeda dari siapa pun.** Setiap pengguna dapat menjeda kapan saja. Pasangan hanya melihat status "sedang tidak membagikan lokasi" — bukan alarm. Tidak ada aturan atau kode yang menyalakan kembali berbagi secara paksa.
5. **Lanjut setelah reboot hanya bila sebelumnya aktif.** Jika berbagi dijeda, reboot tidak akan menyalakannya kembali.
6. **Bisa diakhiri sepihak.** Salah satu pihak dapat mengakhiri pasangan; akses lokasi dan riwayat kedua pihak langsung dicabut.

## Fitur

- **Tanpa daftar, tanpa layar konfigurasi.** Saat pertama dibuka, aplikasi membuat sesi perangkat otomatis (akun Firebase email/password acak yang disimpan lokal) lalu langsung membuka menu **Hubungkan Pasangan**; bila sudah punya pasangan, langsung ke peta. Tidak ada tombol keluar akun.
- Pairing lewat kode 6 karakter atau QR (dipindai dengan kamera bawaan HP), dengan layar persetujuan di kedua HP.
- Kode undangan berlaku **30 menit** sejak dibuat, atau sampai dipakai atau dibatalkan.
- Peta lokasi real-time (OpenStreetMap via `flutter_map`) untuk kedua anggota.
- Berbagi lokasi latar belakang:
  - **Android:** foreground service (`flutter_foreground_task`) dengan notifikasi permanen, pembaruan tiap 30 detik, tetap berjalan saat aplikasi di-swipe dari daftar terbaru, lanjut otomatis setelah reboot / pembaruan aplikasi hanya jika sebelumnya aktif, dan dipulihkan saat aplikasi dibuka kembali bila layanan sempat dimatikan sistem.
  - **iOS:** `Geolocator.getPositionStream` dengan `allowBackgroundLocationUpdates`, indikator lokasi sistem, dan heartbeat 60 detik saat diam.
- Riwayat perjalanan dua arah: peta rute + daftar titik hingga 200 titik terbaru per orang.
- Pengaturan: profil perangkat, status izin & layanan perangkat, tombol ke Pengaturan sistem, penjelasan prinsip, dan akhir pasangan.

## Prasyarat

- Flutter SDK **3.50+** (proyek ini dikembangkan dengan Flutter 3.50.3 / Dart 3.14).
- Node.js + Firebase CLI (`npm install -g firebase-tools`) hanya untuk mengelola Firebase.
- Untuk Android: Android SDK platform 36, Java 17+.
- Untuk iOS: macOS + Xcode (tidak bisa build iOS di Windows).

## Konfigurasi Firebase (sudah tertanam)

APK yang diunduh dari situs sudah membawa konfigurasi proyek Firebase **`couple-519016`** (nama tampilan "Couple", region Firestore Jakarta `asia-southeast2`). Pengguna akhir tidak perlu mengisi konfigurasi apa pun.

Yang sudah disiapkan di proyek tersebut:

- Aplikasi Android `id.couplelocator.couple_locator` dan iOS `id.couplelocator.coupleLocator` terdaftar di Firebase.
- **Authentication → Sign-in method → Email/Password** aktif; **Cloud Firestore** mode produksi aktif.
- Aturan keamanan dan indeks (`firebase deploy --only firestore:rules,firestore:indexes`) sudah di-deploy.
- `lib/firebase_options.dart` berisi opsi Android/iOS hasil `firebase apps:sdkconfig`. `StartupGate` dan task latar belakang memanggil `Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform)`, jadi tidak memerlukan `google-services.json` atau `GoogleService-Info.plist` native.

Untuk memakai proyek Firebase lain (mis. milikmu sendiri): buat proyek, daftarkan aplikasi Android/iOS, aktifkan Email/Password + Firestore, salin nilai `firebase apps:sdkconfig` ke `lib/firebase_options.dart`, ubah `default` di `.firebaserc`, lalu deploy aturan:

```bash
firebase login
firebase deploy --only firestore:rules,firestore:indexes
```

Menjalankan aplikasi dari source:

```bash
flutter pub get
flutter run
```

> `minSdk` tetap 24 (default Flutter) — semua plugin yang dipakai mendukungnya.

## Keandalan berbagi lokasi (layar mati, cache dibersihkan, reboot)

Semua perbaikan di bawah ini tetap konsensual: layanan hanya hidup selama sakelar berbagi menyala, dan tidak ada jalur kode yang menyalakan ulang berbagi yang sudah dijeda pengguna.

**Android (foreground service):**

- **Tidak ikut berhenti saat aplikasi di-swipe.** `stopWithTask: false` di `lib/main.dart` dan `android:stopWithTask="false"` pada `<service>` di `AndroidManifest.xml` membuat layanan tetap jalan saat aplikasi digeser dari daftar aplikasi terbaru.
- **Dipulihkan sistem bila proses dimatikan.** `allowAutoRestart: true` membuat `flutter_foreground_task` menjadwalkan ulang layanan bila proses dimatikan sistem atau vendor. `autoRunOnBoot` dan `autoRunOnMyPackageReplaced` hanya melanjutkan layanan yang sebelumnya memang berjalan (`stopService()` saat jeda menandai layanan berhenti dengan benar).
- **Konfigurasi tahan hapus cache.** Data task (`cl_uid`, `cl_couple_id`, `cl_name`, `cl_partner_name`) disimpan lewat `SharedPreferences` plugin dan tidak tersentuh tombol "Hapus cache". Bila konfigurasi benar-benar hilang (mis. "Hapus data"), task mendeteksinya pada tick berikutnya lalu menghentikan dirinya sendiri dan membersihkan sisa data (`_shutdown`).
- **Tidak yatim setelah sesi berakhir atau pasangan berakhir.** Task menghitung kegagalan sesi (`_authMisses`); setelah dua tick tanpa sesi yang cocok, notifikasi berubah menjadi "Sesi berakhir — buka aplikasi untuk menyambung ulang" lalu layanan berhenti. Galat Firestore `permission-denied` / `unauthenticated` / `unauthorized` juga menghentikan layanan.
- **GPS mati atau izin dicabut sementara.** Layanan tetap hidup dan mencoba lagi tiap 30 detik; judul notifikasi permanen berubah menjadi "Berbagi lokasi tertunda" dengan alasannya. Tidak ada alarm yang dikirim ke pasangan. Bila posisi gagal diambil, task memakai posisi terakhir yang umurnya kurang dari 5 menit.
- **Pemulihan saat aplikasi dibuka kembali.** `MainScreen` memanggil `LocationSharingController.healOnResume()` setiap kali aplikasi kembali ke depan. Bila layanan mati karena pembersih cache atau optimasi vendor, `_userWantsSharing` masih `true`, dan semua izin lengkap (GPS, lokasi "Sepanjang waktu", notifikasi), layanan dinyalakan lagi tanpa dialog. Bila izin sudah dicabut, status berbagi ditandai berhenti agar yang dilihat pasangan akurat. Bila pengguna sendiri yang menjeda, `_userWantsSharing` bernilai `false` dan layanan tidak pernah dinyalakan ulang.
- **Optimasi baterai.** Setelah berbagi dimulai, aplikasi meminta pengecualian optimasi baterai. Selama berbagi aktif dan pengecualian belum diberikan, layar utama menampilkan kotak info dengan tombol "Izinkan". Status pengecualian diperiksa ulang setiap aplikasi kembali ke depan.

**Yang bisa dan tidak bisa diatasi aplikasi:**

| Kejadian | Akibat pada berbagi |
| --- | --- |
| Layar mati / aplikasi di latar belakang | Tetap jalan: wake lock + foreground service |
| Aplikasi di-swipe dari daftar terbaru | Tetap jalan (`stopWithTask: false`) |
| Hapus cache di Pengaturan | Konfigurasi task tidak hilang; layanan tetap jalan atau dipulihkan saat aplikasi dibuka |
| HP dinyalakan ulang | Layanan mulai lagi hanya bila sebelumnya aktif |
| Hapus data aplikasi / pasang ulang | Konfigurasi, sesi perangkat, dan pasangan hilang; layanan berhenti sendiri; pengguna mendapat sesi baru lalu menyambungkan ulang pasangan dengan kode baru |
| "Force stop" dari Pengaturan Android | Sistem memblokir layanan sampai pengguna membuka aplikasi lagi; berbagi dipulihkan saat dibuka bila sebelumnya aktif |
| Pembatasan vendor (MIUI, ColorOS, Funtouch, One UI, EMUI) | Perlu izin autostart / tanpa batas baterai untuk merek tersebut |

**iOS:** saat aplikasi ditutup paksa dengan swipe, iOS menghentikan pembaruan lokasi (aturan platform, tidak bisa dilewati aplikasi). Saat dibuka lagi, berbagi dilanjutkan otomatis hanya bila `users/{uid}.sharing == true` dan izin "Selalu" masih aktif.

## Build rilis untuk diunduh

APK di situs unduhan adalah **`couple-locator-1.1.0.apk`** (versi 1.1.0+2, build `release`, 57.864.778 byte = 55,2 MB). Berkas ini **sudah membawa konfigurasi Firebase proyek `couple-519016`**, jadi langsung berjalan saat dibuka: tanpa daftar akun, tanpa layar konfigurasi, dan langsung masuk ke menu Hubungkan Pasangan.

Salinan lokalnya ada di `website/unduh/` (diabaikan Git). Di Vercel tombol unduh diarahkan ke aset GitHub Release `v1.1.0` lewat `vercel.json`.

Langkah build dan terbit:

1. Pastikan proyek Firebase siap: Email/Password aktif, Firestore aktif, dan aturan sudah di-deploy (`firebase deploy --only firestore:rules,firestore:indexes`).
2. Build rilis:

   ```bash
   flutter build apk --release
   ```

   Hasil: `build/app/outputs/flutter-apk/app-release.apk`. Build `release` saat ini ditandatangani debug keystore dari template Flutter (lihat Batasan).
3. Hitung ukuran dan SHA-256:

   ```powershell
   (Get-Item build\app\outputs\flutter-apk\app-release.apk).Length
   Get-FileHash build\app\outputs\flutter-apk\app-release.apk -Algorithm SHA256
   ```
4. Terbitkan APK dan perbarui `website/index.html`:
   - salin APK ke `website/unduh/` (untuk hosting lokal/Firebase Hosting) dan unggah sebagai aset GitHub Release baru (untuk Vercel);
   - arahkan sumber dan tujuan `redirects` di `vercel.json` ke nama berkas dan aset rilis baru, misalnya `https://github.com/mdaffaalaudintrenggale/couple/releases/download/<tag>/<nama-berkas>.apk`;
   - perbarui nama berkas di kartu rincian (`.apk__file`), keempat tautan relatif `unduh/...` (navigasi, hero, tombol bagian Unduh), serta kartu rincian APK: Versi, Ukuran, Minimum, Dibangun, SHA-256;
   - perbarui `website/index.html` bagian `.hero__meta` dan footer.

## Izin perangkat

| Platform | Izin | Kapan diminta | Catatan |
| --- | --- | --- | --- |
| Android | Lokasi saat digunakan (`ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`) | Dialog saat pertama kali menyalakan sakelar berbagi | Pilih "Saat aplikasi digunakan" |
| Android | Lokasi sepanjang waktu (`ACCESS_BACKGROUND_LOCATION`) | **Tidak** lewat dialog; aplikasi mengarahkan ke Pengaturan aplikasi → Izin → Lokasi → "Izinkan sepanjang waktu" | Wajib agar berbagi jalan saat layar terkunci |
| Android | Notifikasi (`POST_NOTIFICATIONS`, Android 13+) | Dialog saat pertama kali menyalakan berbagi | Wajib; tanpa notifikasi permanen berbagi tidak dimulai |
| Android | Optimasi baterai (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`) | Dialog opsional setelah berbagi aktif / tombol di Pengaturan | Sangat disarankan agar layanan tidak dimatikan sistem |
| Android | `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `RECEIVE_BOOT_COMPLETED`, `WAKE_LOCK` | Otomatis (manifest) | — |
| iOS | Lokasi "Saat Menggunakan Aplikasi" | Dialog saat pertama kali menyalakan berbagi | — |
| iOS | Lokasi **"Selalu"** + **Akurasi Tepat** | Diarahkan ke Pengaturan → Privasi & Keamanan → Lokasi → Couple Locator → Selalu | Wajib agar berbagi jalan di latar belakang |

Detail perilaku:

- **Android** — setelah berbagi aktif, aplikasi menawarkan pengecualian optimasi baterai. Jika ditolak, tombol "Izinkan latar belakang" tersedia di Pengaturan.
- **iOS** — `Info.plist` sudah memuat `NSLocationWhenInUseUsageDescription`, `NSLocationAlwaysAndWhenInUseUsageDescription`, dan `UIBackgroundModes: location`.
- Jika pengguna menutup paksa aplikasi dari pemilih aplikasi di iOS (swipe ke atas), iOS menghentikan pembaruan lokasi sampai aplikasi dibuka kembali. Saat dibuka kembali, berbagi dilanjutkan otomatis **hanya jika** sebelumnya sedang aktif (`users/{uid}.sharing == true`) dan izin masih lengkap; jika tidak, status ditulis "tidak membagikan".

## Cara pakai

1. **Buka aplikasi** di kedua HP. Tidak ada daftar atau masuk: aplikasi membuat sesi perangkat otomatis (nama tampilan seperti "Pengguna V4HR") dan langsung membuka layar **Hubungkan Pasangan**.
2. **Pairing** — salah satu pihak membuka tab **Kode Saya**, mencentang persetujuan, lalu menekan **Buat kode undangan**. Kode 6 karakter dan QR muncul.
3. Pihak lain membuka tab **Masukkan Kode**, mengetik kode (atau memindai QR dengan kamera HP), menekan **Periksa kode**, memastikan nama pemilik kode benar, mencentang persetujuan, lalu menekan **Hubungkan dengan <nama>**.
4. Keduanya langsung masuk ke peta. Nyalakan sakelar **Berbagi lokasi** dan ikuti dialog persetujuan serta permintaan izin. Setelah aktif, pasanganmu melihat posisimu dan riwayat perjalananmu.
5. **Jeda:** matikan sakelar. Pasangan melihat "sedang tidak membagikan lokasi". Berbagi tetap berhenti sampai kamu menyalakannya lagi.
6. **Riwayat:** ikon riwayat di layar utama → dua tab (nama pasangan dan "Saya").
7. **Akhiri pasangan:** layar Pengaturan (ikon gerigi di layar utama). Tidak ada tombol keluar akun karena identitas memang melekat pada perangkat.

## Model data Firestore

| Path | Isi |
| --- | --- |
| `users/{uid}` | `name`, `email`, `coupleId`, `sharing`, `consentAt`, `pairCode`, `createdAt`, `updatedAt` |
| `pairCodes/{code}` | `uid`, `name`, `createdAt` — kode undangan sekali pakai |
| `couples/{cid}` | `members[2]`, `names{uid: name}`, `status` (`active` / `ended`), `createdBy`, `pairCode`, `createdAt`, `endedBy`, `endedAt` |
| `couples/{cid}/locations/{uid}` | `uid`, `name`, `sharing`, `sharingChangedAt`, `lat`, `lng`, `accuracy`, `updatedAt` |
| `couples/{cid}/history/{uid}/points/{pid}` | `uid`, `lat`, `lng`, `accuracy`, `ts` |

Catatan riwayat: titik dicatat paling cepat setiap 30 detik saat berpindah ≥25 meter, atau setiap 5 menit saat diam; titik pertama setelah berbagi dimulai selalu dicatat. Layar riwayat menampilkan hingga 200 titik terbaru per orang.

### Alur transaksi

- **Membuat kode:** batch tulis `pairCodes/{code}` + perbarui `users/{uid}` (`consentAt`, `pairCode`).
- **Join:** satu transaksi — baca kode, buat `couples/{cid}`, perbarui `users/{pemanggil}` (`coupleId`, `consentAt`, `pairCode: null`), perbarui `users/{pemilik kode}` (`coupleId`, `pairCode: null`), hapus kode.
- **Akhir pasangan:** satu transaksi — `couples/{cid}` → `status: ended` + `endedBy` + `endedAt`, dan `users/{pemanggil}` → `coupleId: null`, `sharing: false`. Perangkat pihak lain melihat `status: ended` lalu membersihkan profilnya sendiri (`clearMyCouple`) dan menghentikan layanan lokal.

## Aturan keamanan Firestore

`firestore.rules` memberlakukan:

- Profil hanya bisa dibaca/diubah pemiliknya; `list` ditolak; field identitas (`name`, `email`, `createdAt`) tidak bisa diubah; `updatedAt`, `consentAt`, `createdAt`, `ts`, `sharingChangedAt` wajib waktu server.
- `sharing: true` hanya boleh bila sudah punya pasangan.
- Dokumen `couples` hanya bisa dibuat lewat transaksi yang memakai kode undangan **segar (≤30 menit)**, ada, milik pihak lain, dan kedua akun (`createdBy` dan pemilik kode) ikut dikaitkan dalam transaksi yang sama (`getAfter`).
- `users/{pemilik kode}` hanya boleh dikaitkan oleh pihak lain dalam transaksi pasangan sah tersebut; pihak ketiga tidak bisa mengubah profil siapa pun.
- Lokasi & riwayat hanya bisa ditulis pemiliknya sendiri dan hanya selama pasangan aktif; hanya anggota pasangan aktif yang bisa membacanya.
- `couples` hanya bisa bertransisi `active → ended` oleh anggota, tanpa bisa dihidupkan lagi atau dihapus. Setelah `ended`, dokumen `couples/{cid}` masih bisa dibaca anggotanya (agar perangkat tahu harus berhenti) tetapi lokasi dan riwayat tidak bisa diakses lagi.
- Riwayat tidak bisa diubah/dihapus dari klien; tidak ada aturan yang memaksa `sharing` kembali `true`.

### Pengujian aturan di emulator

Aturan diuji terhadap Firestore Emulator memakai `@firebase/rules-unit-testing`. Skrip ujinya ada di folder [`rules-test/`](rules-test) (`rules_test.mjs`, 41 skenario):

- Cakupan: validasi profil & persetujuan, kode undangan (buat, ganti, batalkan, pakai sendiri, kedaluwarsa 31 menit vs segar 29 menit), join sah, kode terpakai/tidak ada, pasangan "yatim" (tanpa mengaitkan salah satu akun), persetujuan lama saat join, pihak ketiga, pengguna yang sudah berpasangan, tulis/baca lokasi, validasi koordinat, jeda, riwayat, dan pengakhiran pasangan.
- Hasil: **41 lulus, 0 gagal** (firebase-tools 14.27.0, Firestore Emulator 1.19.8, Node 26).

## Hasil verifikasi

- `flutter analyze` → **No issues found!**
- `flutter test` → **21 test lulus** (`test/utils_test.dart`, `test/models_test.dart`).
- Uji aturan Firestore di emulator (`rules-test/`) → **41 skenario lulus, 0 gagal**.
- `flutter build apk --release` → **berhasil** (28 Des 2026 07.58 WIB, `build/app/outputs/flutter-apk/app-release.apk`, 57.864.778 byte = 55,2 MB, SHA-256 `07234e97ba0b223a5baf7edeebf6129a1a8efda09855108789314667a9fbf2b8`). Salinannya ada di `website/unduh/couple-locator-1.1.0.apk` dan diunggah sebagai aset GitHub Release `v1.1.0`.
- **Uji APK di emulator Android** (`mc`, 1080x2400): APK dipasang, dibuka, dan **langsung menampilkan layar "Hubungkan Pasangan"** tanpa layar login atau konfigurasi. Aplikasi otomatis membuat akun perangkat di Firebase Auth (proyek `couple-519016`) dan dokumen `users/{uid}` di Firestore. Mencentang persetujuan lalu menekan **Buat kode undangan** menghasilkan kode 6 karakter (QR tampil), dokumen `pairCodes/{code}` tertulis, dan **Batalkan** menghapus kode tersebut. Akun serta dokumen uji sudah dibersihkan setelah pengujian.
- **Uji REST Firebase:** `accounts:signUp` Email/Password dengan API key Android berhasil (token diterbitkan), lalu akun uji dihapus.
- Situs unduhan: `sloplint` (mode editorial, termasuk render Chromium) → **0 FAIL, 0 REFLEX, 0 WARN**; tangkapan layar 1280x800, 1440x900, 1920x1080, halaman penuh 1440, dan 375 px tersimpan di `website/.hallmark/shots/`.

> Unit/widget test tidak memanggil plugin platform (Firebase, GPS, layanan latar belakang) sehingga bisa dijalankan di Windows tanpa emulator perangkat.

### Yang belum diverifikasi di sini

- **Pairing lintas dua perangkat nyata** (dua HP berbeda akun/perangkat): baru diuji dengan satu emulator sampai pembuatan kode; alur join dari perangkat kedua dan tampilan peta dua pengguna belum diuji langsung di perangkat.
- **Siklus hidup layanan latar belakang di HP fisik**: dialog izin lokasi "Sepanjang waktu", notifikasi permanen, lanjut setelah reboot, jeda/aktif kembali, optimasi baterai vendor, serta isolasi latar belakang OEM.
- **Seluruh alur iOS** (butuh macOS + Xcode). Konfigurasi iOS sudah ditanam di `lib/firebase_options.dart`, tetapi belum di-build atau diuji di perangkat Apple.

## Batasan yang perlu diketahui

- **iOS:** aplikasi yang ditutup paksa (swipe di app switcher) menghentikan pembaruan lokasi sampai dibuka lagi. iOS juga dapat menunda pembaruan lokasi di latar belakang sesuai kebijakan penghemat daya; heartbeat 60 detik membantu menjaga `updatedAt` selama proses hidup. Build & uji iOS memerlukan macOS + Xcode.
- **Android:** beberapa produsen (Xiaomi/MIUI, Oppo/ColorOS, Vivo, Samsung, Huawei, dsb.) menghentikan layanan latar belakang secara agresif. Pengecualian optimasi baterai + izin autostart (bila ada di merek tersebut) sangat disarankan. Saat HP reboot, layanan dijalankan ulang oleh plugin hanya jika sebelumnya aktif (dihentikan lewat `stopService()` saat dijeda, sehingga tidak dijalankan ulang).
- **Sesi perangkat otomatis:** identitas dibuat sekali per pemasangan dan disimpan lokal (email/password acak di Firebase Auth). Tidak ada tombol keluar/masuk. Bila data aplikasi dihapus, uninstal-lalu-pasang, atau ganti HP, perangkat mendapat identitas baru sehingga pasangan harus menyambung ulang dengan kode baru. Email/password acak itu tidak pernah ditampilkan dan tidak bisa dipulihkan.
- **Sesi di latar belakang (Android):** task latar belakang memulihkan sesi Firebase Auth dari penyimpanan native. Bila sesi benar-benar berakhir (mis. akun dihapus), notifikasi permanen berubah menjadi "Sesi berakhir — buka aplikasi untuk menyambung ulang" dan pembaruan lokasi berhenti.
- **GPS mati / izin dicabut saat berjalan:** notifikasi permanen memberi tahu statusnya ("GPS/lokasi HP mati…" / "Izin lokasi dicabut…"); tidak ada alarm yang dikirim ke pasangan.
- **Riwayat tanpa TTL:** titik riwayat tersimpan terus selama pasangan aktif. Kamu bisa menambahkan kebijakan TTL Firestore pada field `ts` (collection group `points`) atau tugas pembersihan berkala bila perlu.
- **Tile peta OpenStreetMap:** memakai server tile publik OSM (`tile.openstreetmap.org`) dengan atribusi "© OpenStreetMap contributors" di peta. Untuk penggunaan produksi berskala besar, patuhi [kebijakan penggunaan tile OSM](https://operations.osmfoundation.org/policies/tiles/) atau gunakan penyedia tile berbayar/self-hosted.
- **Kode undangan:** 6 karakter dari alfabet tanpa karakter mudah tertukar (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`), berlaku 30 menit, sekali pakai, dan hanya bisa dibuat oleh pemilik sesi perangkat yang sudah mencentang persetujuan.
- **Penandatanganan rilis Android:** `android/app/build.gradle.kts` masih memakai debug keystore untuk build `release` (default template Flutter). Ganti dengan keystore produksi sebelum dipublikasikan.
- **Firebase Spark:** paket gratis sudah cukup untuk pemakaian pribadi; pantau kuota harian Firestore. Proyek `couple-519016` bergantung pada provider **Email/Password** yang tetap aktif; bila dinonaktifkan di console, pembuatan sesi perangkat baru akan gagal.
- **Tanpa nama kustom:** nama tampilan otomatis berbentuk "Pengguna XXXX" (empat karakter dari UID). Nama ini yang dilihat pasangan di peta dan riwayat.
- **Notifikasi pengakhiran pasangan:** pihak yang menekan "Akhiri pasangan" langsung kembali ke layar pairing tanpa banner; pasangannya melihat layar pairing dengan pemberitahuan "Pasangan telah mengakhiri berbagi lokasi.".

## Situs unduhan (`website/`)

Halaman satu layar (`website/index.html`) untuk mengunduh APK, dibangun dengan HTML + CSS statis tanpa build tool. Tema visualnya Riso: dua drum tinta (biru untuk semua teks, pink untuk isian, satu kata "dua" di judul sengaja tercetak sedikit bergeser), mengikuti skill desain Hallmark.

- `index.html` — seluruh halaman dan metadata APK.
- `tokens.css`, `base.css`, `styles.css` — token warna/ukuran, aturan dasar, dan tata letak; garis stamp tema Hallmark ada di baris pertama `styles.css`.
- `assets/icon.svg` — favicon dua drum.
- `unduh/` — salinan lokal APK (diabaikan Git; tidak ikut ke Vercel).
- `.hallmark/` — tangkapan layar hasil render dan log build (diabaikan Git dan hosting).

Menjalankan lokal:

```bash
cd website
python -m http.server 8000
# buka http://localhost:8000
```

### Vercel

Repo terhubung ke Vercel dan `vercel.json` di akar repo mengatur hosting tanpa perlu mengubah Root Directory di dashboard:

- `outputDirectory` menunjuk ke `website`, sehingga `/` langsung membuka halaman unduhan (bukan 404) dan CSS, ikon, serta font termuat dari akar domain.
- `redirects` mengarahkan `/unduh/couple-locator-1.1.0.apk` ke aset GitHub Release `v1.1.0` (`https://github.com/mdaffaalaudintrenggale/couple/releases/download/v1.1.0/couple-locator-1.1.0.apk`). Berkas APK tidak ikut Git (diabaikan `.gitignore`), jadi aset rilis inilah yang diunduh pengunjung.

Setiap push ke `main` memicu deploy ulang otomatis. Jika deploy dilakukan manual:

```bash
npx vercel --prod
```

Untuk memperbarui APK di Vercel: buat GitHub Release dengan tag baru (atau ganti aset pada tag `v1.1.0`), lalu perbarui URL di `redirects` pada `vercel.json`, `website/index.html`, dan README ini.

### Firebase Hosting

Blok `hosting` di `firebase.json` menunjuk ke folder `website`, mengabaikan berkas tersembunyi, dan memberi header cache satu jam untuk `/unduh/**`. Karena `website/unduh/` berisi APK, hosting ini menyajikan unduhan langsung dari domain sendiri (redirect Vercel tidak berlaku di sini):

```bash
firebase deploy --only hosting
```

Proyek default sudah diatur ke `couple-519016` lewat `.firebaserc`.

Font (Cabinet Grotesk dari Fontshare, Literata dari Google Fonts) dimuat dari CDN; tanpa internet halaman tetap terbaca dengan font sistem.

## Struktur proyek

```
lib/
  main.dart                          Inisialisasi foreground task, locale, lalu runApp
  app.dart                           MaterialApp + lokalisasi + StartupGate (init Firebase, coba lagi)
  firebase_options.dart              Opsi Firebase proyek couple-519016 (Android & iOS)
  core/
    theme.dart                       Tema Material 3
    utils.dart                       Pembuat/normalisasi kode, format tanggal & jarak
  models/
    couple.dart                      Model pasangan
    member_location.dart             Model lokasi anggota
    pair_code.dart                   Info kode undangan
  services/
    auth_service.dart                Sesi perangkat otomatis + profil users/{uid}
    couple_service.dart              Pairing, kode undangan, akhir pasangan (transaksi)
    location_writer.dart             Tulis lokasi terbaru + titik riwayat
    location_background_task.dart    TaskHandler isolate foreground service (Android)
    location_sharing_controller.dart Pengendali sakelar berbagi Android/iOS
  screens/
    auth_gate.dart                   Sesi perangkat otomatis → HomeGate (tanpa layar login)
    home_gate.dart                   Belum punya pasangan → pairing; sudah aktif → layar utama
    pairing_screen.dart              Buat kode/QR, masukkan kode, persetujuan
    main_screen.dart                 Peta lokasi real-time + panel status
    history_screen.dart              Riwayat perjalanan (peta rute + daftar)
    settings_screen.dart             Profil perangkat, izin perangkat, prinsip, akhir pasangan
  widgets/app_widgets.dart           Komponen bersama
android/app/src/main/AndroidManifest.xml  Izin + service foreground bertipe location (stopWithTask=false)
ios/Runner/Info.plist                     Deskripsi izin lokasi + UIBackgroundModes
firestore.rules / firebase.json / firestore.indexes.json  Aturan & konfigurasi Firestore + Firebase Hosting (website/)
.firebaserc                          Proyek default Firebase: couple-519016
vercel.json                          Output directory website + redirect unduhan ke GitHub Release
test/                                Unit test Dart (utilitas & model)
rules-test/                          Uji aturan Firestore terhadap emulator (Node)
website/                             Situs unduhan statis (index.html, tokens.css, base.css, styles.css, assets/, unduh/)
```

## Pengujian

```bash
flutter analyze      # tanpa isu
flutter test         # 21 test
```

Uji aturan Firestore (butuh Node.js; Java diperlukan Firestore Emulator):

```bash
cd rules-test
npm install
npm test
```

`npm test` menjalankan perintah berikut dari root proyek, sehingga emulator memuat `firestore.rules` yang sama dengan yang di-deploy:

```bash
firebase emulators:exec --only firestore --project demo-couple-locator-rules "node rules-test/rules_test.mjs"
```

- Proyek `demo-…` adalah proyek demo lokal sehingga tidak menyentuh proyek Firebase sungguhan.
- Saat pertama dijalankan, emulator Firestore (~60 MB) diunduh otomatis. Port 8080 harus bebas.
- Semua skenario memakai ulang emulator yang sama; setiap skenario membersihkan data Firestore terlebih dahulu.
- Pengujian ini menguji **aturan**, bukan aplikasi di perangkat. Perilaku nyata di HP (izin, reboot, notifikasi, latar belakang) tetap perlu diuji manual di perangkat/emulator Android & iOS.
