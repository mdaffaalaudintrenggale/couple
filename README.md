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

- Daftar / masuk dengan email & password (Firebase Auth).
- Pairing lewat kode 6 karakter atau QR (dipindai dengan kamera bawaan HP), dengan layar persetujuan di kedua HP.
- Kode undangan berlaku **30 menit** sejak dibuat, atau sampai dipakai atau dibatalkan.
- Peta lokasi real-time (OpenStreetMap via `flutter_map`) untuk kedua anggota.
- Berbagi lokasi latar belakang:
  - **Android:** foreground service (`flutter_foreground_task`) dengan notifikasi permanen, pembaruan tiap 30 detik, tetap berjalan saat aplikasi di-swipe dari daftar terbaru, lanjut otomatis setelah reboot / pembaruan aplikasi hanya jika sebelumnya aktif, dan dipulihkan saat aplikasi dibuka kembali bila layanan sempat dimatikan sistem.
  - **iOS:** `Geolocator.getPositionStream` dengan `allowBackgroundLocationUpdates`, indikator lokasi sistem, dan heartbeat 60 detik saat diam.
- Riwayat perjalanan dua arah: peta rute + daftar titik hingga 200 titik terbaru per orang.
- Pengaturan: status izin & layanan perangkat, tombol ke Pengaturan sistem, penjelasan prinsip, keluar akun, dan akhir pasangan.

## Prasyarat

- Flutter SDK **3.50+** (proyek ini dikembangkan dengan Flutter 3.50.3 / Dart 3.14).
- Node.js + Firebase CLI (`npm install -g firebase-tools`) dan FlutterFire CLI (`dart pub global activate flutterfire_cli`).
- Proyek Firebase (paket gratis Spark sudah cukup) dengan **Authentication → Email/Password** dan **Cloud Firestore** diaktifkan.
- Untuk Android: Android SDK platform 36, Java 17+.
- Untuk iOS: macOS + Xcode (tidak bisa build iOS di Windows).

## Setup Firebase (wajib sebelum menjalankan)

Repositori ini **tidak** menyertakan kredensial proyek Firebase. Tanpa langkah ini aplikasi akan menampilkan layar instruksi "Konfigurasi Firebase belum lengkap".

