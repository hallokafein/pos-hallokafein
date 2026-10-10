# Panduan Deploy Backend ke VPS

Panduan ini untuk men-deploy backend NestJS Hallo.Kafein POS ke VPS dari nol sampai bisa diakses via domain. Jalankan sesuai urutan; jika ada error, berhenti, catat pesan errornya, dan tanyakan ke assistant sebelum melanjutkan.

---

## Sebelum memulai — informasi yang perlu disiapkan

Ganti nilai berikut sesuai lingkungan kamu. Gunakan tanda `<<...>>` sebagai penanda tempat yang harus kamu isi; hapus tanda tersebut saat mengisi nilai sesungguhnya.

- **VPS IP:** `<<IP_VPS>>`
- **Username SSH ke VPS:** `<<SSH_USER>>`
- **Nama domain API:** `<<DOMAIN_API>>`
- **Path tujuan di VPS:** `/opt/hallo-kafein`
- **User sistem untuk menjalankan layanan:** `hallo-kafein` (pilih nama lain jika ingin)
- **Port backend:** `3000` (bisa diganti jika perlu)
- **Database:** PostgreSQL di VPS, atau PostgreSQL managed/eksternal
- **PostgreSQL user/database:** isi sendiri, misalnya user `hallo_kafein`, database `hallo_kafein`
- **Secret bootstrap:** buat teks acak minimal 32 karakter, catat dengan aman
- **Legacy owner PIN (opsional):** kalau ada owner yang belum punya PIN hash, gunakan 6–8 digit; kalau tidak perlu, kosongkan dan hapus variabel ini nanti

Contoh nama yang dipakai di panduan ini:
- domain: `api.hallo-kafein.com`
- path: `/opt/hallo-kafein`
- user layanan: `hallo-kafein`

Sesuaikan dengan nilai yang kamu pakai.

---

## 1. Siapkan VPS dari awal

### 1.1. SSH ke VPS

```bash
ssh <<SSH_USER>>@<<IP_VPS>>
```

Jika SSH ditolak atau gagal, cek:
- VPS sudah berjalan
- IP benar
- Port SSH terbuka di security group / firewall penyedia VPS
- Username dan kunci SSH benar

Laporkan error bila gagal di langkah ini.

### 1.2. Update sistem dan pasang alat dasar

Jalankan perintah berikut di VPS. Jika distro kamu bukan Debian/Ubuntu, sesuaikan manajer paketnya (misalnya `dnf`/`yum`/`pacman`).

```bash
sudo apt update
sudo apt upgrade -y
sudo apt install -y curl git build-essential ca-certificates gnupg lsb-release ufw fail2ban
```

Jika `ufw` belum aktif:

```bash
sudo ufw allow OpenSSH
sudo ufw enable
```

Jika gagal, jangan paksa; laporkan pesan error.

### 1.3. Buat user sistem khusus untuk layanan (lebih aman daripada menjalankan sebagai root)

```bash
sudo addgroup --system hallo-kafein
sudo adduser --system --group --no-create-home --shell /usr/sbin/nologin hallo-kafein
```

User ini hanya untuk menjalankan proses backend, bukan login interaktif.

---

## 2. Pasang Docker + Docker Compose

Saran pakai Docker karena runtime, dependensi Node, dan proses restart lebih mudah dikontrol. Kalau tidak mau pakai Docker, beri tahu assistant; panduan init sistem bisa disesuaikan.

```bash
curl -fsSL https://get.docker.com | sh
sudo systemctl enable --now docker
sudo systemctl enable --now containerd
```

Uji Docker:

```bash
sudo docker run --rm hello-world
```

Jika gagal, berhenti dan laporkan outputnya.

Pasang Docker Compose:

```bash
sudo apt install -y docker-compose-plugin
docker compose version
```

---

## 3. Siapkan direktori dan kunci deploy

### 3.1. Buat direktori di VPS

```bash
sudo mkdir -p /opt/hallo-kafein
sudo chown hallo-kafein:<<SSH_USER>> /opt/hallo-kafein
sudo chmod 755 /opt/hallo-kafein
```

