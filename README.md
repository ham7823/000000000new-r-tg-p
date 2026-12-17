# Telegram WEB Proxy (`t.me/webproxy`) روی Render.com + واسط Cloudflare Worker (پشتیبانی همزمان از هر دو لینک)

پیاده‌سازی کامل **Telegram WEB Proxy** (لینک `https://t.me/webproxy?server=...&secret=...`) برای اجرا روی پلن رایگان **Render.com** با Docker، بدون نیاز به Volume و همراه با:
* مکانیزم ضد خواب ۱۳ دقیقه‌ای روی Render
* پشتیبانی **همزمان** از **لینک مستقیم Render** (برای اینترنت ADSL/ثابت) و **لینک Cloudflare Worker** (برای اینترنت سیم‌کارت و سایر شبکه‌ها)، با همان کد سکرت `PROXY_SECRET` روی Render!

---

## این پروژه چطور کار می‌کند؟

در داخل کانتینر رندر، **Caddy** درخواست‌های ورودی را هوشمندانه تفکیک می‌کند:
* درخواست‌هایی که مستقیم به `your-app.onrender.com` می‌آیند به سرویس اول (`tproxy-server` روی پورت `8080`) می‌روند.
* درخواست‌هایی که از طریق **Cloudflare Worker** (با هدر `X-Public-Host`) می‌آیند به سرویس دوم (`tproxy-server` روی پورت `8090`) می‌روند.
* هر دو سرویس به یک هسته مشترک **`mtprotoproxy`** روی `127.0.0.1:2398` با همان سکرت `PROXY_SECRET` وصل هستند.

به این ترتیب **هر دو لینک همزمان فعال و پاسخ‌گو هستند** و در کلودفلر هیچ سکرتی ذخیره نمی‌شود.

---

## ساختار فایل‌ها

```text
├── Dockerfile                   # بیلد خودکار tproxy-server + mtprotoproxy + Caddy
├── render.yaml                  # تنظیمات سرویس وب داکر برای Render
├── entrypoint.sh                # راه‌اندازی دوگانه Render/Worker، ضد خواب و چاپ هر دو لینک در لاگ
├── site/index.html              # صفحه وب پوششی (Decoy Site)
├── cloudflare-worker/worker.js  # کد واسط Cloudflare Worker (HTTP + WebSocket)
└── README.md                    # راهنمای نصب و استفاده
```

---

## ویژگی‌های کد سکرت (`PROXY_SECRET`)

شما می‌توانید هر متن یا رمز دلخواهی (با حروف بزرگ/کوچک، عدد یا کاراکتر) را داخل `PROXY_SECRET` رندر بگذارید — سیستم به صورت خودکار آن را به سکرت استاندارد ۳۲ کاراکتری هگزادسیمال (ثابت در تمام ری‌استارت‌ها) تبدیل می‌کند و هر دو لینک را با همین سکرت در لاگ چاپ می‌کند.

همچنین می‌توانید مستقیماً یک رشته هگزادسیمال استاندارد بدهید:
* **حالت استاندارد (۳۲ کاراکتر):** فقط اعداد `0-9` و حروف `a-f` (مثال: `0f1e2d3c4b5a69788796a5b4c3d2e1f0`)
* **حالت Secure با پیشوند `dd` (۳۴ کاراکتر):** شروع با `dd` + ۳۲ کاراکتر هگزادسیمال (مثال: `ddcd3b7e9bb93a126b1cf94e7f08eef6bf`)

> برای ثابت ماندن هر دو لینک بین ری‌استارت‌ها، حتماً `PROXY_SECRET` را در بخش **Environment** رندر ثبت کنید.

---

## بخش اول: راه‌اندازی سرور اصلی روی Render.com