1. Buat proyek di [Firebase Console](https://console.firebase.google.com/), lalu aktifkan:
   - **Build → Authentication → Sign-in method → Email/Password**.
   - **Build → Firestore Database** (mode produksi).
2. Di folder proyek ini, jalankan:

   ```bash
   flutterfire configure
   ```

   Pilih proyek Firebase kamu, centang Android (dan iOS bila ada). Perintah ini menghasilkan `lib/firebase_options.dart`, `android/app/google-services.json`, dan `ios/Runner/GoogleService-Info.plist`, serta menambahkan plugin Google Services ke build Android/iOS. Aplikasi memanggil `Firebase.initializeApp()` tanpa argumen sehingga membaca berkas-berkas tersebut.
3. Masuk ke Firebase CLI dan deploy aturan keamanan serta indeks:

   ```bash
   firebase login
   firebase use <project-id-kamu>
   firebase deploy --only firestore:rules,firestore:indexes
   ```

   Aturan ada di `firestore.rules`, konfigurasi di `firebase.json`, indeks di `firestore.indexes.json` (saat ini kosong karena semua query hanya butuh indeks otomatis).
4. Jalankan aplikasi:

   ```bash
   flutter pub get
   flutter run
   ```

> Jika `flutterfire configure` menambahkan `google-services.json`, pastikan `minSdk` tetap 24 (default Flutter) — semua plugin yang dipakai mendukungnya.

## Keandalan berbagi lokasi (layar mati, cache dibersihkan, reboot)

Semua perbaikan di bawah ini tetap konsensual: layanan hanya hidup selama sakelar berbagi menyala, dan tidak ada jalur kode yang menyalakan ulang berbagi yang sudah dijeda pengguna.

**Android (foreground service):**

- **Tidak ikut berhenti saat aplikasi di-swipe.** `stopWithTask: false` di `lib/main.dart` dan `android:stopWithTask="false"` pada `<service>` di `AndroidManifest.xml` membuat layanan tetap jalan saat aplikasi digeser dari daftar aplikasi terbaru.
- **Dipulihkan sistem bila proses dimatikan.** `allowAutoRestart: true` membuat `flutter_foreground_task` menjadwalkan ulang layanan bila proses dimatikan sistem atau vendor. `autoRunOnBoot` dan `autoRunOnMyPackageReplaced` hanya melanjutkan layanan yang sebelumnya memang berjalan (`stopService()` saat jeda menandai layanan berhenti dengan benar).
- **Konfigurasi tahan hapus cache.** Data task (`cl_uid`, `cl_couple_id`, `cl_name`, `cl_partner_name`) disimpan lewat `SharedPreferences` plugin dan tidak tersentuh tombol "Hapus cache". Bila konfigurasi benar-benar hilang (mis. "Hapus data"), task mendeteksinya pada tick berikutnya lalu menghentikan dirinya sendiri dan membersihkan sisa data (`_shutdown`).
- **Tidak yatim setelah keluar akun atau pasangan berakhir.** Task menghitung kegagalan sesi (`_authMisses`); setelah dua tick tanpa sesi yang cocok, notifikasi berubah menjadi "Sesi berakhir" lalu layanan berhenti. Galat Firestore `permission-denied` / `unauthenticated` / `unauthorized` juga menghentikan layanan.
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
| Hapus data aplikasi / pasang ulang | Konfigurasi dan sesi login hilang; layanan berhenti sendiri, pengguna masuk lagi |
| "Force stop" dari Pengaturan Android | Sistem memblokir layanan sampai pengguna membuka aplikasi lagi; berbagi dipulihkan saat dibuka bila sebelumnya aktif |
| Pembatasan vendor (MIUI, ColorOS, Funtouch, One UI, EMUI) | Perlu izin autostart / tanpa batas baterai untuk merek tersebut |

**iOS:** saat aplikasi ditutup paksa dengan swipe, iOS menghentikan pembaruan lokasi (aturan platform, tidak bisa dilewati aplikasi). Saat dibuka lagi, berbagi dilanjutkan otomatis hanya bila `users/{uid}.sharing == true` dan izin "Selalu" masih aktif.

## Build rilis untuk diunduh

APK di situs unduhan (`couple-locator-1.0.0-debug.apk`) adalah **build debug tanpa kredensial Firebase**. Layar awalnya meminta konfigurasi Firebase, jadi anggap ini pratinjau, bukan rilis untuk pengguna umum. Salinan lokalnya ada di `website/unduh/` (diabaikan Git karena melebihi batas 100 MB), dan di Vercel tombol unduh diarahkan ke aset GitHub Release `apk-debug-1.0.0` lewat `vercel.json`. Setelah proyek Firebase siap:

1. Jalankan `flutterfire configure` (lihat [Setup Firebase](#setup-firebase-wajib-sebelum-menjalankan)).
2. Deploy aturan: `firebase deploy --only firestore:rules,firestore:indexes`.
3. Build rilis:

   ```bash
   flutter build apk --release
   ```

   Hasil: `build/app/outputs/flutter-apk/app-release.apk`. Untuk publikasi, ganti debug keystore di `android/app/build.gradle.kts` dengan keystore produksi (lihat Batasan).
4. Hitung ukuran dan SHA-256:

   ```powershell
   (Get-Item build\app\outputs\flutter-apk\app-release.apk).Length
   Get-FileHash build\app\outputs\flutter-apk\app-release.apk -Algorithm SHA256
   ```
5. Terbitkan APK dan perbarui `website/index.html`:
   - salin APK ke `website/unduh/` (untuk hosting lokal/Firebase Hosting) dan unggah sebagai aset GitHub Release baru (untuk Vercel, karena batas berkas statis Vercel 100 MB di paket Hobby);
   - arahkan satu tautan unduhan di `vercel.json` ke aset rilis tersebut, misalnya `https://github.com/mdaffaalaudintrenggale/couple/releases/download/<tag>/<nama-berkas>.apk`;
   - perbarui nama berkas di kartu rincian (`.apk__file`), tautan relatif `unduh/...` di navigasi, hero, dan bagian Unduh, serta kartu rincian APK: Versi, Ukuran, Minimum, Dibangun, SHA-256;
   - perbarui teks pengungkapan build (catatan di bagian Unduh, FAQ "Kenapa disebut build debug?", footer, dan `.hero__meta`).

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

1. **Daftar** di kedua HP (nama, email, password minimal 6 karakter), atau **Masuk** bila sudah punya akun.
2. **Pairing** — salah satu pihak membuka tab **Kode Saya**, mencentang persetujuan, lalu menekan **Buat kode undangan**. Kode 6 karakter dan QR muncul.
3. Pihak lain membuka tab **Masukkan Kode**, mengetik kode (atau memindai QR dengan kamera HP), menekan **Periksa kode**, memastikan nama pemilik kode benar, mencentang persetujuan, lalu menekan **Hubungkan dengan <nama>**.
4. Keduanya langsung masuk ke peta. Nyalakan sakelar **Berbagi lokasi** dan ikuti dialog persetujuan serta permintaan izin. Setelah aktif, pasanganmu melihat posisimu dan riwayat perjalananmu.
5. **Jeda:** matikan sakelar. Pasangan melihat "sedang tidak membagikan lokasi". Berbagi tetap berhenti sampai kamu menyalakannya lagi.
6. **Riwayat:** ikon riwayat di layar utama → dua tab (nama pasangan dan "Saya").
7. **Akhiri pasangan / keluar akun:** layar Pengaturan (ikon gerigi di layar utama).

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
- `flutter build apk --debug` → **berhasil** (26 Des 2026 18.16 WIB, `build/app/outputs/flutter-apk/app-debug.apk`, 178.045.869 byte = 169,8 MB, SHA-256 `9eb969479ea43df803c035d452275ee61f68f3984a1785c0591beee3b8afb2db`). Salinannya ada di `website/unduh/couple-locator-1.0.0-debug.apk`. Manifest hasil merge sudah memuat seluruh izin, `ForegroundService` bertipe `location` dengan `stopWithTask="false"`, serta `RebootReceiver` dan `RestartReceiver` dari plugin.
- Situs unduhan: `sloplint` (mode editorial, termasuk render Chromium) → **0 FAIL, 0 REFLEX, 0 WARN**; tangkapan layar 1280x800, 1440x900, 1920x1080, halaman penuh 1440, dan 375 px tersimpan di `website/.hallmark/shots/`.

> Unit/widget test tidak memanggil plugin platform (Firebase, GPS, layanan latar belakang) sehingga bisa dijalankan di Windows tanpa emulator perangkat.

### Yang belum diverifikasi di sini

- **Build dengan konfigurasi Firebase milikmu.** Build di atas dilakukan tanpa `google-services.json` / `GoogleService-Info.plist` (berkas itu baru dibuat oleh `flutterfire configure`). APK hasil build tersebut, bila dipasang apa adanya, akan menampilkan layar "Konfigurasi Firebase belum lengkap" — itu perilaku yang diharapkan.
- **Uji di perangkat/emulator Android & iOS**: dialog izin, notifikasi permanen, lanjut setelah reboot, jeda/aktif kembali, isolasi latar belakang OEM, serta seluruh alur iOS (butuh macOS + Xcode).
- **Uji ujung-ke-ujung dengan proyek Firebase sungguhan** (autentikasi email, verifikasi email bila diaktifkan, kuota, aturan yang sudah di-deploy).

## Batasan yang perlu diketahui

- **iOS:** aplikasi yang ditutup paksa (swipe di app switcher) menghentikan pembaruan lokasi sampai dibuka lagi. iOS juga dapat menunda pembaruan lokasi di latar belakang sesuai kebijakan penghemat daya; heartbeat 60 detik membantu menjaga `updatedAt` selama proses hidup. Build & uji iOS memerlukan macOS + Xcode.
- **Android:** beberapa produsen (Xiaomi/MIUI, Oppo/ColorOS, Vivo, Samsung, Huawei, dsb.) menghentikan layanan latar belakang secara agresif. Pengecualian optimasi baterai + izin autostart (bila ada di merek tersebut) sangat disarankan. Saat HP reboot, layanan dijalankan ulang oleh plugin hanya jika sebelumnya aktif (dihentikan lewat `stopService()` saat dijeda, sehingga tidak dijalankan ulang).
- **Sesi login di latar belakang (Android):** task latar belakang memulihkan sesi Firebase Auth dari penyimpanan native. Bila sesi benar-benar berakhir, notifikasi permanen berubah menjadi "Sesi berakhir — buka aplikasi untuk masuk kembali" dan pembaruan lokasi berhenti sampai pengguna masuk lagi.
- **GPS mati / izin dicabut saat berjalan:** notifikasi permanen memberi tahu statusnya ("GPS/lokasi HP mati…" / "Izin lokasi dicabut…"); tidak ada alarm yang dikirim ke pasangan.
- **Riwayat tanpa TTL:** titik riwayat tersimpan terus selama pasangan aktif. Kamu bisa menambahkan kebijakan TTL Firestore pada field `ts` (collection group `points`) atau tugas pembersihan berkala bila perlu.
- **Tile peta OpenStreetMap:** memakai server tile publik OSM (`tile.openstreetmap.org`) dengan atribusi "© OpenStreetMap contributors" di peta. Untuk penggunaan produksi berskala besar, patuhi [kebijakan penggunaan tile OSM](https://operations.osmfoundation.org/policies/tiles/) atau gunakan penyedia tile berbayar/self-hosted.
- **Kode undangan:** 6 karakter dari alfabet tanpa karakter mudah tertukar (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`), berlaku 30 menit, sekali pakai, dan hanya bisa dibuat oleh pengguna yang sudah login serta mencentang persetujuan.
- **Penandatanganan rilis Android:** `android/app/build.gradle.kts` masih memakai debug keystore untuk build `release` (default template Flutter). Ganti dengan keystore produksi sebelum dipublikasikan.
- **Firebase Spark:** paket gratis sudah cukup untuk pemakaian pribadi; pantau kuota harian Firestore.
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
- `redirects` mengarahkan `/unduh/couple-locator-1.0.0-debug.apk` ke aset GitHub Release `apk-debug-1.0.0`. Berkas APK tidak ikut Git dan melebihi batas 100 MB berkas statis Vercel Hobby, jadi aset rilis inilah yang diunduh pengunjung.

Setiap push ke `main` memicu deploy ulang otomatis. Jika deploy dilakukan manual:

```bash
npx vercel --prod
```

Untuk memperbarui APK di Vercel: buat GitHub Release dengan tag baru (atau ganti aset pada tag `apk-debug-1.0.0`), lalu perbarui URL di `redirects` pada `vercel.json`, `website/index.html`, dan README ini.

### Firebase Hosting

Blok `hosting` di `firebase.json` menunjuk ke folder `website`, mengabaikan berkas tersembunyi, dan memberi header cache satu jam untuk `/unduh/**`. Karena `website/unduh/` berisi APK, hosting ini menyajikan unduhan langsung dari domain sendiri (redirect Vercel tidak berlaku di sini):

```bash
firebase use <project-id-kamu>
firebase deploy --only hosting
```

Font (Cabinet Grotesk dari Fontshare, Literata dari Google Fonts) dimuat dari CDN; tanpa internet halaman tetap terbaca dengan font sistem.

## Struktur proyek

```
lib/
  main.dart                          Inisialisasi foreground task, Firebase, locale, routing awal
  app.dart                           MaterialApp + lokalisasi Indonesia (material_ui)
  core/
    theme.dart                       Tema Material 3
    utils.dart                       Pembuat/normalisasi kode, format tanggal & jarak
  models/
    couple.dart                      Model pasangan
    member_location.dart             Model lokasi anggota
    pair_code.dart                   Info kode undangan
  services/
    auth_service.dart                Auth email/password + profil users/{uid}
    couple_service.dart              Pairing, kode undangan, akhir pasangan (transaksi)
    location_writer.dart             Tulis lokasi terbaru + titik riwayat
    location_background_task.dart    TaskHandler isolate foreground service (Android)
    location_sharing_controller.dart Pengendali sakelar berbagi Android/iOS
  screens/
    auth_gate.dart / home_gate.dart  Gerbang status login → pairing → layar utama
    login_screen.dart                Masuk / daftar
    pairing_screen.dart              Buat kode/QR, masukkan kode, persetujuan
    main_screen.dart                 Peta lokasi real-time + panel status
    history_screen.dart              Riwayat perjalanan (peta rute + daftar)
    settings_screen.dart             Akun, izin perangkat, prinsip, aksi berisiko
    setup_error_app.dart             Layar instruksi bila Firebase belum dikonfigurasi
  widgets/app_widgets.dart           Komponen bersama
android/app/src/main/AndroidManifest.xml  Izin + service foreground bertipe location (stopWithTask=false)
ios/Runner/Info.plist                     Deskripsi izin lokasi + UIBackgroundModes
firestore.rules / firebase.json / firestore.indexes.json  Aturan & konfigurasi Firestore + Firebase Hosting (website/)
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