Ganti `<<SSH_USER>>` dengan username SSH kamu jika perlu. Tujuannya supaya proses deployment bisa menulis file ke direktori tersebut, kemudian proses layanan bisa membacanya.

### 3.2. Siapkan file konfigurasi di VPS

Buat file `.env` di VPS sesuai contoh. **Isi semua nilai rahasia di VPS, bukan di repo.**

Contoh isi `/opt/hallo-kafein/.env`:

```
DATABASE_URL=postgresql://hallo_kafein:<<DB_PASSWORD>>@localhost:5432/hallo_kafein?schema=public
BOOTSTRAP_SECRET=<<BOOTSTRAP_SECRET>>
OWNER_MODE_PIN=<<OWNER_MODE_PIN>>
PORT=3000
NODE_ENV=production
CORS_ORIGIN=<<CORS_ORIGIN>>
```

Keterangan:
- `DATABASE_URL`: arahkan ke PostgreSQL di VPS. Jika menggunakan database eksternal/managed, ganti `localhost` dengan host database tersebut.
- `BOOTSTRAP_SECRET`: rahasia untuk proses awal pembuatan outlet pertama. Simpan di password manager.
- `OWNER_MODE_PIN`: hanya jika ada owner yang belum memiliki PIN hash sendiri. Jika semua owner sudah punya PIN, boleh kosongkan atau hapus variabel ini setelah digunakan.
- `CORS_ORIGIN`: daftar origin yang diizinkan. Untuk API mobile biasa, seringkali tidak perlu CORS browser; hanya pastikan sesuai kebutuhan integrasi web kalau ada.

Contoh `CORS_ORIGIN` jika tidak ada frontend browser:
```
CORS_ORIGIN=
```
atau hapus baris tersebut jika tidak dibutuhkan.

Setelah mengisi, lakukan:

```bash
sudo chown hallo-kafein:<<SSH_USER>> /opt/hallo-kafein/.env
sudo chmod 640 /opt/hallo-kafein/.env
```

Jangan pernah commit file `.env` ini ke repo.

---

## 4. Siapkan database PostgreSQL

Ada dua opsi:
- Opsi A: Pasang PostgreSQL langsung di VPS yang sama.
- Opsi B: Gunakan PostgreSQL managed/eksternal.

### Opsi A: PostgreSQL di VPS yang sama

```bash
sudo apt install -y postgresql postgresql-contrib
sudo systemctl enable --now postgresql
```

Buat user dan database:

```bash
sudo -u postgres psql -c "CREATE USER hallo_kafein WITH LOGIN PASSWORD '<<DB_PASSWORD>>';"
sudo -u postgres psql -c "CREATE DATABASE hallo_kafein OWNER hallo_kafein;"
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE hallo_kafein TO hallo_kafein;"
```

Jika kamu ingin PostgreSQL hanya dapat diakses dari localhost, biarkan konfigurasi default.

Jika kamu membutuhkan akses dari aplikasi luar VPS (misalnya database managed), laporkan sebelum melanjutkan.

### Opsi B: Database eksternal

Jika menggunakan database eksternal, pastikan:
- `DATABASE_URL` di `.env` mengarah ke host yang benar
- akses dari IP VPS sudah diizinkan di sisi database
- SSL/SSL mode sesuai dengan provider database

Laporkan jika tidak yakin cara mengatur akses database eksternal.

---

## 5. Pasang aplikasi backend ke VPS

Pilih salah satu pendekatan:

- Pendekatan A: clone repo langsung di VPS
- Pendekatan B: build di mesin lokal/lain, lalu upload artifact ke VPS

Kalau repo ini berada di mesin yang sama tempat kamu mengetik perintah ini, dan kamu ingin deploy dari repo itu, gunakan Pendekatan A. Jika kamu ingin build di tempat lain dan upload file hasil build, gunakan Pendekatan B dan beri tahu assistant.

### 5.1. Pendekatan A — clone repo di VPS

