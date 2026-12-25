{ config, lib, pkgs, nixpkgs-ha, ... }:

let
  cfg = config.services.serverVoiceAssistant;

  haMatcher = pkgs.runCommand "ha-matcher-custom-component" { } ''
    mkdir -p $out/ha_matcher
    cp ${./ha-matcher}/__init__.py $out/ha_matcher/__init__.py
    cp ${./ha-matcher}/config_flow.py $out/ha_matcher/config_flow.py
    cp ${./ha-matcher}/manifest.json $out/ha_matcher/manifest.json
  '' // {
    domain = "ha_matcher";
    isHomeAssistantComponent = true;
  };

  generateTone = pkgs.writeShellScript "server-voice-generate-tone" ''
    exec ${pkgs.python3}/bin/python3 - <<'PY'
    import math
    import struct
    import wave

    with wave.open(${builtins.toJSON cfg.toneFile}, "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(48000)
        for sample in range(48000 * 2):
            value = int(14000 * math.sin(2 * math.pi * 440 * sample / 48000))
            wav.writeframesraw(struct.pack("<hh", value, value))
    PY
  '';

  playTone = pkgs.writeShellScript "server-voice-play-tone" ''
    exec ${pkgs.alsa-utils}/bin/aplay -D ${lib.escapeShellArg cfg.playbackDevice} ${cfg.toneFile}
  '';

  tvOn = pkgs.writeShellApplication {
    name = "server-tv-on";
    runtimeInputs = [ pkgs.openssh pkgs.util-linux ];
    text = ''
      tmp=$(mktemp)
      trap 'rm -f "$tmp"' EXIT
      if ! ssh \
        -i /var/lib/hass/.ssh/id_ed25519 \
        -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile=/var/lib/hass/.ssh/known_hosts \
        root@192.168.1.106 'kodi-send --action="CECActivateSource"' >"$tmp" 2>&1; then
        ${pkgs.util-linux}/bin/logger -t server-tv-on <"$tmp"
        cat "$tmp" >&2
        exit 1
      fi
    '';
  };

  tvOff = pkgs.writeShellApplication {
    name = "server-tv-off";
    runtimeInputs = [ pkgs.openssh pkgs.util-linux ];
    text = ''
      tmp=$(mktemp)
      trap 'rm -f "$tmp"' EXIT
      if ! ssh \
        -i /var/lib/hass/.ssh/id_ed25519 \
        -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile=/var/lib/hass/.ssh/known_hosts \
        root@192.168.1.106 'kodi-send --action="CECStandby"' >"$tmp" 2>&1; then
        ${pkgs.util-linux}/bin/logger -t server-tv-off <"$tmp"
        cat "$tmp" >&2
        exit 1
      fi
    '';
  };

  musicOn = pkgs.writeShellApplication {
    name = "server-music-on";
    runtimeInputs = [ pkgs.openssh pkgs.util-linux ];
    text = ''
      ssh -i /var/lib/hass/.ssh/id_ed25519 -o BatchMode=yes \
        -o StrictHostKeyChecking=accept-new \
        -o UserKnownHostsFile=/var/lib/hass/.ssh/known_hosts \
        root@192.168.1.106 \
        'kodi-send --action="RunScript(special://home/addons/plugin.yandex-music/service.py,radio,dashboard,onyourwave)"'
    '';
  };

  playJellyfinScript = pkgs.writeText "server-play-jellyfin.py" ''
    import difflib
    import json
    import pathlib
    import subprocess
    import sys
    import time
    import urllib.parse
    import urllib.request

    if len(sys.argv) != 2 or not sys.argv[1].strip():
        raise SystemExit("A Jellyfin title is required")
    title = sys.argv[1].strip()
    token = pathlib.Path("${config.sops.secrets.jellyfin_api_sleep.path}").read_text().strip()
    headers = {"X-Emby-Token": token}

    def get(path, params=None):
        query = urllib.parse.urlencode(params or {})
        url = "http://127.0.0.1:8096" + path + ("?" + query if query else "")
        with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=15) as response:
            return json.load(response)

    def normalize(value):
        return " ".join(value.casefold().replace("ё", "е").split())

    items = get("/Items", {"Recursive": "true", "IncludeItemTypes": "Movie,Series", "Fields": "Name,OriginalTitle", "Limit": "10000"}).get("Items", [])
    query = normalize(title)
    candidates = []
    for item in items:
        names = [item.get("Name", ""), item.get("OriginalTitle", "")]
        score = max(difflib.SequenceMatcher(None, query, normalize(name)).ratio() for name in names if name)
        candidates.append((score, item))
    candidates.sort(key=lambda pair: pair[0], reverse=True)
    if not candidates or candidates[0][0] < 0.62:
        raise SystemExit(f"Jellyfin item not found: {title}")
    score, item = candidates[0]
    item_id = item["Id"]
    if item.get("Type") == "Series":
        episodes = get(f"/Shows/{item_id}/Episodes", {"Limit": "1", "Fields": "MediaSources"}).get("Items", [])
        if not episodes:
            raise SystemExit(f"No episodes found for: {item.get('Name', title)}")
        item_id = episodes[0]["Id"]
    stream_url = "http://192.168.1.104:8096/Videos/" + urllib.parse.quote(item_id) + "/stream?Static=true&api_key=" + urllib.parse.quote(token)
    ssh = ["ssh", "-i", "/var/lib/hass/.ssh/id_ed25519", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", "-o", "UserKnownHostsFile=/var/lib/hass/.ssh/known_hosts", "root@192.168.1.106"]
    subprocess.run(ssh + ['kodi-send --action="CECActivateSource"'], check=True)
    time.sleep(3)
    kodi_command = 'kodi-send --action="PlayMedia(' + stream_url + ')"'
    subprocess.run(ssh + [kodi_command], check=True)
    print(f"Playing {item.get('Name', title)} ({score:.0%})")
  '';

  playJellyfin = pkgs.writeShellApplication {
    name = "server-play-jellyfin";
    runtimeInputs = [ pkgs.openssh pkgs.python3 ];
    text = ''
      exec ${pkgs.python3}/bin/python3 ${playJellyfinScript} "$@"
    '';
  };

  customSentencesRu = pkgs.writeText "server-voice-custom-sentences-ru.yaml" ''
    intents:
      TurnOnServerTv:
        data:
          - sentences:
              - "включи телевизор"
              - "включить телевизор"
              - "включи телек"
              - "включить телек"
              - "вылечим телевизор"
              - "вылечи телевизор"
      TurnOffServerTv:
        data:
          - sentences:
              - "выключи телевизор"
              - "выключить телевизор"
              - "выключим телевизор"
              - "выключите телевизор"
              - "выключи телек"
              - "выключить телек"
              - "выключите телек"
              - "выключите визу"
      PlayJellyfin:
        data:
          - sentences:
              - "поставь {title}"
              - "включи фильм {title}"
              - "включи сериал {title}"
            lists:
              title:
                wildcard: true
      StartServerMusic:
        data:
          - sentences:
              - "включи музыку"
              - "запусти музыку"
              - "включи яндекс музыку"
              - "запусти яндекс музыку"
      ServerSleep:
        data:
          - sentences:
              - "крепкий сон"
              - "крепко спи"
              - "крепко усни"
      ConfirmServerSleep:
        data:
          - sentences:
              - "да"
              - "конечно"
              - "подтверждаю"
      HassGetCurrentTime:
        data:
          - sentences:
              - "который час"
              - "которые час"
              - "который часы"
              - "сколько времени"
  '';

  eventHandler = pkgs.writers.writePython3Bin "server-voice-event-handler" {
    libraries = [
      pkgs.python313Packages.faster-whisper
      pkgs.python313Packages.wyoming
    ];
    flakeIgnore = [ "E501" "W503" ];
  } ''
    import asyncio
    import pathlib
    import subprocess
    import wave

    from faster_whisper import WhisperModel
    from wyoming.audio import AudioChunk, AudioStart, AudioStop
    from wyoming.client import AsyncClient
    from wyoming.wake import Detect, Detection

    model = WhisperModel("${cfg.whisperModel}", device="cpu", compute_type="int8")


    def speak(text):
        tts_file = pathlib.Path("/run/server-voice/response.wav")
        subprocess.run(
            [
                "${pkgs.piper-tts}/bin/piper",
                "-m", "${cfg.piperModel}",
                "-c", "${cfg.piperModel}.json",
                "-f", str(tts_file),
            ], input=text + "\\n", text=True, check=True
        )
        subprocess.run(
            ["${pkgs.alsa-utils}/bin/aplay", "-D", "${cfg.playbackDevice}",
             str(tts_file)], check=True
        )


    async def process_audio(audio_start, audio):
        sample = pathlib.Path("/run/server-voice/command.wav")
        with wave.open(str(sample), "wb") as wav:
            wav.setnchannels(audio_start.channels)
            wav.setsampwidth(audio_start.width)
            wav.setframerate(audio_start.rate)
            wav.writeframes(audio)
        segments, _ = model.transcribe(
            str(sample), language="ru", vad_filter=True
        )
        transcript = " ".join(
            segment.text.strip() for segment in segments
        ).strip()
        print(f"transcript: {transcript!r}", flush=True)
        if transcript.lower() == "тон":
            subprocess.run(["${playTone}"], check=True)
        else:
            speak("Я услышал: " + (transcript or "тишину"))


    async def main():
        while True:
            try:
                async with AsyncClient.from_uri("tcp://127.0.0.1:10500") as client:
                    await client.write_event(
                        Detect(names=["${cfg.wakeWord}"]).event()
                    )
                    audio = bytearray()
                    audio_start = None
                    while True:
                        event = await client.read_event()
                        if event is None:
                            break
                        if Detection.is_type(event.type):
                            print("wake word detected", flush=True)
                            audio_start = AudioStart(rate=16000, width=2, channels=1)
                            audio.clear()
                        elif AudioStart.is_type(event.type):
                            audio_start = AudioStart.from_event(event)
                            audio.clear()
                            print(
                                f"audio start: {audio_start.rate}Hz "
                                f"{audio_start.channels}ch",
                                flush=True,
                            )
                        elif AudioChunk.is_type(event.type):
                            audio.extend(AudioChunk.from_event(event).audio)
                            if len(audio) % 16384 == 0:
                                print(f"audio bytes: {len(audio)}", flush=True)
                            if (
                                audio_start is not None
                                and len(audio)
                                >= audio_start.rate * audio_start.width
                                * audio_start.channels * 5
                            ):
                                await process_audio(audio_start, audio)
                                break
                        elif AudioStop.is_type(event.type) and audio_start is not None:
                            await process_audio(audio_start, audio)
                            break
            except Exception as error:
                print(f"voice event handler disconnected: {error}", flush=True)
                await asyncio.sleep(2)

    asyncio.run(main())
  '';
in
{
  options.services.serverVoiceAssistant = {
    enable = lib.mkEnableOption "the local server voice assistant";

    wakeWord = lib.mkOption {
      type = lib.types.str;
      default = "hey_jarvis";
      description = "Temporary openWakeWord model name.";
    };

    captureDevice = lib.mkOption {
      type = lib.types.str;
      default = "plughw:1,0";
      description = "ALSA capture device.";
    };

    playbackDevice = lib.mkOption {
      type = lib.types.str;
      default = "plughw:1,0";
      description = "ALSA playback device.";
    };

    toneFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/server-voice/tone-440.wav";
      description = "WAV file played by the initial test scenario.";
    };

    piperModel = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/server-voice/models/ru_RU-dmitri-medium.onnx";
      description = "Path to the Piper ONNX voice model.";
    };

    whisperModel = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/server-voice/models/whisper-base";
      description = "Path to the local faster-whisper model directory.";
    };

    lva.enable = lib.mkEnableOption "Linux Voice Assistant Home Assistant satellite";

    servicesEnable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Run the local voice assistant services (packages remain installed when disabled).";
    };
  };

  config = lib.mkIf cfg.enable {
    # Bluetooth and Google Translate are not used by this voice setup.
    hardware.bluetooth.enable = false;

    assertions = [
      {
        assertion = cfg.wakeWord != "";
        message = "services.serverVoiceAssistant.wakeWord must not be empty";
      }
    ];

    users.users.server-voice = {
      isSystemUser = true;
      uid = 995;
      group = "server-voice";
      extraGroups = [ "audio" "pipewire" ];
      description = "Least-privilege voice assistant service user";
    };
    users.groups.server-voice = { };

    environment.systemPackages = with pkgs; [
      alsa-utils
      home-assistant
      piper-tts
      wyoming-openwakeword
      wyoming-satellite
      wyoming-faster-whisper
      wyoming-piper
      python313Packages.faster-whisper
    ];

    systemd.tmpfiles.rules = [
      "z /var/lib/hass 0770 hass hass - -"
      "d /var/lib/server-voice 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/models 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva 0750 server-voice server-voice - -"
      "Z /var/lib/server-voice/lva 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/wakewords 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/wakewords/downloaded 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/wakewords/custom 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/sounds 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/local 0750 server-voice server-voice - -"
      "Z /var/lib/server-voice/lva/local 0750 server-voice server-voice - -"
      "d /var/lib/server-voice/lva/local/external_wake_words 0750 server-voice server-voice - -"
      "Z /var/lib/server-voice/lva/local/external_wake_words 0750 server-voice server-voice - -"
    ];

    services.pipewire = lib.mkIf cfg.lva.enable {
      enable = true;
      systemWide = true;
      alsa.enable = true;
      pulse.enable = true;
    };

    virtualisation.docker.enable = lib.mkIf cfg.lva.enable true;
    virtualisation.oci-containers.backend = "docker";
    virtualisation.oci-containers.containers.linux-voice-assistant = lib.mkIf cfg.lva.enable {
      image = "ghcr.io/ohf-voice/linux-voice-assistant:latest";
      autoStart = true;
      extraOptions = [
        "--network=host"
        "--group-add=${toString config.users.groups.audio.gid}"
        "--group-add=${toString config.users.groups.pipewire.gid}"
      ];
      environment = {
        XDG_RUNTIME_DIR = "/run";
        PULSE_SERVER = "/run/pulse/native";
        PULSE_COOKIE = "DISABLED";
        CLIENT_NAME = "home-server";
        HOST = "127.0.0.1";
        PORT = "6053";
        ENABLE_ENCRYPTION = "1";
        AUDIO_INPUT_DEVICE = "Ryzen HD Audio Controller Analog Stereo";
        AUDIO_OUTPUT_DEVICE = "pulse";
        MUSIC_OUTPUT_DEVICE = "pulse";
        MIC_AUTO_GAIN = "1";
        MIC_NOISE_SUPPRESSION = "2";
      };
      user = "995:995";
      volumes = [
        "/run/pipewire:/run/pipewire"
        "/run/pulse:/run/pulse"
        "/var/lib/server-voice/lva:/app/configuration"
        "/var/lib/server-voice/lva/wakewords/downloaded:/app/wakewords/downloaded"
        "/var/lib/server-voice/lva/wakewords/custom:/app/wakewords/custom"
        "/var/lib/server-voice/lva/sounds:/app/sounds/custom"
        "/var/lib/server-voice/lva/local:/app/local"
        "/etc/localtime:/etc/localtime:ro"
      ];
      capabilities = { SYS_NICE = true; };
    };

    systemd.services."docker-linux-voice-assistant" = lib.mkIf cfg.lva.enable {
      after = [ "docker.service" "pipewire.service" "pipewire-pulse.service" ];
      wants = [ "docker.service" "pipewire.service" "pipewire-pulse.service" ];
      preStart = ''
        ${pkgs.coreutils}/bin/chown -R server-voice:server-voice /var/lib/server-voice/lva
        ${pkgs.coreutils}/bin/chmod -R a+rwX /var/lib/server-voice/lva
      '';
    };

    systemd.services.server-voice-tone = {
      description = "Generate the initial voice assistant test tone";
      wantedBy = [ "multi-user.target" ];
      before = [ "server-voice-satellite.service" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = generateTone;
        User = "server-voice";
        Group = "server-voice";
        StateDirectory = "server-voice";
      };
    };

    systemd.services.server-voice-whisper = {
      description = "Wyoming Faster Whisper STT";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.wyoming-faster-whisper}/bin/wyoming-faster-whisper --uri tcp://127.0.0.1:10300 --model small --data-dir /var/lib/server-voice/models --download-dir /var/lib/server-voice/models --language ru";
        Restart = "always";
        User = "server-voice";
        Group = "server-voice";
        NoNewPrivileges = true;
        ProtectHome = true;
        RuntimeDirectory = "server-voice-whisper";
        Environment = [
          "TMPDIR=/run/server-voice-whisper"
          "HF_HUB_DISABLE_XET=1"
        ];
      };
    };

    systemd.services.server-voice-piper = {
      description = "Wyoming Piper TTS";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.wyoming-piper}/bin/wyoming-piper --uri tcp://127.0.0.1:10200 --voice ${cfg.piperModel} --data-dir /var/lib/server-voice/models";
        Restart = "always";
        User = "server-voice";
        Group = "server-voice";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadOnlyPaths = [ cfg.piperModel "${cfg.piperModel}.json" ];
        RuntimeDirectory = "server-voice-piper";
        Environment = "TMPDIR=/run/server-voice-piper";
      };
    };

    systemd.services.server-voice-openwakeword = {
      description = "Local openWakeWord Wyoming service";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.wyoming-openwakeword}/bin/wyoming-openwakeword --uri tcp://127.0.0.1:10400 --debug";
        Restart = "on-failure";
        User = "server-voice";
        Group = "server-voice";
        SupplementaryGroups = [ "audio" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ "/var/lib/server-voice" ];
      };
    };

    systemd.services.server-voice-satellite = {
      description = "Local voice satellite for the server assistant";
      wantedBy = [ "multi-user.target" ];
      after = [ "server-voice-openwakeword.service" "server-voice-tone.service" ];
      wants = [ "server-voice-openwakeword.service" "server-voice-tone.service" ];
      serviceConfig = {
        ExecStart = ''
          ${pkgs.wyoming-satellite}/bin/wyoming-satellite \
            --uri tcp://127.0.0.1:10500 \
            --name server \
            --mic-command "${pkgs.alsa-utils}/bin/arecord -D ${cfg.captureDevice} -f S16_LE -c 1 -r 16000" \
            --mic-command-rate 16000 \
            --mic-command-width 2 \
            --mic-command-channels 1 \
            --wake-uri tcp://127.0.0.1:10400 \
            --wake-word-name ${lib.escapeShellArg cfg.wakeWord} \
            --debug
        '';
        Restart = "on-failure";
        User = "server-voice";
        Group = "server-voice";
        SupplementaryGroups = [ "audio" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ "/var/lib/server-voice" ];
      };
    };

    systemd.services.server-voice-event-handler = {
      description = "Handle voice wake-word events";
      wantedBy = [ "multi-user.target" ];
      after = [ "server-voice-satellite.service" ];
      wants = [ "server-voice-satellite.service" ];
      serviceConfig = {
        ExecStart = "${eventHandler}/bin/server-voice-event-handler";
        Restart = "always";
        User = "server-voice";
        Group = "server-voice";
        SupplementaryGroups = [ "audio" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        RuntimeDirectory = "server-voice";
      };
    };

    systemd.services.server-voice-openwakeword.enable = cfg.servicesEnable && !cfg.lva.enable;
    systemd.services.server-voice-satellite.enable = cfg.servicesEnable && !cfg.lva.enable;
    systemd.services.server-voice-event-handler.enable = cfg.servicesEnable && !cfg.lva.enable;
    systemd.services.server-voice-whisper.enable = cfg.servicesEnable;
    systemd.services.server-voice-piper.enable = cfg.servicesEnable;

    systemd.services.home-assistant = {
      preStart = ''
        install -d /var/lib/hass/custom_sentences/ru
        cp ${customSentencesRu} /var/lib/hass/custom_sentences/ru/server-voice.yaml
      '';
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
    };

    services.home-assistant = {
      package = (import nixpkgs-ha { system = pkgs.system; }).home-assistant;
      enable = true;
      openFirewall = false;
      extraComponents = [ "wyoming" ];
      customComponents = [ ];
      extraPackages = ps: [ ps.bleak-esphome ps.esphome-dashboard-api ];
      config = {
        homeassistant = {
          name = "server";
          unit_system = "metric";
        };
        default_config = { };
        ha_matcher = { };
        input_boolean.server_sleep_pending = {
          name = "Server sleep confirmation pending";
          initial = false;
        };
        timer.server_sleep_confirmation = {
          duration = "00:01:00";
        };
        shell_command.server_manual_sleep =
          "/run/current-system/sw/bin/sudo /run/current-system/sw/bin/systemctl start server-manual-sleep.service";
        shell_command.server_tv_on = "${tvOn}/bin/server-tv-on";
        shell_command.server_tv_off = "${tvOff}/bin/server-tv-off";
        shell_command.server_music_on = "${musicOn}/bin/server-music-on";
        shell_command.server_play_jellyfin = "${playJellyfin}/bin/server-play-jellyfin '{{ title }}'";
        template = [{
          switch = [{
            name = "Телевизор";
            unique_id = "server_tv";
            turn_on = [{ action = "shell_command.server_tv_on"; }];
            turn_off = [{ action = "shell_command.server_tv_off"; }];
            state = "{{ false }}";
          }];
        }];
        script.server_request_sleep = {
          alias = "Request server sleep";
          sequence = [
            { service = "input_boolean.turn_on"; target.entity_id = "input_boolean.server_sleep_pending"; }
            { service = "timer.start"; target.entity_id = "timer.server_sleep_confirmation"; }
          ];
        };
        script.server_confirm_sleep = {
          alias = "Confirm server sleep";
          sequence = [{
            choose = [{
              conditions = [{ condition = "state"; entity_id = "input_boolean.server_sleep_pending"; state = "on"; }];
              sequence = [
                { service = "input_boolean.turn_off"; target.entity_id = "input_boolean.server_sleep_pending"; }
                { service = "timer.cancel"; target.entity_id = "timer.server_sleep_confirmation"; }
                { service = "shell_command.server_manual_sleep"; }
              ];
            }];
          }];
        };
        conversation.intents = {
          ServerSleep = [ "крепкий сон" ];
          ConfirmServerSleep = [ "да" ];
          TurnOnServerTv = [ "включи телевизор" "включи телек" ];
          TurnOffServerTv = [ "выключи телевизор" "выключи телек" ];
          StartServerMusic = [ "включи музыку" "запусти музыку" "включи яндекс музыку" "запусти яндекс музыку" ];
        };
        automation = [{
          alias = "Expire server sleep confirmation";
          trigger = [{ platform = "event"; event_type = "timer.finished"; event_data.entity_id = "timer.server_sleep_confirmation"; }];
          action = [{ service = "input_boolean.turn_off"; target.entity_id = "input_boolean.server_sleep_pending"; }];
        }];
        intent_script = {
          TurnOnServerTv = {
            speech.text = "Включаю телевизор";
            action = [{ service = "shell_command.server_tv_on"; }];
          };
          TurnOffServerTv = {
            speech.text = "Выключаю телевизор";
            action = [{ service = "shell_command.server_tv_off"; }];
          };
          StartServerMusic = {
            speech.text = "Включаю музыку";
            action = [{ service = "shell_command.server_music_on"; }];
          };
          PlayJellyfin = {
            speech.text = "Ищу в медиатеке";
            action = [{
              service = "shell_command.server_play_jellyfin";
              data.title = "{{ title }}";
            }];
          };
          ServerSleep = {
            speech.text = "Усыпить сервер?";
            action = [{ service = "script.server_request_sleep"; }];
          };
          ConfirmServerSleep = {
            speech.text = "Усыпляю сервер";
            action = [{ service = "script.server_confirm_sleep"; }];
          };
        };
      };
    };
  };
}
