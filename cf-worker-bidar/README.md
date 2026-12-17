# Render KeepAlive Worker

با استفاده از **Cron Triggers** در Cloudflare Workers، به صورت زمان‌بندی‌شده به مسیر `/health` سرورهای Render درخواست می‌فرستد تا نمونه‌ی رایگان Render به دلیل ۱۵ دقیقه بی‌ترافیکی خواب نرود.

---

## ۱. پیش‌نیازها

- یک حساب Cloudflare (پلن رایگان کافی است)
- آدرس سرویس Render شما، مثلاً: `https://your-app.onrender.com`
- لیست سرورها از طریق **Secret** تزریق می‌شود و در کد نوشته نمی‌شود

---

## ۲. قرار دادن آدرس سرورها در Secret

وارد Cloudflare Dashboard شوید → **Workers & Pages** → Worker خود را باز کنید → **Settings** → **Variables and Secrets** → **Add**.

- **Type**: گزینه‌ی **Secret** را انتخاب کنید (توصیه می‌شود، مقدار رمزنگاری می‌شود)
- **Variable name**: `SERVERS`
- **Value**: چند آدرس با **کاما** جدا شوند، مثلاً:
https://app1.onrender.com,https://app2.onrender.com

text

پس از ذخیره، کد Worker با `env.SERVERS` آن را می‌خواند. **برای تغییر سرورها نیازی به ویرایش کد نیست**؛ کافی است Secret را در Dashboard عوض کنید.

---

## ۳. تنظیم Cron Trigger (اجرای زمان‌بندی‌شده)

دو روش برای تنظیم Cron Trigger وجود دارد: **رابط گرافیکی Dashboard** یا **فایل wrangler.toml**. فقط یکی از آن‌ها را انتخاب کنید.

### روش الف: در Dashboard (ساده‌ترین، بدون wrangler.toml)

1. وارد Worker خود شوید → **Settings** → **Triggers** → **Cron Triggers** → **Add Cron Trigger**
2. عبارت cron را وارد کنید، مثلاً:
*/10 * * * *

text

یعنی **هر ۱۰ دقیقه** یک بار اجرا شود. نمونه‌ی رایگان Render بعد از ۱۵ دقیقه خواب می‌رود، پس ۱۰ دقیقه حاشیه‌ی امن کافی است.

3. ذخیره کنید. Cloudflare طبق این زمان‌بندی، تابع `scheduled()` داخل `worker.js` را خودکار صدا می‌زند.

**فرمت عبارت Cron (۵ بخش، زمان UTC):**
دقیقه ساعت روز ماه روز هفته

text

چند مثال رایج:

| عبارت | معنی |
|---|---|
| `*/10 * * * *` | هر ۱۰ دقیقه |
| `*/15 * * * *` | هر ۱۵ دقیقه |
| `0 * * * *` | هر ساعت سر دقیقه |
| `0 9 * * MON-FRI` | روزهای کاری ساعت ۹ UTC |

> Cron همیشه بر اساس **UTC** حساب می‌شود و گزینه‌ی منطقه‌ی زمانی ندارد. زمان ایران = UTC+3:30 (در تابستان ممکن است تغییر کند)، پس در تبدیل دقت کنید.

### روش ب: با wrangler.toml (اگر بعداً با CLI مستقر کردید)

در ریشه‌ی پروژه یک فایل `wrangler.toml` بگذارید:

```toml
name = "render-keepalive"
main = "worker.js"
compatibility_date = "2024-10-01"

[triggers]
crons = ["*/10 * * * *"]
سپس اجرا کنید:

bash
npx wrangler deploy
Cron در Dashboard و Cron در wrangler.toml را هم‌زمان استفاده نکنید؛ یکی را انتخاب کنید.

۴. روش‌های استقرار
روش اول: چسباندن مستقیم کد (سریع‌ترین)
Cloudflare Dashboard → Workers & Pages → Create → Create Worker

محتوای worker.js را کپی و پیست کنید، سپس Deploy

طبق مرحله‌ی ۲، Secret به نام SERVERS را تنظیم کنید

طبق مرحله‌ی ۳، Cron Trigger را تنظیم کنید

روش دوم: استقرار از مخزن GitHub
فایل‌های worker.js و README.md را به مخزن GitHub خود push کنید

Cloudflare Dashboard → Workers & Pages → Create → Connect to Git

مخزن را انتخاب کنید، Build command را خالی بگذارید، Deploy command را خالی بگذارید (Worker خالص نیازی به build ندارد)

پس از استقرار، همان‌طور که گفته شد SERVERS Secret و Cron Trigger را تنظیم کنید

۵. تست دستی
پس از استقرار، آدرس Worker خود را در مرورگر باز کنید، مثلاً:

text
https://render-keepalive.<your-subdomain>.workers.dev
تابع fetch() بلافاصله pingAll() را اجرا می‌کند و وضعیت هر سرور را به صورت JSON برمی‌گرداند تا مطمئن شوید مسیر /health در دسترس است.

۶. نکات مهم درباره‌ی Cron Trigger
Cron بر اساس UTC است، نه زمان محلی.

کوچک‌ترین بازه‌ی Cron در پلن رایگان ۱ دقیقه است، پس */10 کاملاً مجاز است.

فراخوانی Cron Trigger از سهمیه‌ی درخواست‌های fetch کم نمی‌کند؛ فقط تعداد فراخوانی‌های scheduled را مصرف می‌کند. پلن رایگان روزانه ۱۰۰٬۰۰۰ فراخوانی scheduled دارد؛ */10 روزانه ۱۴۴ بار است، خیلی کمتر از سقف.

محدودیت CPU Worker: در پلن رایگان هر فراخوانی ۱۰ میلی‌ثانیه CPU دارد. اینجا فقط fetch انجام می‌شود (I/O) و CPU مصرف نمی‌شود، پس محدودیت CPU مشکلی ایجاد نمی‌کند.

AbortSignal.timeout(20000): بیدار شدن Render ممکن است ۳۰ تا ۶۰ ثانیه طول بکشد. بعد از ۲۰ ثانیه تایم‌اوت، Worker تمام می‌شود، اما درخواست به Render رسیده و بیدار شدن آغاز شده است. تایم‌اوت باعث خطای Worker نمی‌شود.

اگر Render کد ۴۰۴ برگرداند (بعضی سرویس‌ها /health ندارند)، Worker وضعیت را ثبت می‌کند، اما همین که درخواست برسد، نمونه بیدار می‌شود؛ پس ۴۰۴ هم به کار保活 لطمه نمی‌زند.

۷. سوالات رایج
س: برای تغییر آدرس سرورها باید دوباره deploy کنم؟
نه. کافی است Secret به نام SERVERS را در Dashboard عوض کنید؛ از Cron بعدی خودکار اعمال می‌شود.

س: می‌شود چند Cron تنظیم کرد؟
بله، crons یک آرایه است، مثلاً هم‌زمان */10 * * * * و 0 */2 * * *. ولی لازم نیست؛ یک */10 کافی است.

س: Worker به فایل اضافی نیاز دارد؟
نه. فقط worker.js کافی است و README.md صرفاً برای خودتان است.

text

این دو فایل را در مخزن GitHub خود قرار دهید، سپس در Cloudflare مقدار Secret به نام `SERVERS` و Cron Trigger با عبارت `*/10 * * * *` را تنظیم کنید؛保活 خودکار شروع می‌شود. اگر خواستید مطمئن شوید Cron در حال اجراست، در بخش **Logs** مربوط به Worker می‌توانید هر فراخوانی `scheduled` را ببینید.