```bash
cd /opt/hallo-kafein
sudo chown -R hallo-kafein:<<SSH_USER>> /opt/hallo-kafein
sudo -u hallo-kafein git clone <<REPO_URL>> app
```

Ganti `<<REPO_URL>>` dengan URL repo yang akan di-deploy.

Setelah clone:

```bash
cd /opt/hallo-kafein/app
sudo -u hallo-kafein git checkout <<BRANCH_OR_TAG>>
```

Ganti `<<BRANCH_OR_TAG>>` dengan cabang atau tag yang ingin di-deploy.

### 5.2. Siapkan file Docker Compose di VPS

Repo ini sudah memiliki `Dockerfile` di `apps/api/Dockerfile`. Di VPS, buat file `docker-compose.yml` di `/opt/hallo-kafein/docker-compose.yml` (atau sesuaikan path) untuk menjalankan backend.
Contoh minimal:

```yaml
services:
  api:
    build:
      context: /opt/hallo-kafein/app
      dockerfile: Dockerfile
    restart: unless-stopped
    environment:
      - NODE_ENV=production
      - PORT=3000
    env_file:
      - /opt/hallo-kafein/.env
    ports:
      - "127.0.0.1:3000:3000"
    stop_grace_period: 30s
```

Catatan:
- Port dipetakan ke `127.0.0.1:3000` agar hanya bisa diakses dari dalam VPS. Akses eksternal nanti lewat reverse proxy.
- Jika kamu ingin ports langsung ke publik untuk testing sementara, ubah menjadi `"3000:3000"`, tapi hanya untuk testing singkat dan buka lagi ke `127.0.0.1` setelahnya.

Setelah membuat file:

```bash
sudo chown hallo-kafein:<<SSH_USER>> /opt/hallo-kafein/docker-compose.yml
sudo chmod 644 /opt/hallo-kafein/docker-compose.yml
```

---

## 6. Pra-keamanan: cek apakah ada rahasia di repo sebelum deploy

Sebelum clone dan deploy, pastikan repo sudah bersih dari rahasia. Istilah ini penting, karena deploy dari repo yang masih berisi rahasia bisa mengekspos password/key ke VPS dan ke log build.

Cek beberapa hal berikut sebelum lanjut. Jika ada yang menemukan rahasia, hentikan deploy dan laporkan ke assistant.

- `key.properties`, `*.jks`, `*.keystore` tidak boleh ada di repo.
- `.env`, `.env.local`, `.env.production` tidak boleh ada di repo.
- File backup berisi password lama tidak boleh ada di repo.
- Tidak boleh ada password/database URL asli di source code atau migration.
- Tidak boleh ada private key atau token API hardcode.

Jika ada rahasia yang masih tertinggal, beri tahu assistant sebelum lanjut.

---

## 7. Bangun dan jalankan backend

### 7.1. Bangun image

```bash
cd /opt/hallo-kafein
docker compose build api
```

Jika gagal dan menampilkan error build, laporkan output errornya.

### 7.2. Jalankan migrasi database

Jalankan migrasi di dalam environment yang sama dengan `.env` production.

```bash
cd /opt/hallo-kafein
docker compose run --rm api npx prisma migrate deploy
```

Catatan:
- Repo ini menggunakan `prisma.config.ts`, bukan `.env` biasa untuk konfigurasi Prisma.
- Dockerfile sudah menggenerate Prisma client saat build; pastikan `DATABASE_URL` dummy di Dockerfile tidak sampai tersimpan di image runtime.
- Perhatikan bahwa Dockerfile ini melakukan `npm run db:generate` pada tahap build; jika generate gagal, build juga akan gagal.
- Jika migrasi gagal karena database belum siap, cek dulu koneksi PostgreSQL dan pastikan user/database sudah dibuat.

Jika error:
- Periksa `DATABASE_URL` di `.env`
- Pastikan PostgreSQL sudah berjalan dan bisa diakses
- Pastikan user dan database sudah dibuat
- Cek log Prisma jika ada

Laporkan pesan error jika gagal.