1. در سایت **[render.com](https://render.com)** با اکانت گیت‌هاب لاگین کنید.
2. روی **New +** ← **Web Service** کلیک کنید و مخزن گیت‌هاب را انتخاب کنید.
3. تنظیمات سرویس:
   * **Language / Runtime:** حتماً **`Docker`** را انتخاب کنید.
   * **Instance Type:** **`Free`**
4. در بخش **Environment Variables** متغیرهای زیر را اضافه کنید:
   * `PROXY_SECRET` ← رمز دلخواه یا ۳۲ کاراکتر هگزادسیمال
   * `CARRIER_MODE` ← (اختیاری، پیش‌فرض `websocket`؛ در صورت ناپایداری روی سیم‌کارت می‌توانید به `https` تغییر دهید)
   * `PING_INTERVAL_MINUTES` ← (اختیاری، پیش‌فرض `13`) فاصله پینگ داخلی ضد خواب
5. روی **Deploy Web Service** کلیک کنید تا آدرس رندر شما (مثلاً `https://your-app.onrender.com`) ساخته شود.

---

## بخش دوم: راه‌اندازی Cloudflare Worker (برای داشتن لینک دوم روی سیم‌کارت)

### ۱. ساخت Worker در کلودفلر
1. وارد پنل **[dash.cloudflare.com](https://dash.cloudflare.com)** شوید و بخش **Workers & Pages** را باز کنید.
2. روی **Create** ← **Create Worker** کلیک کنید، یک نام دلخواه بگذارید و **Deploy** را بزنید.
3. روی **Edit code** بزنید، محتوای فایل **`cloudflare-worker/worker.js`** را جایگزین کد پیش‌فرض کنید.
4. در خط ۶ فایل (`DEFAULT_RENDER_URL`) آدرس سرویس رندر خودتان را بگذارید (یا در **Settings** ← **Variables and Secrets** متغیر `RENDER_URL` را برابر `https://your-app.onrender.com` ثبت کنید) و **Deploy** را بزنید.

### ۲. معرفی دامنه ورکر به Render (بدون قطع شدن لینک رندر)
در پنل **Render** ← **Environment** متغیر زیر را اضافه و ذخیره کنید:

* کلید: `PUBLIC_HOSTNAME` (یا `WORKER_HOSTNAME`)
* مقدار: **دامنه ورکر کلودفلر بدون `https://`** (مثلاً `my-proxy.username.workers.dev`)

### ۳. دریافت هر دو لینک آماده از لاگ Render
پس از ذخیره، رندر خودکار ری‌استارت می‌شود. وارد تب **Logs** در Render شوید؛ **هر دو لینک** به صورت آماده چاپ شده‌اند و همزمان کار می‌کنند:

```text
--- Direct Render Link (ADSL / Direct) ---
Web Link     : https://t.me/webproxy?server=your-app.onrender.com&secret=YOUR_SECRET
App Link     : tg://webproxy?server=your-app.onrender.com&secret=YOUR_SECRET
--- Cloudflare Worker Link (Mobile / Dual) ---
Web Link     : https://t.me/webproxy?server=my-proxy.username.workers.dev&secret=YOUR_SECRET
App Link     : tg://webproxy?server=my-proxy.username.workers.dev&secret=YOUR_SECRET
```

> **نکته برای اینترنت سیم‌کارت:** اگر با `CARRIER_MODE=websocket` روی برخی اپراتورهای سیم‌کارت اتصال کند بود، در بخش **Environment** رندر مقدار `CARRIER_MODE` را به `https` تغییر دهید (نیازی به تغییر کد ورکر نیست).

---

## تنظیم `cron-job.org` (پشتیبان ضد خواب رندر)

کد سرور به صورت خودکار هر ۱۳ دقیقه آدرس اصلی Render (`RENDER_EXTERNAL_URL`) را پینگ می‌کند (بدون مصرف سهمیه کلودفلر ورکر). برای اطمینان ۱۰۰٪ در صورت ری‌استارت:

1. در **[cron-job.org](https://cron-job.org)** یک کران‌جاب جدید بسازید.
2. **URL** را برابر آدرس مستقیم رندر خودتان (`https://your-app.onrender.com/`) بگذارید.
3. زمان‌بندی را روی `Every 10 minutes` (یا در **Custom** برابر `*/13 * * * *`) قرار دهید و ذخیره کنید.
