# An old Amazon Echo as Sara's ears and voice

An old Echo hears you across the room much better than an iPad on the wall. With [echo-dot-assist](https://github.com/Gamer92000/echo-dot-assist) it works without Alexa and without Amazon's cloud: it listens for the wake word itself, and Sara does the rest.

- The Echo hears the wake word and streams your phrase to the iPad over the local network.
- Sara recognizes the speech **on the iPad**, answers, and shows the dialog on its screen.
- Her voice comes from the Echo, a Home Assistant speaker (such as a Yandex Station) or the iPad. You choose.
- After an answer you can go on without the wake word, and saying "Sara" interrupts her.

Tried on one Echo Dot 2nd gen (2016, model RS03QR).

> [!CAUTION]
> This unlocks the Echo and replaces its system software. It can brick the Echo, and it stops being an Alexa device. echo-dot-assist and the unlock are other people's projects, without a warranty. Read their instructions before you start.

## What you need

- An Echo from the list of [supported models](https://github.com/Gamer92000/echo-dot-assist#supported-echos). The model number is on the bottom.
- A Linux PC, for the installation only. A live USB stick works, a virtual machine does not. A Mac is not enough.
- A micro-USB cable that carries data (for the Echo Dot 2).
- An iPad with Sara that is always on. The Echo talks to one device at a time.

**Don't set the Echo up in the Alexa app and don't connect it to Wi-Fi before the installation.** An update from Amazon can close the hole that the unlock needs.

## 1. Install echo-dot-assist

1. Unlock the Echo by hand, as the XDA thread for your model says. For the Echo Dot 2 it is [this thread](https://xdaforums.com/t/unlock-root-twrp-unbrick-amazon-echo-dot-2nd-gen-2016-biscuit.4761416/), and [this page](https://github.com/Gamer92000/echo-dot-assist/blob/main/devices/biscuit/README.md) has the exact firmware file.
2. On the Linux PC, clone echo-dot-assist and run `scripts/setup.sh`. It goes step by step, waits for the unlock, joins the Echo to your Wi-Fi and blocks its way to Amazon. If it stops, run it again. Its guide: [Install and setup](https://github.com/Gamer92000/echo-dot-assist/wiki/Install-and-setup).
3. Keep a copy of `secrets/update.key` that the setup makes. With it you can manage the Echo over Wi-Fi later, without the cable.

## 2. Switch it to Wyoming

By default the Echo speaks Home Assistant's ESPHome protocol. Sara uses the simpler Wyoming one. With the Echo still on the cable:

```sh
adb pull /data/local/hassmic/hassmic.conf
```

Set these two lines in the file:

```sh
PROTO=wyoming
ARGS="-D"
```

Then put it back and restart the Echo:

```sh
adb push hassmic.conf /data/local/hassmic/hassmic.conf
adb shell chmod 644 /data/local/hassmic/hassmic.conf
adb reboot
```

`-D` keeps the microphone open while the Echo speaks. Without it you have to say the wake word again after each answer that the Echo reads.

## 3. Choose the wake word

The Echo wakes on "Alexa" out of the box. It opens its settings page at `http://<echo address>:28931`, where you can pick another word or add your own [microWakeWord](https://github.com/OHF-Voice/micro-wake-word) model, for example one trained on "Sara". See [Wake words](https://github.com/Gamer92000/echo-dot-assist/wiki/Wake-words). This repository has no "Sara" model for the Echo: the one inside the app has a different format.

Whatever word wakes the Echo, "Sara" is the one that interrupts her while she thinks or speaks.

## 4. Connect Sara

1. Give the Echo a fixed address in your router (a DHCP reservation).
2. On the iPad open Settings > Voice and enter it in *Echo address*. "Connected" appears below it.
3. In *Sara's voice comes from* choose who reads the answers: this device, the speaker or *Alexa (Echo)*.
4. Close the settings, say the wake word and a command: *"Sara, turn on the light"*. When she has answered, go on without the name: *"and in the hallway too"*.

While an Echo address is set, the iPad itself doesn't listen for the wake word, so the two don't compete for one phrase. The microphone button on the iPad still works. Clear the address to go back.

## Good to know

- How long the Echo listens after an answer is the same setting as for the iPad: Settings > Voice.
- At night the Echo stays silent too: Sara does what was said to it and answers in text on the iPad.
- "The washer is done" and other announcements also come from the Echo when it is chosen. If it is busy or offline, the iPad says them.
- The Wyoming connection has no password or encryption. Keep the Echo on a home network you trust, and don't open its ports to the internet.

## Troubleshooting

| Problem | What to check |
|---|---|
| Sara doesn't connect | The iPad and the Echo are on the same network, the address is right, `PROTO=wyoming` is set, and nothing else (such as Home Assistant's Wyoming integration) is connected to the Echo. |
| The Echo lights up, but Sara does nothing | Sara is open on the iPad, and speech recognition is allowed for her. |
| You have to say the wake word after every answer | `ARGS="-D"` is set and the Echo was restarted after that. The listening time after an answer is not 0. |
| The iPad doesn't react to "Sara" | That is intended while an Echo address is set. |
| The button on the Echo cut an answer, and the next one is silent | Say the wake word again. Interrupt with "Sara" instead of the button. |
