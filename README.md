# Bike Stats

A bare-bones iPhone ride screen for a bike with a Bluetooth power meter (built for the SoulCycle at-home bike's Stages meter). It connects directly over Bluetooth, the same way Zwift does. No browser, server or certificates needed.

**Ride screen:** live power, 60-second average power, distance (miles), speed (mph) and heart rate. Speed and distance are estimated from your watts and the rider weight set in ⚙︎.

**Heart rate:** tap the heart tile (or ♡ at the top) to connect. Works with any standard Bluetooth heart-rate source: Garmin watches with **Broadcast Heart Rate** turned on (on a Forerunner 165: hold UP → Health & Wellness → Wrist Heart Rate → Broadcast Heart Rate, then press START), and chest straps or arm bands from Garmin, Polar, Wahoo and others. Rides save average and max heart rate.

**Rides:** tap **New Ride**, name it, and tap **End Ride** to save it. **History** shows every ride (time, miles, avg/max watts, best 60 s, avg mph, kJ) plus all-time totals. Rides are saved on the iPhone, and a ride in progress survives closing the app.

The app is in [`ios/`](ios). The old web version is in [`web-archive/`](web-archive) (the exact last web version is also kept on the `web-v1` branch).

## Build and install on your iPhone

**You need:** a Mac with Xcode 16 or newer (free on the Mac App Store), a free Apple ID, your iPhone (iOS 17 or newer) and a USB cable for the first install.

1. **Get the code on your Mac.** In Terminal:

   ```
   git clone https://github.com/sastern/bike-stats.git ~/Documents/bike-stats-app
   ```

   (Or, if you already have `~/Documents/bike-stats`: `cd ~/Documents/bike-stats && git pull`.)

2. **Open the project:** double-click `ios/BikeStats.xcodeproj`.

3. **Add your Apple ID** (first time only): Xcode → **Settings → Accounts → +** → Apple ID.

4. **Set signing:** click **BikeStats** at the top of the left sidebar → the **BikeStats** target → **Signing & Capabilities** → **Team**: pick your name (Personal Team).
   If Xcode says the bundle identifier is unavailable, change `com.sastern.bikestats` to something unique, like `com.sastern.bikestats2`.

5. **Plug in your iPhone** and unlock it. Tap **Trust** if it asks.
   Then on the iPhone: **Settings → Privacy & Security → Developer Mode → On** (the phone restarts). The option only appears after the phone has been connected to Xcode once.

6. **Pick your iPhone** in the device menu at the top of Xcode (next to the ▶ button), then press **▶ Run**.

7. **First launch only:** if the iPhone says "Untrusted Developer", go to **Settings → General → VPN & Device Management** → your Apple ID → **Trust**. Then open Bike Stats.

8. **Ride:** close Zwift, pedal to wake the meter, tap **Connect** and pick the Stages meter (the left crank if two show up). Tap **Allow** when asked about Bluetooth. Next time, Connect finds the same meter automatically.

### The 7-day limit

With a free Apple ID, apps you install yourself stop opening after 7 days. To renew, plug in the phone, open the project and press **▶ Run** again. Your rides are kept. The paid Apple Developer Program ($99/year) makes installs last a year and allows TestFlight.

### If the project won't open

Make a fresh one and copy the code in:

1. Xcode → **File → New → Project → iOS → App**. Name: `BikeStats`, Interface: **SwiftUI**, Language: **Swift**, Storage: **None**.
2. Delete the `ContentView.swift` and `BikeStatsApp.swift` that Xcode made, then drag every `.swift` file from `ios/BikeStats/` into the project (tick **Copy items if needed**).
3. Target → **Info** tab → add a row: **Privacy - Bluetooth Always Usage Description** = `Bike Stats connects to your bike's power meter over Bluetooth.`
4. Set the deployment target to **iOS 17.0** and press ▶ Run.

## Files

| File | What it does |
| --- | --- |
| `SensorLink.swift` | Finds and connects to the power meter (Cycling Power 0x1818) and heart-rate source (Heart Rate 0x180D), reconnects when they drop out |
| `RideEngine.swift` | Speed and distance from power, 60 s average, rides, saving to the phone |
| `ContentView.swift` | The ride screen |
| `HistoryView.swift` | Past rides and totals |
| `Sheets.swift` | Connect, New Ride and Settings screens |
