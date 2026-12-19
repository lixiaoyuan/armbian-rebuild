# Parse LC_ALL=C pactl list sinks. Match the board sound node or ALSA card,
# independent of PipeWire profile and card index. Never pick an unrelated sink.
/^Sink #/ { name = "" }
$1 == "Name:" { name = $2 }
$1 == "Name:" || $1 == "alsa.card_name" || $1 == "api.alsa.card.name" || $1 == "device.bus_path" {
    if (!found && name != "" && tolower($0) ~ ("hdmi[-_ ]*" port "([^0-9]|$)")) {
        print name
        found = 1
    }
}
END { if (!found) exit 1 }
