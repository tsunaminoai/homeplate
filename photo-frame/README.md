# Mom's photo frame (HomePlate + n8n)

An Inkplate 13SPECTRA running this HomePlate fork, showing a rotating collection of
photos that Mom adds from the iPhone share sheet. Written 2026-12-12 for the person
who maintains it (you, later).

## What is deployed

| Piece | Where | Notes |
|---|---|---|
| Frame | hostname `homeplate-3054`, DHCP `192.168.2.210` on SSID `FalseBlue-IoT` | Battery, deep-sleeps 20 min between wakes. Reserve the DHCP lease in UniFi. |
| n8n | `192.168.2.66:5678` (HA, IoT-side address) | Serves `/webhook/display/inkplate.png`, takes uploads. Workflow: [inkplate-photo-frame.n8n.json](inkplate-photo-frame.n8n.json) |
| MQTT broker | `192.168.0.55:1883`, user `inkplate` | Password lives in HA (Settings → People → Users) and on the frame, not in this repo. |
| Photos | `/share/n8n/frame/originals/<sha256>.jpg`, `/share/n8n/frame/ready/<sha256>.png` | Rotation list lives in the n8n workflow's static data. |

Frame settings (portal or HA): Image URL `http://192.168.2.66:5678/webhook/display/inkplate.png`,
Default Activity `HomeAssistant`, Sleep Minutes `20`, Enable OTA `true`.

## How it works

```text
Mom: Photos → Share → "Send to Frame" → POST /webhook/frame/upload → resized/padded 1600x1200 PNG → queue front
n8n, every 20 min: pick next from shuffled queue → /share/n8n/display/inkplate.png
Frame, every wake: GET inkplate.png → SD card → render → sleep
Wake button:       GET inkplate.png?next=1 → server advances and returns the next photo
```

Setup of n8n, the credential, the two Shortcuts and seeding photos:
[shortcuts-and-n8n-setup.md](shortcuts-and-n8n-setup.md). Mom's instruction card:
[card-for-mom.md](card-for-mom.md). Bulk load: [seed-frame.sh](seed-frame.sh).

## Changes made in this fork for the gift

| Change | Where | Status |
|---|---|---|
| Wake button → next photo. A deep-sleep wake caused by the Wake button (EXT0) requests the image URL with `?next=1` appended. The stored Image URL is not modified. | `src/main.cpp` (`wakeButtonBoot`), `src/activity.cpp` | Boot reason `wake button` confirmed over MQTT. The `?next=1` URL and the server advancing have **not** been confirmed in a log yet. |
| Server side of `?next=1`: advances the shuffle queue, never repeats the current photo, ignores repeat requests within 60 s so the firmware's 3 retries can't skip photos, serves with `no-store`. | n8n nodes prefixed `Frame: ... (wake)` / `Frame: advance if requested` | Imported? Check that the workflow in n8n is this version. |
| Maintenance window: HA switch **Maintenance Window** (retained command). On the next wake the frame stays up for 10 min (`MAINTENANCE_WINDOW_SEC`) so OTA can be started, then clears the switch and its retained `/set` and sleeps. RAM-only, never stored in NVS. | `src/sleep.cpp`, `src/mqtt.cpp` (`mqttClearMaintenance`), `src/homeplate.h`, `src/config_manager.*` | Window opening confirmed in the serial log. |

Unchanged on purpose: the power button, the hold-Wake-at-power-on setup portal, SD fallback.

## Day-to-day

- **Add photos:** Mom uses the Shortcut. You can bulk load with `seed-frame.sh`.
- **Remove the photo on the wall:** Mom's *Remove Frame Photo* Shortcut. It only removes what the frame last downloaded. Files stay on disk.
- **Next photo now:** press the left (Wake) button once while the frame is asleep. Allow about a minute.
- **Status:** `curl -H "X-Frame-Token: …" http://192.168.2.66:5678/webhook/frame/status`
- **Change settings remotely:** HA → the HomePlate device. A sleeping frame applies retained changes at its next wake (up to 20 min).

## Changing the WiFi (taking it to Mom's)

1. Easiest: create the same SSID and password on her network so nothing changes.
2. Otherwise let it wake. It tries the saved network for 60 s, then opens the `HomePlate-Setup` access point for 15 min and shows its name on the screen. Join it from a phone, pick her network, save.
3. Missed the window or no screen change: hold the Wake button while powering on (a fresh boot only) to force the portal.
4. At her house the frame must still reach n8n (`:5678`) and the MQTT broker (`:1883`) over the site-to-site link. Image downloads work without MQTT; remote config and the maintenance window do not.
5. Reserve its DHCP lease in her UniFi so you can find it.

## OTA firmware updates — NOT yet working

State on 2026-12-12: the maintenance window opens, and the frame receives the OTA invitation
(UDP 3232 works) and logs `Start OTA updating sketch`, then fails with `Error[2]: Connect Failed`
at 0 %. The uploader (espota) times out with `No response from the ESP`.

Cause (very likely, not yet proven): the frame has to open a **TCP connection back to the
uploading machine** on port 8266 (`upload_flags --host_port=8266` in `platformio.ini`), and that
is blocked. Two layers to open:

1. The uploading host's own firewall (on `ereshkigal` the NET-02 default-deny policy only allows
   SSH unless a host adds ports).
2. UniFi inter-VLAN: IoT VLAN `192.168.2.0/24` (or just the frame) → uploader on TCP 8266.

Retry procedure once opened:
1. HA → turn **Maintenance Window** on while the frame sleeps.
2. After its next wake the serial log says `maintenance window open for 600 s`.
3. `pio run -e ota` with `upload_port` set to the frame's IP (not `.local`; mDNS doesn't cross VLANs).

Fallback that needs no inbound connection to your machine: the setup portal's **Update** menu
uploads firmware over HTTP (hold Wake at power-on, join `HomePlate-Setup`).

Until this works, plan on USB for firmware changes.

## Things that bit us

- **MQTT host `192.168.2.66:1883` resets connections** (accepts TCP, drops immediately), while `192.168.0.55:1883` works with the same login. Cause unresolved. The HA Mosquitto add-on's Network tab showed host port 1883 mapped to the container's 8883 (TLS) port and the plain port blank, which would explain it, but `0.55` working contradicts that if it is the same machine. The frame uses `192.168.0.55`; it needs an IoT → `192.168.0.55:1883` firewall allowance.
- **Broker logging is off** in the add-on (`log_type: []`). Set `error, warning, notice, information` when debugging.
- **Settings changed in HA never arrive while MQTT is down.** Use the portal (hold Wake at power-on).
- **Frame stuck in a boot loop after flashing** (`rst:0x10 RTCWDT_RTC_RST`, `mode:DOUT`, no app output). Fixed by unplugging and replugging USB. Do that before reflashing.
- **n8n sends no ETag**, so every wake re-downloads (~1.4 MB) and fully re-renders (~50 s awake).
- The hardware RTC can come up a year wrong after power loss; NTP corrects it immediately.
- `pio device monitor` looks for the `inkplate5` ELF by default; pass `-e inkplate13spectra` for exception decoding.

## Not yet verified

- `?next=1` in a real Wake-button boot log, and a different photo appearing.
- Mom's iPhone Shortcuts over plain `http://`, especially large HEIC/Live Photos.
- The frame reaching n8n and MQTT across her site link.
- OTA, as above.
