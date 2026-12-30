<div align="center">

<img src="docs/images/icon.png" width="112" alt="Separ icon">

# Separ · سپر

تغییر DNS مک با یک دکمه

Change your Mac's DNS with one button

**[دانلود · Download](https://github.com/Saber88607/Separ/releases/latest)** &nbsp;|&nbsp; [فارسی](#فارسی) &nbsp;|&nbsp; [English](#english)

<img src="docs/images/screenshot-fa.png" alt="برنامهٔ سپر به فارسی: انتخاب سرور، روشن، و حالت تیره">

<img src="docs/images/screenshot-en.png" alt="Separ in English: picking a server, turned on, and dark mode">

</div>

## فارسی

<div dir="rtl">

یک برنامهٔ ساده و متن‌باز برای تغییر DNS در مک (macOS 13 به بالا).

- یک سرور انتخاب کنید و دکمهٔ روشن/خاموش را بزنید؛ از آیکن نوار بالای مک هم می‌شود.
- سرعت پاسخ هر سرور با یک پرس‌وجوی `example.com` هنگام باز شدن پنجره سنجیده می‌شود.
- زبان برنامه فارسی یا انگلیسی است و از داخل پنجره یا منوی نوار بالا عوض می‌شود.
- سرور دلخواه خودتان را هم می‌توانید اضافه کنید:
  - آدرس IP معمولی: `1.1.1.1`
  - آدرس DoH: `https://9.9.9.9/dns-query`
  - آدرس DoT: `tls://94.140.14.14`
- با «غیرفعال کردن»، تنظیمات قبلی هر اتصال برمی‌گردد.
- با بستن پنجره، برنامه در نوار بالا می‌ماند؛ با خروج (Quit)، DNS قبلی سیستم خودکار برمی‌گردد.
- اگر در این فاصله DNS اتصالی را دستی عوض کرده باشید، برنامه به آن دست نمی‌زند.

## دانلود

[آخرین نسخه را از اینجا بگیرید](https://github.com/Saber88607/Separ/releases/latest)، بازش کنید و آیکن Separ را روی پوشهٔ Applications بکشید. برنامه نزد اپل تأیید نشده است؛ بار اول یک بار بازش کنید و بعد در تنظیمات مک، بخش Privacy & Security، گزینهٔ **Open Anyway** را بزنید.

## ساخت

به Command Line Tools اپل نیاز دارد.

</div>

```bash
./scripts/build-app.sh   # خروجی: build/Separ.app
swift test               # تنظیمات شبکه را تغییر نمی‌دهد
SEPAR_TEST_SERVERS="tls://94.140.14.14" swift test   # تست با سرور واقعی
```

<div dir="rtl">

## محدودیت‌ها

- برای DoH/DoT، نام خود سرور یک بار با DNS معمولی شبکه پیدا می‌شود. اگر شبکه جواب جعلی بدهد، از آدرس IP همان سرور استفاده کنید.
- اگر هنگام فعال بودن برق برود، یک بار برنامه را باز کنید تا DNS قبلی برگردد؛ تا آن موقع با DoH/DoT اینترنت کار نمی‌کند.
- نمی‌شود یک آدرس معمولی و یک آدرس رمزنگاری‌شده را با هم وارد کرد.
- سرویس‌های VPN تغییر نمی‌کنند و VPN متصل ممکن است DNS خودش را استفاده کند.

## طرز کار DoH و DoT

macOS در تنظیمات معمولی DNS فقط IP می‌پذیرد. برای همین برنامه یک سرور DNS کوچک روی `127.0.0.1` اجرا می‌کند که فقط از همین مک در دسترس است و درخواست‌ها را رمزنگاری‌شده می‌فرستد. پیش از تغییر تنظیمات، سرور آزمایش می‌شود. اگر برنامه ناگهانی بسته شود، یک فرایند کمکی DNS قبلی را برمی‌گرداند.

## لایسنس

MIT

</div>

---

## English

Separ is a small open-source DNS switcher for macOS 13 and later. Pick a server and press the power button, in the window or from the menu bar. It accepts plain IPs, DoH (`https://…`) and DoT (`tls://…`). Closing the window keeps it in the menu bar; quitting restores your previous DNS. Switch between Persian and English from the globe button or the menu bar menu.

[Download the latest release](https://github.com/Saber88607/Separ/releases/latest) and drag Separ onto Applications. It is not notarized by Apple: open it once, then choose **Open Anyway** in System Settings → Privacy & Security.

Build with `./scripts/build-app.sh`, test with `swift test` (it never changes your network settings). MIT licensed.