### 7.3. Jalankan backend

```bash
cd /opt/hallo-kafein
docker compose up -d api
docker compose logs -f api
```

Lihat apakah muncul pesan bahwa server sudah listen di `http://localhost:3000` atau pesan error.

Tekan `Ctrl+C` untuk berhenti mem-follow log setelah yakin tidak ada error.

---

## 8. Verifikasi backend bisa berjalan

Di VPS, uji koneksi ke backend melalui loopback:

```bash
curl -fsS http://127.0.0.1:3000/api/v1/health
```

Backend ini menggunakan endpoint health `/api/v1/health`. Jika endpoint itu tidak ada atau error, cek log backend dan laporkan ke assistant.
Jika curl gagal:
- Cek status container: `docker compose ps`
- Cek log: `docker compose logs api`
- Cek apakah proses sudah listen: `ss -ltnp | grep 3000`

Laporkan hasilnya jika tidak berhasil.

---

## 9. HTTPS dan reverse proxy (nginx)

Supaya backend bisa diakses via domain dan HTTPS, pasang reverse proxy.

### 9.1. Pasang nginx

```bash
sudo apt install -y nginx
sudo systemctl enable --now nginx
```

### 9.2. Pasang certbot (jika ingin HTTPS otomatis)

```bash
sudo apt install -y certbot python3-certbot-nginx
```

### 9.3. Buat konfigurasi nginx

Buat file `/etc/nginx/sites-available/hallo-kafein-api`:

```nginx
server {
    listen 80;
    server_name <<DOMAIN_API>>;

    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }
}
```

Ganti `<<DOMAIN_API>>` dengan domain API kamu.

Aktifkan:

```bash
sudo ln -s /etc/nginx/sites-available/hallo-kafein-api /etc/nginx/sites-enabled/hallo-kafein-api
sudo rm -f /etc/nginx/sites-enabled/default
sudo nginx -t
sudo systemctl reload nginx
```

Jika `nginx -t` gagal, perbaiki konfigurasinya sebelum reload.

### 9.4. Dapatkan HTTPS

```bash
sudo certbot --nginx -d <<DOMAIN_API>>
```

Ikuti prompt certbot. Pastikan email yang dimasukkan bisa diterima untuk notifikasi perpanjangan sertifikat.

Jika certbot gagal karena DNS belum mengarah ke VPS, berhenti dan laporkan.

Setelah berhasil, pastikan dns record `<<DOMAIN_API>>` mengarah ke `<<IP_VPS>>`:
- A record: `<<DOMAIN_API>>` → `<<IP_VPS>>`
- atau CNAME jika sesuai

Ulangi langkah 9.4 setelah DNS siap.

---

## 10. Verifikasi domain dan HTTPS

Uji dari mesin lokal:

```bash
curl -fsS https://<<DOMAIN_API>>/api/v1/health
```

Jika gagal:
- Cek DNS dengan `dig <<DOMAIN_API>>` atau `nslookup <<DOMAIN_API>>`
- Cek nginx error: `sudo tail -n 20 /var/log/nginx/error.log`
- Cek apakah HTTPS sudah aktif: `curl -I https://<<DOMAIN_API>>/api/v1/health`
Laporkan hasilnya jika tidak berhasil.

---

## 11. Atur firewall di VPS

Pastikan hanya port yang dibutuhkan yang terbuka:
- SSH (biasanya 22)
- HTTP/HTTPS (80 dan 443) untuk akses API via domain
- Port backend 3000 tidak perlu dibuka ke publik karena sudah diproksi

Contoh:

```bash
sudo ufw allow OpenSSH
sudo ufw allow http
sudo ufw allow https
sudo ufw enable
```

Jika sudah pakai `ufw`, cek status:

```bash
sudo ufw status
```

Laporkan jika ada port yang tidak sengaja terbuka atau dibutuhkan.

---

## 12. Atur ulang kredensial dan keamanan dasar

### 12.1. Buat secret bootstrap yang kuat

Buat rahasia baru, simpan di password manager, lalu masukkan ke `.env`:

