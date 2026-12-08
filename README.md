# Dispute-proof ePOD — OTP + photo + e-signature, stamped with GPS and time

Paper proof-of-delivery slips get lost, and then "it never arrived" is one person's word
against another's. This Flutter app replaces the slip with a **sealed delivery record**:
the OTP only the recipient was given, a photo of the goods at the door, the recipient's
finger signature, the GPS fix and the time. The POD is handed to the driver's own mail app
for the shipper, and every record lands in a **searchable, hash-chained archive** on the
phone.

Explainer site: **https://sreenivas-sadhu-prabhakara.github.io/dispute-proof-epod-otp-photo/** ·
part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/).

## What it does

- **Book a consignment** — tracking/AWB number, shipper and their email, consignee, address,
  contents, packages, declared value (integer paise/centavos), and the invoice, delivery
  challan or delivery receipt it travels against, with the consignor's GSTIN or TIN.
- **Recipient OTP** — six random digits from `Random.secure()`, shown **once** to send to the
  recipient from your own SMS/WhatsApp; only a salted SHA-256 (salt + tracking number + code)
  is stored. Five wrong tries lock it, it expires after three days, and it can be reissued.
  A right code is only spent when the delivery is sealed.
- **Capture at the door** — OTP check, 1–4 camera-only photos (hashed when taken), receiver's
  name and relation, condition (good / damaged / short), finger signature, GPS fix with
  accuracy, reading time and mock-location flag. Sealing is blocked until each piece is there
  **or its absence is explained** (no OTP → reason; no GPS → reason; damage → remarks).
- **Weaknesses are printed, not hidden** — OTP not verified, coarse (>100 m) or mock GPS, a
  fix more than 10 minutes from sealing, a receiver other than the consignee: each is shown
  before sealing and printed in a "Noted at the door" box on the POD.
- **Failed attempts** — not available, refused, wrong address, closed — sealed the same way;
  the consignment stays open for another attempt.
- **Hash chain** — each record's SHA-256 covers every field, each photo hash, the signature
  strokes, the consignment's booked details and the previous record's hash. *Verify archive*
  re-walks the chain and re-hashes every photo file, and names each record that no longer
  matches (edited field, broken link, deleted record, altered or missing photo, changed
  booking). Booked details cannot be edited once an attempt is sealed.
- **POD email** — subject `POD <tracking no.>: Delivered <local time>`, a plain-text summary, a
  standalone HTML POD (signature drawn inline as SVG, every photo's SHA-256 listed) and the
  photos as attachments, handed to the share sheet.
- **Search and export** — search by tracking number, names, phone, address, contents or
  invoice number; filter pending / attempted / delivered; CSV export (formula-safe).

## Who it's for

Last-mile couriers, 3PLs and distributors in India and the Philippines who run on paper POD
slips, and the drivers who carry them.

## The named rules it implements

| Rule | Where | What the app does |
| --- | --- | --- |
| CGST Rules 2017, rule 55 — delivery challan (India) | `lib/domain/shipment.dart`, `pod_document.dart` | POD references the tax invoice / delivery challan number and consignor GSTIN; GSTIN validated for shape and its mod-36 check character. The POD is not itself a challan or invoice. |
| Information Technology Act, 2000, sections 3A and 5 (India) | `pod_document.dart` (`legalNote`) | Finger signature kept as an electronic record of acceptance; the POD states it is **not** an electronic signature by a technique notified under section 3A (e.g. Aadhaar eSign). |
| BIR invoicing rules after the Ease of Paying Taxes Act, RA 11976 (Philippines) | `shipment.dart`, `pod_document.dart` | POD references the sales invoice / delivery receipt number and consignor TIN (shape check only: 9 digits + optional 3- or 5-digit branch code). What a delivery receipt must itself show: **check current BIR rules** — the app does not generate one. |
| Electronic Commerce Act of 2000, RA 8792 (Philippines) | `pod_document.dart` (`legalNote`) | POD describes the finger signature as an electronic signature in the Act's sense, without claiming it suffices for any particular purpose. |

## Install and run

Flutter 3.44 or newer (Dart 3.12).

```sh
flutter pub get
flutter run                 # on a connected phone or emulator

flutter test                # domain rules, tamper detection, documents, store, screens
flutter analyze

flutter build apk --release # Android
flutter build ios --release # iOS, on a Mac with Xcode
```

Layout: `lib/domain` is pure Dart (no Flutter import — enforced by
`test/domain_purity_test.dart`): `otp.dart`, `signature.dart`, `geo.dart`, `shipment.dart`,
`delivery.dart` (draft checklist, weaknesses, sealing), `archive.dart` (chain, verify,
search), `pod_document.dart` (HTML POD, email, CSV), `money.dart`. `lib/data` holds the
on-phone file store and the camera/GPS/share adapter; `lib/ui` the screens.

Dependencies, each doing something the app cannot do itself: `crypto` (SHA-256),
`image_picker` (camera), `geolocator` (GPS), `path_provider` (app storage folder),
`share_plus` (hand the POD to the mail app).

## Scope and accuracy — what it does NOT do

- **No server, no sync, no automatic email or SMS.** The app composes the POD email and the
  OTP message; you send them from your own apps and pick the recipient (the shipper's address
  is written into the message, because a share sheet cannot pre-fill it). The released Android
  app has no internet permission.
- **One phone.** The archive is a JSON file and a photo folder in the app's storage. Lose or
  wipe the phone and it is gone unless you exported it. Dispatcher and driver are assumed to
  use the same phone (or the dispatcher reads the OTP off it); there is no hand-off between
  devices.
- **Tamper-evident, not tamper-proof.** The hash chain makes edits detectable; it cannot stop
  someone deleting the whole archive or re-sealing a fresh one from scratch. The OTP is checked
  on the phone against a stored hash: it stops guessing at the door, not an insider with the
  phone's files.
- **Time and place are what the phone says.** The time is the phone's clock; the location is
  the platform's GPS reading, with the accuracy it reports. A mock location is flagged only
  when the platform reports it.
- **Not a legal e-signature or a tax document.** The finger signature is not Aadhaar eSign or
  a DSC. The POD is not a tax invoice, delivery challan or delivery receipt, and the app does
  not produce e-way bills or e-invoices. GSTIN is checksum-validated; PH TIN is shape-only.
- **Judgement calls made in this build:** six-digit OTP, five tries, three-day validity;
  "coarse" GPS is >100 m and "stale" is >10 minutes from sealing; a signature needs at least
  60 px of ink spanning 40 px; at most four photos per attempt, resized to 1600 px. All are
  constants in `lib/domain` and easy to change.
- **Not checked on real hardware in this build:** camera, GPS and share sheet are exercised
  through a fake in the widget tests; the platform calls follow the plugins' documented APIs.

MIT licence. Part of [Open MSME](https://sreenivas-sadhu-prabhakara.github.io/openmsme/) —
open-source tools for micro and small businesses in India and the Philippines.
