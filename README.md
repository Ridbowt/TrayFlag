# Ridbowt Tray Flag [![GitHub Release](https://img.shields.io/github/v/release/Ridbowt/TrayFlag?label=version)](https://github.com/Ridbowt/TrayFlag/releases)

[English](README.md) | [Русский](README.ru.md)

**Ridbowt Tray Flag** is a lightweight Windows IP geolocation tool that displays your current public IP address, geographic location, and country flag directly in the system tray.

Check your external IP address at a glance, see its approximate location, identify your network provider, and keep track of IP changes without opening a browser.

## 🌍 Features

- **Country Flag Indicator** — see your current country flag in the Windows system tray.
- **Public IP Checker** — quickly check your current public IP address.
- **IP Geolocation** — view your country, city, and network provider.
- **Cloudflare WARP Detection.** The application detects an active Cloudflare WARP connection and displays an additional indicator.
- **Automatic IP Checks** — periodically checks your public IP and refreshes location information.
- **IP Change Notifications** — optional sound alerts and notifications when your IP address or connection status changes.
- **Adaptive Checking** — reduces checking frequency while your computer is idle.
- **Quick Actions** — open Speedtest, check for DNS leaks, or view your IP details online.
- **Copy to Clipboard** — click the IP address, city, or provider in the context menu to copy it.
- **English and Russian** — choose your preferred interface language.
- **Portable Mode** — keep your settings and logs next to the executable.
- **Start with Windows** — launch Ridbowt Tray Flag automatically when you sign in.

Ridbowt Tray Flag comes as a single executable. No installation or additional resource files are required.

## 🚀 How to Use

1. Download `RidbowtTrayFlag.exe` from the [latest release](https://github.com/Ridbowt/TrayFlag/releases/latest).
2. Run the executable.
3. Wait for the initial IP and location detection.
4. Your country flag will appear in the Windows system tray.

**Mouse actions:**

| Action | Description |
|---|---|
| Left-click | Check your IP address now |
| Right-click | Open the context menu |

The context menu provides quick access to your IP information, settings, and online tools.

Click the IP address, city, or provider to copy the corresponding value.

## 🔑 IPinfo API Token (Recommended)

An IPinfo API token is optional, but recommended for more reliable geolocation requests.

Ridbowt Tray Flag uses IPinfo to retrieve detailed information about your public IP address, including your city and network provider.

Without a token, requests use IPinfo's shared public API allowance. Since this allowance is shared by users accessing the service from the same public IP address, rate limits may occasionally affect your requests.

Using your own token gives you an account-specific request allowance, depending on your IPinfo plan.

A free IPinfo account is sufficient to get started.

### 🔐 How to Get a Token

1. Visit [ipinfo.io](https://ipinfo.io/).
2. Create a free account or sign in.
3. Open your [IPinfo Dashboard](https://ipinfo.io/dashboard).
4. Copy your API access token.
5. Open Ridbowt Tray Flag settings.
6. Paste the token into the **IPinfo Token (optional)** field.
7. Click **OK** to save.

Your token is used only to retrieve IP information from IPinfo.

> **Privacy tip:** Keep your API token private. Never share it publicly or include it in screenshots.

### ⚠️ If Your Token Is Exposed

If you accidentally publish your API token or suspect that someone else has gained access to it:

1. Contact [IPinfo Support](https://ipinfo.io/support) and request a new token.
2. Once you receive the new token, replace the old one in Ridbowt Tray Flag settings.

According to IPinfo, new tokens in this situation are issued through their support team. [Source](https://community.ipinfo.io/t/generating-a-new-api-token/7236).

## ⚙️ Settings

Ridbowt Tray Flag offers a few simple options to customize its behavior:

| Setting | Description |
|---|---|
| Language | Choose English or Russian |
| Update Interval | Set how often your IP is checked (0 = off, 5–600 seconds) |
| Idle Threshold | Set the inactivity period before reducing check frequency (0–120 minutes) |
| IPinfo Token | Enter your optional API token |
| Sound Volume | Off, Low, Medium, or High |
| Balloon Notifications | Enable or disable notifications |
| Start with Windows | Launch the app when you sign in |
| Portable Mode | Store settings and logs beside the executable |

Changes are saved when you click **OK**.

## 🖼️ Screenshots

| | Tray Tooltip | |
|:---:|:---:|:---:|
| | ![Tray Tooltip](screenshots/en/00_RidbowtTrayFlag-tray-EN.png) | |
| Menu | Settings | About |
|:---:|:---:|:---:|
| ![Menu](screenshots/en/01_RidbowtTrayFlag-menu-EN.png) | ![Settings](screenshots/en/02_RidbowtTrayFlag-settings-EN.png) | ![About](screenshots/en/03_RidbowtTrayFlag-about-EN.png) |

## 🛠️ Building from Source

**Requirements:**

- Windows 10 or Windows 11 (64-bit)
- Lazarus IDE and Free Pascal Compiler
- PowerShell 7 or later

To build the application:

1. Clone or download this repository.
2. If necessary, update the paths to `fpcres.exe` and `lazbuild.exe` at the beginning of `BuildResources.ps1`.
3. Open PowerShell 7 in the project directory.
4. Run:

        .\BuildResources.ps1

The script prepares the required resources and builds `RidbowtTrayFlag.exe` in the project directory.

## 📦 Third-Party Resources

Ridbowt Tray Flag uses the following third-party resources:

- Inter Font — https://rsms.me/inter/
- Twemoji — https://github.com/jdecked/twemoji
- Country Flags — https://github.com/lipis/flag-icons
- Sound Effects — Universfield (Error 08, New notification 09) — https://pixabay.com/users/universfield-28281460/
- Application Icon — Magnific — https://www.flaticon.com/free-icon/place_449970

Third-party license files are included in the `LICENSES` directory.

## 📄 License

Ridbowt Tray Flag is licensed under the [MIT License](LICENSE).

## 🔎 Keywords

IP geolocation, geolocation tool, country flag, tray flag, IP flag checker, Windows tray IP, show my IP, current IP location, IP notifier, external IP tracker, public IP checker, country flag indicator.

Проверка IP-адреса, определение местоположения по IP, флаг страны в системном трее Windows.

## 📢 Connect

Stay updated and follow Ridbowt Tray Flag on Telegram:\
[Ridbowt Tray Flag Channel](https://t.me/trayflag) 📲