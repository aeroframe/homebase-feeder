# Homebase Feeder

Send the aircraft your ADS-B receiver already hears to your [Aeroframe](https://aerofra.me) account.

Homebase Feeder runs on a Raspberry Pi, or any Linux computer, that already has an SDR, an antenna, and a decoder (dump1090-fa, readsb, dump1090-mutability, or dump978-fa). Every few seconds it reads the decoder's `aircraft.json` and sends it to your organization in Aeroframe. In your account you can see whether each station is feeding, turn stations on and off, change their settings, and get their data as JSON or through the API.

It works like the FlightAware and Flightradar24 feeders, and runs alongside them. It doesn't install packages, change your decoder, or use the SDR itself. It only reads a file that's already there, and it only makes outgoing connections.

```
  antenna ─► SDR ─► dump1090 / readsb / dump978 ─► aircraft.json
                                                        │  read every 5 s
                                                        ▼
                                                 homebase-feeder ──HTTPS──► aerofra.me ─► your account, JSON, API
```

---

## Contents

- [Requirements](#requirements)
- [Install](#install)
- [Setup: signing the station in](#setup-signing-the-station-in)
- [Managing stations in your account](#managing-stations-in-your-account)
- [Your data: JSON and API](#your-data-json-and-api)
- [Commands](#commands)
- [Configuration file](#configuration-file)
- [Helpful tips](#helpful-tips)
- [Troubleshooting](#troubleshooting)
- [Security and privacy](#security-and-privacy)
- [Upgrading and uninstalling](#upgrading-and-uninstalling)
- [Development](#development)
- [License](#license)

---

## Requirements

**On the station**

- **Linux**: Raspberry Pi OS (Bullseye or Bookworm), Debian, Ubuntu, DietPi, Armbian, and so on. Any Raspberry Pi works, from a Pi Zero 2 W up; feeding uses almost no CPU.
- **Python 3.7 or newer.** It comes with Raspberry Pi OS and Debian. Homebase Feeder only uses the Python standard library, so there is nothing to `pip install`.
- **systemd** to run it as a service. Without systemd, you can run `homebase-feeder run` under your own supervisor.
- **A running decoder** that writes `aircraft.json`:

  | Decoder | Band | Where Homebase Feeder looks |
  |---|---|---|
  | readsb (ADS-B Exchange image, many custom builds) | 1090 MHz | `/run/readsb/aircraft.json` |
  | dump1090-fa (PiAware) | 1090 MHz | `/run/dump1090-fa/aircraft.json`, `http://127.0.0.1/skyaware/data/aircraft.json` |
  | dump1090-mutability (older Pi24 and community images) | 1090 MHz | `/run/dump1090-mutability/aircraft.json` |
  | tar1090 web interface | 1090 MHz | `http://127.0.0.1/tar1090/data/aircraft.json` |
  | dump1090 on its own web port (also Docker `ultrafeeder`) | 1090 MHz | `http://127.0.0.1:8080/data/aircraft.json` |
  | dump978-fa (SkyAware978) | 978 MHz UAT | `/run/skyaware978/aircraft.json`, `http://127.0.0.1/skyaware978/data/aircraft.json` |

  If your decoder writes somewhere else, give the path or URL with `--source` (see [tips](#custom-decoder-locations-and-docker)).
- **Outgoing HTTPS (port 443)** to `aerofra.me`. No inbound ports, port forwarding, or static IP are needed.

**In Aeroframe**

- An **organization** with **Homebase** added (Organization → Apps).
- To add stations, the **Manage feeders** permission (`homebase.feeders`). Owners have it, and so does the built-in Admin role. Anyone with Homebase access can view stations and their data.

---

## Install

On the station, as a user with `sudo`:

```bash
git clone https://github.com/aeroframe/homebase-feeder.git
cd homebase-feeder
sudo ./install.sh
```

The installer:

1. checks for Python 3.7+ (it doesn't install it),
2. adds an unprivileged system user, `homebase-feeder`,
3. copies the script to `/usr/local/bin/homebase-feeder` and the service to `/etc/systemd/system/homebase-feeder.service`,
4. starts setup (below).

**Without git:**

```bash
sudo bash -c "$(curl -fsSL https://raw.githubusercontent.com/aeroframe/homebase-feeder/main/install.sh)"
```

**Install only, set up later:** `sudo ./install.sh --no-setup`, then `sudo homebase-feeder setup`.

---

## Setup: signing the station in

`sudo homebase-feeder setup` takes about a minute:

1. **Decoders.** It finds your 1090 MHz decoder and, if you have one, your 978 MHz UAT decoder. It shows how many aircraft each one sees now.
2. **Antenna location (optional).** Setup asks whether to share where the antenna is. If you say yes, it uses the decoder's `receiver.json` or a location you type in. The location is used only to work out range and distances, and people in your organization with Homebase access can see it. Many stations are at someone's home, so nothing is shared unless you say yes. You can change your answer by running setup again; the account then forgets the location.
3. **Sign in.** Pick one:
   - **Sign in with your Aeroframe account** (recommended). Setup prints a link and a code:

     ```
       ────────────────────────────────────────────
       Approve this station in your Aeroframe account

       1. Open  https://aerofra.me/feeder
       2. Enter BCDF-GHJK
     ────────────────────────────────────────────
     ```

     Open the link on any phone or computer, sign in, check the station's details, and choose **Approve**. You can add it as a **new feeder** or as a **replacement** for one you already have (for example after a reinstall or a new SD card). A replacement keeps its name, settings, and history. Setup finishes on its own a few seconds after you approve. The code works for 15 minutes.
   - **Use a feeder key.** In your account, go to **Homebase → Feeders → Add a feeder**, then copy the key (`hbf_…`) and paste it into setup. You can also pass it directly:

     ```bash
     sudo homebase-feeder setup --key hbf_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
     ```
4. **Service.** Setup turns on and starts `homebase-feeder.service`, which also starts at boot.

The station appears in **Homebase → Feeders** as **Feeding** within a few seconds.

**Non-interactive setup** (Ansible, cloud-init, a fleet of stations): give the key and accept the defaults.

```bash
sudo ./install.sh --key hbf_… --yes
# or, after installing:
sudo homebase-feeder setup --key hbf_… --name "North hangar" --yes --share-location
```

With `--yes`, the antenna location isn't shared unless you add `--share-location` (or `--lat` and `--lon`).

---

## Managing stations in your account

Go to **Homebase → Feeders** on [aerofra.me](https://aerofra.me). An organization can have as many stations as it needs. Each one has its own key, status, settings, and history.

### Status

| Status | What it means | What to do |
|---|---|---|
| **Feeding** | Reports are arriving and at least one decoder is working. | Nothing. |
| **Receiver not responding** | The station is online, but it can't read any decoder: the decoder service stopped, the SDR was unplugged, or `aircraft.json` has stopped updating. | Check the decoder (`systemctl status dump1090-fa` or `readsb`) and the USB connection. |
| **Not communicating** | No report for 30 seconds, or 4 report intervals if that's longer. | Check power, the network, and `sudo systemctl status homebase-feeder`. |
| **Waiting for the station** | The feeder exists but has never reported. | Finish setup on the station. |
| **Turned off** | Someone turned it off in the account. | Turn it on when you want its data again. |

If a station has more than one decoder and only some of them are working, it still shows **Feeding**, with a note such as "1 of 2 decoders not responding". Each feeder's page lists every decoder with its last error.

### Turning a station on and off

Use **Turn off** or **Turn on** on the feeder's page. You don't need to touch the station. While a station is off, it checks in once a minute but sends no aircraft, and Aeroframe keeps none of its data. When you turn it back on, feeding resumes at the station's next check-in, within a minute.

### Settings

Changes reach the station with its next report. You don't need to restart anything.

- **Name** and **notes.**
- **Report every** 1–60 seconds. The default is 5.
- **Send 978 MHz UAT aircraft**: on or off.
- **Send MLAT positions**: on or off. MLAT positions come back to your decoder from networks such as FlightAware. Check that network's terms before you share them.
- **Antenna location**: from the receiver, or entered by hand.

### Keys, reinstalls, and removal

- **New key** makes a new key for the station and stops the old one at once. Run `sudo homebase-feeder setup --key <new key>` on the station.
- **Reinstalled a station?** Run setup and choose *It replaces a feeder I already have* when you approve it. The feeder keeps its history.
- **Remove feeder** deletes the feeder and its stats. The station's key stops working, and the station logs that its key isn't recognized.

Each feeder's page also shows its last 30 days: uptime, peak aircraft, messages decoded, and maximum range.

---

## Your data: JSON and API

Everyone in the organization with Homebase access can read the data.

**In the account:** each feeder's page has **View JSON** and **Download** buttons. For every station at once, use `https://aerofra.me/homebase/feeders/aircraft.json`.

**Through the API:** create an API key under **Developer → API keys**. It must be allowed to use **Homebase**; read access is enough. Then:

```bash
export AEROFRAME_API_KEY="upl_…"

# Every feeder and its status
curl https://aerofra.me/api/v1/homebase/feeders -H "Authorization: Bearer $AEROFRAME_API_KEY"

# One feeder's latest aircraft
curl https://aerofra.me/api/v1/homebase/feeders/12/aircraft -H "Authorization: Bearer $AEROFRAME_API_KEY"

# Everything all of your feeders hear now, each aircraft once
curl https://aerofra.me/api/v1/homebase/feeders/aircraft -H "Authorization: Bearer $AEROFRAME_API_KEY"

# Daily stats (uptime, peak aircraft, messages, range) for up to 90 days
curl "https://aerofra.me/api/v1/homebase/feeders/12/stats?days=30" -H "Authorization: Bearer $AEROFRAME_API_KEY"
```

The aircraft use the field names from dump1090's `aircraft.json`, so existing ADS-B tools understand them. Aeroframe adds `src` (`"1090"` or `"978"`) and `distance_nm` (from the antenna):

```json
{
  "feeder": { "id": 12, "name": "Hangar 3 roof", "status": { "state": "feeding", "label": "Feeding", "detail": "Last report 2 s ago · 41 aircraft" } },
  "received_at": "2026-12-10 15:04:05",
  "age_seconds": 2,
  "stale": false,
  "station": { "lat": 42.88, "lon": -85.52, "elevation_ft": 790, "source": "receiver" },
  "messages": 18233410,
  "count": 41,
  "positions": 37,
  "aircraft": [
    { "hex": "a1b2c3", "src": "1090", "flight": "N123AF", "alt_baro": 6000, "gs": 220.4, "track": 65.2,
      "lat": 42.71, "lon": -85.9, "seen_pos": 0.4, "seen": 0.1, "rssi": -18.3, "squawk": "4521", "distance_nm": 19.8 }
  ]
}
```

With API keys that have write access, you can also manage stations: `POST /homebase/feeders`, `PATCH /homebase/feeders/{id}` (for example `{"enabled": false}`), `POST /homebase/feeders/{id}/key`, and `DELETE /homebase/feeders/{id}`. The full reference is in Aeroframe Developer → Docs, under **Homebase Feeder**.

---

## Commands

| Command | What it does |
|---|---|
| `sudo homebase-feeder setup` | Finds decoders, signs in, saves the config, and starts the service. Run it again at any time; it keeps what still works. |
| `sudo homebase-feeder status` | Shows this station's state, the service, each decoder, and what your account sees. |
| `homebase-feeder detect` | Lists the decoders found on this computer and how many aircraft each one sees. |
| `homebase-feeder run` | Runs the feed loop in the foreground. The service runs this; you rarely need to. |
| `sudo homebase-feeder unlink` | Stops feeding and forgets this station's key. The feeder stays in your account until you remove it there. |
| `homebase-feeder --version` | Shows the version. |

Setup options: `--key`, `--name`, `--source PATH_OR_URL` (repeatable; prefix with `978:` for UAT), `--share-location` or `--no-share-location`, `--lat` and `--lon`, `--relink` (sign in again), `--redetect` (look for decoders again), `--no-start`, `--yes`, and `--server`.

Service control:

```bash
sudo systemctl status homebase-feeder      # running?
sudo journalctl -u homebase-feeder -f      # live log
sudo systemctl restart homebase-feeder     # restart
sudo systemctl reload homebase-feeder      # re-read the config without restarting
```

---

## Configuration file

`/etc/homebase-feeder/config.json`. Setup writes it. It can be read only by root and the `homebase-feeder` group, because it holds the key.

```json
{
  "server": "https://aerofra.me",
  "feeder_key": "hbf_…",
  "feeder_id": 12,
  "feeder_name": "Hangar 3 roof",
  "organization": "Example Aviation",
  "sources": [
    { "kind": "1090", "name": "dump1090-fa", "url": "/run/dump1090-fa/aircraft.json" },
    { "kind": "978",  "name": "dump978-fa",  "url": "/run/skyaware978/aircraft.json" }
  ],
  "share_location": true,
  "receiver": { "lat": 42.88, "lon": -85.52 }
}
```

- `sources`: the decoders to read, as file paths or `http://` URLs. If the list is empty, the service looks for decoders each time it starts.
- `share_location`: whether to send the antenna location. If it's `false`, no location is sent and the account forgets any location the station sent before. A location someone enters in the account is kept until they change it there.
- `receiver`: optional. It's only needed when your decoder doesn't report its location. A location you enter in the account takes priority over both.
- The report interval and the UAT and MLAT choices aren't in this file. They come from your account with every report.

After editing the file by hand, run `sudo systemctl reload homebase-feeder`.

---

## Helpful tips

### Running alongside FlightAware, Flightradar24, ADS-B Exchange, and others
Homebase Feeder only reads `aircraft.json`, so it runs next to `piaware`, `fr24feed`, the ADS-B Exchange feed, `mlat-client`, and the rest without any changes to them. Feeding several networks from one receiver is normal.

> **Flightradar24's Pi24 image with its built-in decoder** doesn't write `aircraft.json`. Install dump1090-fa or readsb as your decoder and point `fr24feed` at it as a `beast-tcp` receiver on `127.0.0.1:30005`. Both feeders then share it.

### Custom decoder locations and Docker
If setup doesn't find your decoder, look for the file:

```bash
ls /run/*/aircraft.json
curl -s http://127.0.0.1:8080/data/aircraft.json | head -c 200
```

Then pass the file to setup:

```bash
sudo homebase-feeder setup --redetect --source /run/readsb/aircraft.json --source 978:/run/skyaware978/aircraft.json
```

For Docker stacks (`sdr-enthusiasts/docker-adsb-ultrafeeder`, `docker-piaware`, `docker-dump978`), use the web port the container publishes, such as `http://127.0.0.1:8080/data/aircraft.json`. Or bind-mount the container's `/run/readsb` onto the host. Homebase Feeder runs on the host; it doesn't need to be inside the container.

### Bandwidth on metered connections (LTE, Starlink, satellite)
Reports are gzip-compressed. Expect about 1–2 KB per report for 20 aircraft and 5–8 KB for 100. At the default of one report every 5 seconds, a busy station uses roughly 3–6 MB an hour. To use less, set **Report every** to 15 or 30 seconds in the account. A turned-off station checks in once a minute and uses almost nothing.

### Getting more range (and seeing it)
Each feeder's page shows its range now and its best range each day. To improve it:
- Mount the antenna as high as possible, with a clear view of the horizon, and keep the coax short. Low-loss cable (LMR-400) or an SDR with an LNA mounted at the mast helps.
- Use a 1090 MHz bandpass filter near cell towers or FM transmitters.
- Set the gain on your decoder (for example `readsb --gain auto` or the PiAware gain settings), not in Homebase Feeder. Watch the station's message count and range for a day after each change.

### Keep the SD card healthy
Homebase Feeder writes nothing to the SD card while it runs. Its status file is in `/run`, which is in memory. The only file it writes to disk is the config, during setup.

### Fleets and several stations
Give each station its own feeder and name (for example "North hangar" and "Tower roof") so your account shows which one needs attention. To copy one SD card image to several stations, set them up before you clone the card, or run `setup --relink` on each copy so they don't share a key.

### The antenna's location
Distances and range need the antenna's location, and sharing it is your choice. To share it, run `sudo homebase-feeder setup --share-location`, or enter a location on the feeder's page in your account; you don't need to touch the station. If your decoder doesn't report its location (dump1090-fa reports it only when you've set one in PiAware), the location you enter in the account is the one used.

---

## Troubleshooting

**`sudo homebase-feeder status` is the first thing to run.** It shows the station's own view and the account's view together.

| Symptom | Likely cause and fix |
|---|---|
| Account shows **Receiver not responding** | The decoder isn't running or `aircraft.json` isn't updating. Run `systemctl status dump1090-fa` (or `readsb` or `dump978-fa`), then `homebase-feeder detect`. If the SDR was replugged, restart the decoder. |
| Account shows **Not communicating** | Check `sudo systemctl status homebase-feeder` and `sudo journalctl -u homebase-feeder -n 50`. Check the network and DNS with `curl -I https://aerofra.me`. |
| Log says *does not recognize this station's key* | The feeder was removed or given a new key in the account. Run `sudo homebase-feeder setup --relink`. |
| Log says *Homebase is not on for this organization* | An owner needs to add Homebase (Organization → Apps) or add a payment method (Billing). The station keeps retrying every 5 minutes and then resumes on its own. |
| Service stops right away with `status=78` | It isn't set up yet. Run `sudo homebase-feeder setup`. |
| Setup finds no decoder | See [Custom decoder locations and Docker](#custom-decoder-locations-and-docker). Confirm a decoder is running with `ls /run/*/aircraft.json`. |
| `permission denied reading aircraft.json` | The decoder writes the file without world-read permission. Add the user to the decoder's group (for example `sudo usermod -aG readsb homebase-feeder`), then restart the service. |
| `Cannot read /etc/homebase-feeder/config.json` | Run the command with `sudo`. |
| The code expired before you approved it | Run `sudo homebase-feeder setup` again for a new code. It works for 15 minutes. |
| You can't see **Approve** on the link | Your account needs the **Manage feeders** permission in that organization, and Homebase access. Check that the right organization is active (use the menu to switch). |

---

## Security and privacy

- **Outgoing connections only.** The station opens HTTPS connections to Aeroframe. Nothing listens on a port, and Aeroframe never connects to the station.
- **One key per station.** A feeder key (`hbf_…`) can only send reports for its own station and read that station's settings. It can't sign in to an account or call any other API. Aeroframe stores only a SHA-256 hash of it. Approving a station's sign-in code needs a signed-in person with the **Manage feeders** permission.
- **Unprivileged service.** The service runs as the `homebase-feeder` system user with systemd sandboxing: a read-only file system, no home directory access, and no new privileges.
- **What is sent:** the aircraft your decoders report (the `aircraft.json` fields), each decoder's health and message counters, the station's hostname, OS and board model, the Homebase Feeder version, and the antenna location, but only if you chose to share it. Nothing else on the station is read. If your hostname contains a name you'd rather not share (such as `toms-pi`), rename the station with `sudo hostnamectl set-hostname`.
- **Who can see it:** people in your organization with Homebase access, and API keys your organization creates. If your organization puts its feeders on the Homebase map (**Homebase → Feeders → Homebase map**), the aircraft they hear appear on your organization's map, 3D, and AR views. The data feeds only your account; it isn't shared with other organizations.
- **Retention.** Aeroframe keeps only each station's latest aircraft, replaced on every report and deleted after 30 days if the station stops reporting. Daily statistics hold counts, not positions, and are kept about 13 months. Removing a feeder deletes all of it. Organization owners get feeders in the organization export (Organization → Privacy).
- Approving a station, adding, changing, or removing a feeder, and new keys are written to your organization's audit log.

---

## Upgrading and uninstalling

**Upgrade:**

```bash
cd homebase-feeder
git pull
sudo ./install.sh --no-setup     # replaces the script and restarts the service; the config is kept
```

**Uninstall:**

```bash
sudo ./uninstall.sh              # removes the service and script, keeps /etc/homebase-feeder
sudo ./uninstall.sh --purge      # also removes the config (with the key) and the system user
```

Then remove the feeder in your account (**Homebase → Feeders → the feeder → Remove feeder**) so its key stops working. Your decoders aren't changed.

---

## Development

`homebase-feeder` is a single Python file with no dependencies. To run it against a local or staging Aeroframe server:

```bash
export HOMEBASE_FEEDER_CONFIG=$PWD/dev-config.json   # instead of /etc/homebase-feeder/config.json
export HOMEBASE_FEEDER_STATUS=$PWD/status.json       # instead of /run/homebase-feeder/status.json
export HOMEBASE_FEEDER_SERVER=https://aeroframe.ddev.site
export HOMEBASE_FEEDER_INSECURE=1                    # local self-signed certificates only
./homebase-feeder detect --source ./aircraft.json
./homebase-feeder run
```

The server side lives in `aeroframe-web` (`src/LineOps/Homebase/Feeder*.php`, `src/LineOps/Api/HomebaseFeederApi.php`, migration `089_homebase_feeders.sql`). The station's API is:

| Endpoint | Auth | Purpose |
|---|---|---|
| `POST /api/v1/homebase/feeder/pair` | none | Start signing in; returns `device_code`, `user_code`, and the link |
| `POST /api/v1/homebase/feeder/pair/token` | none | Poll with `device_code`: `202` pending, `200` with `feeder_key` |
| `GET /api/v1/homebase/feeder/config` | feeder key | Name, on/off, settings, and the account's view of the status |
| `POST /api/v1/homebase/feeder/report` | feeder key | The aircraft (gzip JSON); the answer has `enabled`, `interval`, and `settings` |

Please keep the script compatible with Python 3.7 (Raspberry Pi OS Buster), and don't add third-party dependencies.

---

## License

[MIT](LICENSE) © 2026 Aeroframe Aviation LLC.

Homebase Feeder isn't affiliated with FlightAware, Flightradar24, ADS-B Exchange, or the authors of dump1090, readsb, or dump978.