```
BOOTSTRAP_SECRET=<<BOOTSTRAP_SECRET_BARU>>
```

Jangan gunakan nilai contoh atau yang pernah disebarkan.

### 12.2. Kalau menggunakan `OWNER_MODE_PIN`,atur dan dokumentasikan dengan baik

Jika `OWNER_MODE_PIN` diperlukan untuk migrasi owner lama, pastikan:
- hanya digunakan sesaat
- dihapus atau disetel ulang setelah owner berhasil unlock owner mode dengan PIN mereka sendiri
- tidak dimasukkan ke file yang bisa terlihat oleh proses yang tidak perlu

### 12.3. Pastikan `.env` tidak bisa dibaca semua orang

```bash
sudo chown hallo-kafein:<<SSH_USER>> /opt/hallo-kafein/.env
sudo chmod 640 /opt/hallo-kafein/.env
```

---

## 13. Atur pembaruan dan pemantauan dasar

### 13.1. Restart otomatis

Konfigurasi `restart: unless-stopped` sudah ada di compose. Pastikan Docker daemon aktif:

```bash
sudo systemctl enable --now docker
```

### 13.2. Log

Untuk melihat log backend:

```bash
cd /opt/hallo-kafein
docker compose logs -f api
```

Untuk melihat error nginx:

```bash
sudo tail -f /var/log/nginx/error.log
```

### 13.3. Jika ingin log lebih rapi (opsional)

Untuk produksi lebih lanjut, bisa ditambahkan:
-Rotasi log nginx sudah umumnya ada secara default
-Pemantauan disk dan memory
-Alert jika layanan mati

Tapi itu opsional untuk tahap awal.

---

## 14. Checklist selesai

Konfirmasi hal ini sebelum menyebut deploy selesai:

- [ ] VPS sudah update dan aman dasar
- [ ] Docker dan Docker Compose terpasang
- [ ] User sistem `hallo-kafein` ada
- [ ] Direktori `/opt/hallo-kafein` ada
- [ ] `.env` sudah diisi dan hak akses benar; pastikan `.env` hanya berisi variabel yang dibutuhkan dan tidak overwrite konfigurasi `prisma.config.ts`
- [ ] Database PostgreSQL siap dan `DATABASE_URL` benar
- [ ] Migrasi berhasil
- [ ] Backend berjalan dan merespons `/api/v1/health`
- [ ] Nginx aktif sebagai reverse proxy
- [ ] HTTPS aktif di domain API
- [ ] Firewall hanya membuka port yang diperlukan
- [ ] Bootstrap secret sudah diganti dan disimpan di tempat aman
- [ ] Tidak ada rahasia di repo atau di file yang salah satu nanti tertinggal di VPS

---

## 15. Cara laporan error ke assistant

Jika ada langkah yang gagal, laporkan dengan format:

1. Langkah mana yang gagal (misalnya "langkah 7.2 migrate")
2. Perintah yang dijalankan
3. Output error penuh
4. Distribusi VPS dan versi docker/ nginx jika relevan
5. Apakah error terjadi di awal atau setelah beberapa langkah

Contoh:

```
Gagal di langkah 7.2:
perintah: docker compose run --rm api npx prisma migrate deploy
error: ....
VPS: Ubuntu 24.04, Docker 27.x, PostgreSQL 16
```

Setelah itu, assistant akan membantu memperbaiki masalah sebelum lanjut ke langkah berikutnya.

---

## 16. Catatan tambahan

- Jangan menyimpan `BOOTSTRAP_SECRET` atau password database di repo.
- Jika backend perlu dicadangkan, siapkan strategi backup database dan file `.env`.
- Jika domain API berubah, update juga konfigurasi mobile atau tempat lain yang memanggil API.
- Dokumen `production-operations.md` dan `deploy-update-diskon-refund-bi-vps.md` di folder `docs/` bisa berisi informasi tambahan yang kompatibel dengan panduan ini, tapi pastikan tidak bertentangan dengan langkah ini.
