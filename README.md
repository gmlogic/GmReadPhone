# GM Read Phone

Personal Flutter app for analyzing Android phone history on your Pixel.

## Features

- Reads the full Android call log
- Shows raw history with name, phone, type, date, and duration
- Builds totals per phone number / contact
- Calculates incoming, outgoing, missed, and total talk time
- Filters by name or phone number, including Greek numbers stored with `+30`
- Merges the same phone number even if it appears in different stored formats
- Supports date range filters `from/to`
- Exports filtered `summary` and filtered full `history` to `CSV (;)` or `XLSX` in `Downloads`

## Exported CSV columns

- `display_name`
- `phone_number`
- `last_call_datetime`
- `first_call_datetime`
- `total_call_count`
- `incoming_call_count`
- `outgoing_call_count`
- `missed_call_count`
- `incoming_duration_seconds`
- `outgoing_duration_seconds`
- `total_duration_seconds`
- `incoming_duration_text`
- `outgoing_duration_text`
- `total_duration_text`

## Run

```bash
flutter run
```

## Main files

- `lib/main.dart`
- `android/app/src/main/AndroidManifest.xml`
- `android/app/src/main/kotlin/com/gm/readphone/gm_read_phone/MainActivity.kt`
