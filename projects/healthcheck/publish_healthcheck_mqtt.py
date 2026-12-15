#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["paho-mqtt"]
# ///
"""One-shot MQTT publisher for healthcheck.sh results, with Home Assistant
discovery. Reads a JSON blob on stdin (built by healthcheck.sh) and publishes
retained discovery configs plus state/attribute topics, then exits - this
runs once per healthcheck.sh invocation (cron, every 15min), not as a
long-lived daemon like white-noise-mqtt.py.
"""
import datetime
import json
import os
import sys
import time

import paho.mqtt.client as mqtt

BROKER = "localhost"
PORT = 1883
NODE = "homelab/healthcheck"

DEVICE = {
    "identifiers": ["homelab_healthcheck"],
    "name": "Homelab Healthcheck",
    "manufacturer": "homelab",
}


def binary_sensor(key, name, icon):
    return {
        "name": name,
        "unique_id": f"homelab_{key}",
        "object_id": f"homelab_{key}",
        "state_topic": f"{NODE}/{key}",
        "json_attributes_topic": f"{NODE}/{key}/attributes",
        "payload_on": "ON",
        "payload_off": "OFF",
        "device_class": "problem",
        "icon": icon,
        "device": DEVICE,
    }


def sensor(key, name, icon, unit=None, device_class=None):
    cfg = {
        "name": name,
        "unique_id": f"homelab_{key}",
        "object_id": f"homelab_{key}",
        "state_topic": f"{NODE}/{key}",
        "icon": icon,
        "device": DEVICE,
    }
    if unit:
        cfg["unit_of_measurement"] = unit
    if device_class:
        cfg["device_class"] = device_class
    return cfg


BINARY_SENSORS = {
    "docker": binary_sensor("docker", "Homelab Docker Containers", "mdi:docker"),
    "systemd": binary_sensor("systemd", "Homelab Systemd Units", "mdi:cog-outline"),
    "zfs": binary_sensor("zfs", "Homelab ZFS Pool", "mdi:harddisk"),
    "spotifyd": binary_sensor("spotifyd", "Homelab Spotifyd", "mdi:spotify"),
    # Its own tile rather than folding into "spotifyd" above: that one means
    # "the watchdog is unhappy", this one means "it is not discoverable right
    # now" - the state that stayed invisible for five days in Sept 2026.
    "spotifyd_advertising": binary_sensor(
        "spotifyd_advertising", "Homelab Spotifyd Connect Advertising", "mdi:cast-audio"
    ),
    # The wol Pi's spotifyd (`raspberrypi`, the bedroom speaker), watched from
    # xero: red if it is not advertising on the LAN, Spotify no longer lists
    # it, or its watchdogs keep restarting it. Added 2026-11-05 after it sat
    # disabled for two days with nothing on the board noticing.
    "pi_spotifyd": binary_sensor("pi_spotifyd", "Homelab Spotifyd (wol Pi)", "mdi:spotify"),
    # The white noise and volume MQTT bridges (wol Pi, plus xero's own volume
    # bridge): red when a retained `<node>/available` is offline or missing.
    # One tile for all three; its attributes say which. Added 2026-11-28.
    "audio_bridges": binary_sensor("audio_bridges", "Homelab Audio Bridges", "mdi:speaker-wireless"),
    # The AC entity being unusable in HA, whatever the cause. Deliberately
    # not a node-red/bridge tile: the bridge was green through both
    # 2026-09-11 outages while the entity was unusable for ~2h total.
    "miraie_ac": binary_sensor("miraie_ac", "Homelab MirAIe AC", "mdi:air-conditioner"),
    # The daily "AC keeps needing auto-fixes" alert. The tile above goes
    # green again after each fix, so without this one the alert raised
    # overall with nothing else red (2026-10-09).
    "miraie_ac_flapping": binary_sensor(
        "miraie_ac_flapping", "Homelab MirAIe AC Flapping", "mdi:air-conditioner"
    ),
    "power_watchdog": binary_sensor("power_watchdog", "Homelab Power Watchdog", "mdi:power-plug-off"),
    "overall": binary_sensor("overall", "Homelab Overall Status", "mdi:server"),
}

