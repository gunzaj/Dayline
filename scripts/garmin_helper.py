#!/usr/bin/env python3
"""Dayline's Garmin Connect helper.

This is the only part of Dayline that talks to Garmin. It wraps the unofficial
`garminconnect` library (same login the community libraries use). The app starts
this script as a subprocess, passes tokens on stdin and reads one JSON object
from stdout. Tokens never touch the app's own state file: the Swift side keeps
them in the macOS Keychain and hands them back for every sync.

Commands:
    login                       stdin: {"email", "password", "mfa"?, "clientState"?}
    sync --days N               stdin: {"tokens": "<garmin_tokens.json contents>"}
    status                      no input

Tokens are passed on stdin and never written to the filesystem: the Swift side
keeps them in the macOS Keychain and hands them back for every sync.
"""

import argparse
import datetime as dt
import json
import sys
import traceback


def emit(payload):
    sys.stdout.write(json.dumps(payload, ensure_ascii=False))
    sys.stdout.write("\n")
    sys.stdout.flush()


def read_input():
    raw = sys.stdin.read()
    if not raw.strip():
        return {}
    try:
        return json.loads(raw)
    except Exception:
        return {}


def iso(ts):
    if ts is None:
        return None
    try:
        return dt.datetime.fromtimestamp(float(ts) / 1000.0).astimezone().isoformat()
    except Exception:
        return None


def num(value):
    try:
        return int(round(float(value)))
    except Exception:
        return None


def non_negative(value):
    """Garmin uses negative sentinels for "no reading" and "activity"."""
    n = num(value)
    return n if n is not None and n >= 0 else None


def series(raw, wanted_index=1):
    """Garmin returns arrays like [[timestamp, value, ...], ...]."""
    out = []
    if not isinstance(raw, list):
        return out
    for row in raw:
        if not isinstance(row, list) or len(row) <= wanted_index:
            continue
        t = iso(row[0])
        v = num(row[wanted_index])
        if t and v is not None:
            out.append((t, v))
    return out


def safe(label, fn, warnings):
    try:
        return fn()
    except Exception as exc:  # noqa: BLE001 - the helper degrades per endpoint
        warnings.append("%s: %s" % (label, str(exc)[:200]))
        return None


