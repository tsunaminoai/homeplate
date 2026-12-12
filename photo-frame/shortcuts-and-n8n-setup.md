# Mom's Inkplate photo frame

Replaces the Picsum download in **Display images (reTerminal radar + Inkplate)** with a photo collection that your mom adds to from the iPhone Photos share sheet. The firmware, the frame's image URL (`/webhook/display/inkplate.png`), the 20-minute battery cycle, and the radar branch are unchanged.

## Files

| File | What it is |
|---|---|
| `inkplate-photo-frame.n8n.json` | Updated workflow (51 nodes). Import over the existing one. |
| `build-workflow.py` | Generates the JSON from your original export, so changes stay reviewable as code. |
| `seed-frame.sh` | Bulk-loads a folder of photos before you wrap it. |

## How it works

```text
Photos → Share → "Send to Frame"  ──POST /webhook/frame/upload──►  check type/size
                                                                   → SHA-256 fingerprint (dedupe, file name)
                                                                   → save original
                                                                   → auto-orient, fit inside 1600×1200, pad white, PNG
                                                                   → save prepared copy → add to the front of the queue
Every 20 min: take next from a shuffled queue (no repeats until all are shown) → copy to display/inkplate.png
Frame wakes → GET display/inkplate.png (unchanged) → workflow notes which photo is actually on the wall
"Remove Frame Photo" → POST /webhook/frame/remove-current → drops the photo on the wall, publishes a replacement
GET /webhook/frame/status → counts, current/shown photo, last fetch time (for you)
```

Storage: `/share/n8n/frame/originals/<sha256>.jpg` and `/share/n8n/frame/ready/<sha256>.png`. Removal is a soft delete: files stay on disk, and uploading the same photo again re-adds it. The collection list and queue live in the workflow's static data.

## Install

1. Back up the current workflow (export it), then create the folders once. The file nodes do not create them:
   `mkdir -p /share/n8n/frame/originals /share/n8n/frame/ready`
2. In n8n, create a **Header Auth** credential named `Frame upload token`: Name `X-Frame-Token`, Value a long random string (`openssl rand -hex 24`). Keep the value in sops alongside your other secrets.
3. Deactivate the old workflow, import `inkplate-photo-frame.n8n.json`, select that credential on the three `Frame:` webhook nodes (the import carries a `REPLACE_ME` placeholder), and activate it. Importing creates a new workflow. Keep the old one off, since both register `display/inkplate.png`.
4. Seed it: `FRAME_URL=http://<n8n-host>:5678 FRAME_TOKEN=… ./seed-frame.sh ~/Pictures/for-mom`
5. Check it with `curl -H "X-Frame-Token: …" http://<n8n-host>:5678/webhook/frame/status`.

## The two Shortcuts (build on her phone, or build on yours and share via iCloud link)

Use the URL her phone will actually reach over the site-to-site link (IP or internal DNS name, not `.local`, which mDNS won't carry across sites).

### Send to Frame

Shortcut settings: **Show in Share Sheet** on. **Receive**: Images only. **If there's no input**: Stop and Respond.

1. **Repeat with Each** item in *Shortcut Input*
2. **Convert** *Repeat Item* to **JPEG** (this handles HEIC. Orientation is fixed on the server either way.)
3. **Get Contents of URL**: `http://<n8n-host>:5678/webhook/frame/upload`, Method **POST**, Header `X-Frame-Token` = token, Request Body **File** = *Converted Image*
4. **Get Dictionary Value** for key `error` in *Contents of URL*
5. **If** *Dictionary Value* **has any value** → **Show Alert** "The frame didn't accept a photo: *Dictionary Value*" → **Stop This Shortcut**. **End If**
6. **End Repeat**
7. **Show Notification**: "Sent to the frame. New photos show up first."

### Remove Frame Photo

1. **Show Alert** "Remove the photo that's on the frame right now?" (with Cancel)
2. **Get Contents of URL**: `http://<n8n-host>:5678/webhook/frame/remove-current`, Method **POST**, same header
3. **Get Dictionary Value** for key `message` → **Show Notification** *Dictionary Value*

Add this one to her Home Screen. It removes only the photo the frame last downloaded, so tapping it twice won't remove one she hasn't seen.

## What I tested

I ran the workflow on n8n 2.50.9 with GraphicsMagick 1.3.46 in a sandbox, using real HTTP calls against the published webhooks:

- Raw-body and multipart uploads, duplicate upload, non-image (400), wrong token (403)
- A JPEG stored landscape with EXIF orientation 6 comes out portrait, matching how the phone displays it, centered with white padding. Wide and small images are padded and not stretched (small ones are not enlarged).
- Rotation order and no repeats, newest upload first, frame fetch recorded as "shown"
- Remove: replacement published before the reply. A second tap is refused. Removing with nothing left gives a clean reply.
- A deleted prepared file is dropped from the collection, and the frame keeps its previous image
- Radar branch nodes carried over unchanged

## Known limits and things to check on real hardware

- **Not tested in your environment:** Home Assistant add-on paths and permissions, Shortcuts on a real iPhone (especially plain `http://` and very large Live Photos), and the actual Inkplate fetch over the site link. Do one end-to-end run with her phone on her Wi-Fi before wrapping it.
- **Timing:** a new photo appears within about 40 minutes (next 20-min publish plus next frame wake). A removed photo stays until the next wake.
- **Two requests at the same instant** can race on the workflow's static data. Sequential Shortcut uploads and human taps don't trigger this. Running seed scripts in parallel would.
- **Static data is the index.** If the workflow is deleted and re-imported, the list is lost but the files aren't. Re-run `seed-frame.sh` against `/share/n8n/frame/originals` to rebuild it (duplicates are skipped).
- Uploads only work where her phone can reach your n8n (her home Wi-Fi via the UniFi link).
- Remote firmware OTA on a sleeping frame is still a separate open item.