SENSORS = {
    "disk_root": sensor("disk_root", "Homelab Disk Usage (root)", "mdi:harddisk", unit="%"),
    "disk_datapool": sensor("disk_datapool", "Homelab Disk Usage (datapool)", "mdi:harddisk", unit="%"),
    "backup_vaultwarden_age": sensor(
        "backup_vaultwarden_age", "Vaultwarden Backup Age", "mdi:clock-alert-outline", unit="h"
    ),
    "backup_homeassistant_age": sensor(
        "backup_homeassistant_age", "Home Assistant Backup Age", "mdi:clock-alert-outline", unit="h"
    ),
    "spotifyd_restarts_24h": sensor(
        "spotifyd_restarts_24h", "Spotifyd Restarts (24h)", "mdi:restart-alert"
    ),
    "power_watchdog_down_minutes": sensor(
        "power_watchdog_down_minutes", "Power Watchdog Down Duration", "mdi:timer-alert-outline", unit="min"
    ),
    "last_check": sensor(
        "last_check", "Homelab Last Healthcheck", "mdi:calendar-check", device_class="timestamp"
    ),
}


def main():
    data = json.load(sys.stdin)

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="homelab-healthcheck-publisher")
    client.username_pw_set(os.environ["MQTT_USERNAME"], os.environ["MQTT_PASSWORD"])
    client.connect(BROKER, PORT, keepalive=10)
    client.loop_start()

    for key, cfg in BINARY_SENSORS.items():
        client.publish(f"homeassistant/binary_sensor/homelab_{key}/config", json.dumps(cfg), retain=True)
    for key, cfg in SENSORS.items():
        client.publish(f"homeassistant/sensor/homelab_{key}/config", json.dumps(cfg), retain=True)

    def pub_binary(key, is_problem, attrs):
        client.publish(f"{NODE}/{key}", "ON" if is_problem else "OFF", retain=True)
        client.publish(f"{NODE}/{key}/attributes", json.dumps(attrs), retain=True)

    def pub_sensor(key, value):
        if value is None:
            return
        client.publish(f"{NODE}/{key}", str(value), retain=True)

    pub_binary("docker", data["docker_problem"], {"bad_containers": data["docker_bad"]})
    pub_binary("systemd", data["systemd_problem"], {"failed_units": data["systemd_failed_text"]})
    pub_binary("zfs", not data["zfs_ok"], {"status": data["zfs_status"]})
    pub_binary(
        "spotifyd",
        data["spotifyd_problem"],
        {
            "stuck_now": data["spotifyd_stuck_now"],
            "restarts_24h": data["spotifyd_restarts_24h"],
            "listed_by_spotify": data.get("spotifyd_listed", True),
        },
    )
    pub_binary(
        "pi_spotifyd",
        data.get("pi_spotifyd_problem", False),
        {
            "advertising": data.get("pi_spotifyd_advertising"),
            "listed_by_spotify": data.get("pi_spotifyd_listed"),
            "restarts_24h": data.get("pi_spotifyd_restarts_24h"),
        },
    )
    pub_binary(
        "audio_bridges",
        data.get("audio_bridges_problem", False),
        data.get("audio_bridges_states", {}),
    )
    # device_class "problem": ON = problem, so invert - advertising is healthy.
    pub_binary(
        "spotifyd_advertising",
        not data["spotifyd_advertising"],
        {"advertising": data["spotifyd_advertising"]},
    )
    # device_class "problem": ON = problem, so invert - ok is healthy.
    pub_binary(
        "miraie_ac",
        not data["miraie_ac_ok"],
        {
            "watched": data.get("miraie_ac_watched", True),  # false = switched off for winter
            "unavailable_minutes": data["miraie_ac_unavailable_minutes"],
            # healthcheck.sh runs fix_miraie_ac.sh itself now, so a cured
            # outage never alerts - these are where it still shows.
            "autofixes_24h": data.get("miraie_ac_autofixes_24h"),
            "last_autofix": data.get("miraie_ac_last_autofix"),
        },
    )
    pub_binary(
        "miraie_ac_flapping",
        data.get("miraie_ac_flapping", False),
        {
            "autofixes_24h": data.get("miraie_ac_autofixes_24h"),
            "raised": data.get("miraie_ac_flap_raised"),
        },
    )
    pub_binary(
        "power_watchdog",
        data["power_on_battery"],
        {"down_minutes": data["power_down_minutes"]},
    )
    pub_binary("overall", data["overall_problem"], {"problems": data["problems"]})

    pub_sensor("disk_root", data["disk_root"])
    pub_sensor("disk_datapool", data["disk_datapool"])
    pub_sensor("backup_vaultwarden_age", data["backup_vw_age_hours"])
    pub_sensor("backup_homeassistant_age", data["backup_ha_age_hours"])
    pub_sensor("spotifyd_restarts_24h", data["spotifyd_restarts_24h"])
    pub_sensor("power_watchdog_down_minutes", data["power_down_minutes"])
    pub_sensor("last_check", datetime.datetime.now(datetime.timezone.utc).isoformat())

    time.sleep(0.5)  # let publishes flush before disconnecting
    client.loop_stop()
    client.disconnect()


if __name__ == "__main__":
    main()
