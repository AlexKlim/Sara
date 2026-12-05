# Home Assistant

The Home Assistant side of Sara's home: blueprints, and the configuration they run with.
Sara works with any Home Assistant. These are what this home added on top.

## Blueprints

Import one with its button, or copy the file into `config/blueprints/<automation|script|template>/sara/`.
Names, messages and words are inputs, so a home can run them in its own language.
The Sonoff and DEVI blueprints list only devices of their model and find the entities through the device.

| Blueprint | What it does | |
|---|---|---|
| [Sonoff TRVZB weekly schedule](blueprints/script/sonoff_trvzb_schedule.yaml) | Script: writes a daily schedule into Sonoff TRVZB valves (Zigbee2MQTT) by room name, or turns it off | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fscript%2Fsonoff_trvzb_schedule.yaml) |
| [Radiator valves follow a room sensor](blueprints/automation/trv_room_temperature.yaml) | Sends a room sensor's temperature to valves that take an external temperature | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fautomation%2Ftrv_room_temperature.yaml) |
| [DEVI floor heating weekly schedule](blueprints/script/devi_floor_schedule.yaml) | Script: writes a weekly comfort schedule into DEVIreg Smart thermostats and waits for them to confirm it | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fscript%2Fdevi_floor_schedule.yaml) |
| [DEVI schedule write](blueprints/automation/devi_schedule_write.yaml) | The admin half of the DEVI script: publishes the week to the bridge | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fautomation%2Fdevi_schedule_write.yaml) |
| [DEVI weekly schedule as text](blueprints/template/devi_schedule_text.yaml) | Template sensor: a DEVI thermostat's mode, temperatures and week in plain words | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Ftemplate%2Fdevi_schedule_text.yaml) |
| [Keep a battery between two levels](blueprints/automation/battery_charge_window.yaml) | Charges a wall panel tablet between 40% and 80% with a smart plug | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fautomation%2Fbattery_charge_window.yaml) |
| [Announce a state change](blueprints/automation/announce_state.yaml) | A washer is done, a print failed, a door stays open: a phone notification and a spoken message | [![Import](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/create-link/?redirect=blueprint_import&blueprint_url=https%3A%2F%2Fgithub.com%2FAlexKlim%2FSara%2Fblob%2Fmain%2FHomeAssistant%2Fblueprints%2Fautomation%2Fannounce_state.yaml) |

## Configuration

[config/](config) holds this home's configuration with the blueprints in use, plus what is not a blueprint:

- `input_boolean.sara_listening`: the app listens for its wake word only while it is on.
- `script.create_list` with two `rest_command`s: Sara's user is not an admin, but can add a to-do list.
- Alice ([Yandex Smart Home](https://github.com/dext0r/yandex_smart_home)): exact TV volume over HDMI-CEC, the fridge as a device.
- Apple TV app scripts, the TV volume script, spoken "time left" for the washer and the printer.

Entity and device ids and addresses are examples.

## Sara's Home Assistant user

Give Sara its own user without admin rights. Everything above works for it: scripts and automations do what
needs an admin (`mqtt.publish`, adding an integration).

## DEVI bridge

[devi/climate_thermostat.json](devi/climate_thermostat.json) replaces the climate discovery template of
[ha-devi-mqtt](https://github.com/podpalch/ha-devi-mqtt) (`auto-discovery-templates/`):

- Mode commands go to `thermostat_preset` (off = OFF, heat = MANUAL), the mode is read from `select_control_mode`.
  Upstream sends them to a topic the bridge does not handle.
- `action_topic` from `binary_sensor_heating_state`, so the climate entity shows when it heats.

Restart the bridge to publish discovery again.