def fetch(tokens, days_back=0):
    from garminconnect import Garmin

    warnings = []
    client = Garmin()
    # garminconnect 0.3.x accepts the token JSON inline, so the Keychain
    # remains the only place credentials are stored on disk.
    client.login(tokens)

    today = dt.date.today()
    dates = [(today - dt.timedelta(days=i)).isoformat() for i in range(days_back, -1, -1)]
    samples = []
    daily_rows = []

    for cdate in dates:
        stats = safe("stats " + cdate, lambda: client.get_stats(cdate), warnings) or {}
        stress_data = safe("stress " + cdate, lambda: client.get_stress_data(cdate), warnings) or {}
        battery = safe("battery " + cdate, lambda: client.get_body_battery(cdate), warnings) or []
        heart = safe("heart " + cdate, lambda: client.get_heart_rates(cdate), warnings) or {}
        steps_data = safe("steps " + cdate, lambda: client.get_steps_data(cdate), warnings) or []
        sleep = safe("sleep " + cdate, lambda: client.get_sleep_data(cdate), warnings) or {}
        hrv = safe("hrv " + cdate, lambda: client.get_hrv_data(cdate), warnings) or {}

        # Garmin uses negative sentinels for "no reading" and "activity".
        # Averaging them would poison the day's numbers.
        stress_points = [(t, v) for t, v in series(stress_data.get("stressValuesArray")) if v >= 0]
        battery_points = []
        if isinstance(battery, list) and battery:
            day_battery = battery[0] if isinstance(battery[0], dict) else {}
            battery_points = [(t, v) for t, v in series(day_battery.get("bodyBatteryValuesArray")) if v >= 0]
        # `get_heart_rates` names the daily series `heartRateValues`; only the
        # stress and Body Battery payloads use the `*Array` suffix.
        heart_points = [(t, v) for t, v in series(heart.get("heartRateValues")) if v > 0]

        # Bucket everything into 15-minute slots: stress, Body Battery, heart rate.
        buckets = {}

        def bucket(t):
            stamp = buckets.get(t)
            if stamp is None:
                stamp = {"at": t}
                buckets[t] = stamp
            return stamp

        for t, v in stress_points:
            bucket(t)["stress"] = v
        for t, v in battery_points:
            bucket(t)["bodyBattery"] = v
        for t, v in heart_points:
            bucket(t)["heartRate"] = v

        # Steps are cumulative per bucket in Garmin's step data; keep the latest total.
        for row in steps_data:
            try:
                t = row.get("startGMT") or row.get("startTimeGMT")
                if not t:
                    continue
                if isinstance(t, str):
                    parsed = dt.datetime.fromisoformat(t.replace("Z", "+00:00")).astimezone()
                else:
                    continue
                key = parsed.replace(minute=(parsed.minute // 15) * 15, second=0, microsecond=0).isoformat()
                stamp = bucket(key)
                stamp["steps"] = num(row.get("steps"))
            except Exception:
                continue

        for stamp in sorted(buckets.values(), key=lambda item: item["at"]):
            samples.append(stamp)

        daily_sleep = sleep.get("dailySleepDTO") or {}
        sleep_scores = daily_sleep.get("sleepScores") or {}
        overall = sleep_scores.get("overall") or {}
        sleep_seconds = daily_sleep.get("sleepTimeSeconds")
        hrv_summary = hrv.get("hrvSummary") or {}

        daily_rows.append({
            "dayKey": cdate,
            "sleepScore": num(overall.get("value")),
            "sleepMinutes": num(sleep_seconds / 60.0) if sleep_seconds else None,
            "hrvStatus": hrv_summary.get("status"),
            # The first reading of the day is the value on waking.
            "bodyBatteryWake": battery_points[0][1] if battery_points else None,
            "restingHeartRate": non_negative(stats.get("restingHeartRate")),
            "stressAverage": non_negative(stats.get("averageStressLevel")),
            "bodyBatteryEnd": non_negative(stats.get("bodyBatteryMostRecentValue")),
            "steps": non_negative(stats.get("totalSteps")),
        })

    # Return the in-memory session: the library refreshes tokens during the
    # run, and the Keychain copy should carry those refreshed tokens forward.
    try:
        updated_tokens = client.client.dumps()
    except Exception:
        updated_tokens = tokens
    last_sync = None
    try:
        last_sync = client.get_sync_timestamp()
    except Exception:
        pass
    return {
        "ok": True,
        "tokens": updated_tokens,
        "samples": samples,
        "daily": daily_rows,
        "fetchedAt": dt.datetime.now().astimezone().isoformat(),
        "lastDeviceSync": str(last_sync) if last_sync else None,
        "warnings": warnings[:8],
    }


def cmd_login(args):
    payload = read_input()
    email = payload.get("email") or ""
    password = payload.get("password") or ""
    mfa = payload.get("mfa") or ""
    client_state = payload.get("clientState") or None

    if not email:
        emit({"ok": False, "error": "Enter your Garmin email in Settings.", "errorCode": "missing_email"})
        return 0
    if not password and not mfa:
        emit({"ok": False, "error": "Enter your Garmin password.", "errorCode": "missing_password"})
        return 0

    try:
        from garminconnect import Garmin
    except Exception as exc:  # noqa: BLE001
        emit({
            "ok": False,
            "error": "The Garmin helper is not installed. Run scripts/setup-garmin.sh once.",
            "errorCode": "dependency_missing",
            "detail": str(exc),
        })
        return 0

    try:
        if mfa and client_state:
            # The Swift side carries clientState as an opaque JSON string.
            if isinstance(client_state, str):
                client_state = json.loads(client_state)
            client = Garmin()
            client.resume_login(client_state, mfa)
        else:
            client = Garmin(email, password, return_on_mfa=True)
            status, state = client.login()
            if status == "needs_mfa":
                if not isinstance(state, str):
                    state = json.dumps(state)
                emit({"ok": False, "needMFA": True, "clientState": state})
                return 0
        # garminconnect 0.3.x has no Garmin.dump_tokens(); the session lives on
        # the inner client. The Keychain stays the only place tokens are kept.
        tokens = client.client.dumps()
        emit({"ok": True, "tokens": tokens, "displayName": _display_name(client)})
        return 0
    except Exception as exc:  # noqa: BLE001
        emit({"ok": False, "error": _login_error(exc), "errorCode": "login_failed",
              "detail": traceback.format_exc(limit=2)[-800:]})
        return 0


def _display_name(client):
    try:
        return client.get_full_name()
    except Exception:
        return None


def _login_error(exc):
    text = str(exc)
    lowered = text.lower()
    if "mfa" in lowered or "two" in lowered or "verification" in lowered:
        return "Garmin asked for a verification code. Try again and enter the code when asked."
    if "401" in text or "unauthorized" in lowered or "credentials" in lowered:
        return "Garmin rejected the email or password."
    if "429" in text or "rate" in lowered:
        return "Garmin is rate limiting logins. Wait a few minutes and try again."
    return "Garmin login failed: " + text[:240]


def cmd_sync(args):
    payload = read_input()
    tokens = payload.get("tokens") or ""
    try:
        from garminconnect import Garmin  # noqa: F401
    except Exception as exc:  # noqa: BLE001
        emit({
            "ok": False,
            "error": "The Garmin helper is not installed. Run scripts/setup-garmin.sh once.",
            "errorCode": "dependency_missing",
            "detail": str(exc),
        })
        return 0
    if not tokens:
        emit({"ok": False, "error": "Not signed in to Garmin.", "errorCode": "no_tokens"})
        return 0

    # Tokens are passed inline, so nothing is written to the filesystem.
    try:
        emit(fetch(tokens, days_back=args.days))
        return 0
    except Exception as exc:  # noqa: BLE001
        emit({
            "ok": False,
            "error": "Garmin sync failed: " + str(exc)[:300],
            "errorCode": "sync_failed",
            "detail": traceback.format_exc(limit=2)[-800:],
        })
        return 0


def cmd_status(args):
    try:
        import garminconnect  # noqa: F401
        emit({"ok": True, "dependency": "installed", "python": sys.version.split()[0]})
    except Exception as exc:  # noqa: BLE001
        emit({"ok": False, "dependency": "missing", "python": sys.version.split()[0],
              "error": str(exc)})
    return 0


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=["login", "sync", "status"])
    parser.add_argument("--days", type=int, default=0)
    args = parser.parse_args()
    if args.command == "login":
        return cmd_login(args)
    if args.command == "sync":
        return cmd_sync(args)
    return cmd_status(args)


if __name__ == "__main__":
    sys.exit(main())
