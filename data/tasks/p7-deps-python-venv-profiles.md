# p7-deps : python venv profiles [ whisper as the first ]

p7-deps knows `apt`, `cpan` and `assets` entries. a python environment had to be
built by hand on 2026-12-11 after the debian python moved 3.13 -> 3.14 and the old
venv [ python linked to /usr/bin/python ] lost all its packages.

## the entry type

a profile gets a `venv:` list, each entry :

- `path` : where the venv lives, `~<user>/...` resolved for the named user
  [ the whisper one is the desktop user's `~/whisper-cuda` ]
- `python` : a version pinned through uv-managed interpreters
  [ `uv python install`, `uv venv --python <v> --python-preference only-managed` ]
  -- never the system python, a debian upgrade must not break it
- `index` : an extra package index per package group [ the pytorch cuda wheels ]
- `packages` : names with version pins
- `check` : a python line that must succeed [ imports, cuda visible ]

install creates or completes the venv as that user [ never root-owned files in a
user's home ], check runs the `check` line. an existing venv on a python that no
longer exists is reported as broken and rebuilt only on install [ the old one moved
aside, removed after the check passes ].

## where it lives

- a shared module `AMOS7::deps::venv` [ data/lib-path/pm/AMOS7/deps/ ], shaped like
  `assets.pm` and `debp.pm` : `probe_venv` [ { label, ok, detail, pending } per entry ]
  and `install_venv`, used by bin/p7-deps check \ install.
- the same module serves the os-pkg zenka later : os-pkg picks a backend per os family
  through `AMOS7::deps::os_package` [ `os-pkg.backend` shows it, debian now ] -- a
  python environment is a second kind of backend next to the distribution one, so
  zenki can ask for their venv through `os-pkg.install` the way they ask for packages.

## further users

the same entry type covers the other python environments zenki run today, each
built by hand so far :

- invoke-web : invokeai in a miniconda env [ `~/miniconda3/envs/invokeai`, see
  src/invoke-web.init_code ] -- a uv venv with a pinned python does the same without
  conda, the env name stays configurable for existing installs
- the opencv zenka's python side [ inline python, its packages ], the inference
  servers of the coding \ models zenki where they need python packages
- an `env` field per entry for what the runtime needs [ the cuda library path of
  faster-whisper ], so the zenka reads it from the profile instead of each zenka
  carrying its own copy

## next level : wheels through osf-cache

[ data/md/design/OSF-CACHE-ZENKA.md ] -- python wheels have the same shape as .deb
files there : the package index already names each file's sha256 [ pypi's simple
index, the pytorch wheel index ], so a wheel is anchored without trusting the node
that serves it. the large ones [ torch with cuda, several GB per host and python
version ] come from the hosts that already hold them [ their uv cache ] instead of
the internet once per host. a per-type index reader for pypi next to the debian one.
the saving is reallocatable : space and transfer no longer spent on duplicate
environments become room for what adds capability -- another local model, a
second python version for a different engine.

## first profile : whisper

```
whisper:
  description: speech to text for transcripts [ whisper zenka ]
  apt: [ ffmpeg ]
  venv:
    - path: ~<system.AMOS-user>/whisper-cuda
      python: "3.13"
      groups:
        - index: https://download.pytorch.org/whl/cu128
          packages: [ torch, torchaudio ]
        - packages: [ openai-whisper, faster-whisper, "av<16", "httpx[socks]" ]
      check: import whisper, faster_whisper, torch ; assert torch.cuda.is_available()
```

notes from the live build :

- `av<16` : faster-whisper 1.2.1 passes `metadata_errors` to av.open, av 19 removed it
- `httpx[socks]` : the model download goes through a socks proxy when one is set
- faster-whisper [ ctranslate2 ] needs the venv's own cuda libraries on
  LD_LIBRARY_PATH : `<venv>/lib/python3.13/site-packages/nvidia/*/lib` -- the
  whisper zenka sets it for its child, p7-deps' check does the same
- uv is expected at /usr/local/bin/uv [ an apt or asset entry of its own if missing ]

#,,..,,.,,...,,..,...,.,,,.,,,.,.,...,,,.,,,.,..,,...,...,...,,.,,,,,,,.,,,..,
#77J3Y5JYZT5UXJ7XLEB2HMMCNUFMCXAXJGZ3GCGOXHPKOS5AZEJBF47VNFUZIY5KMRMAPT6S7IHOK
#\\\|ZKJK6OYZJM35N5WKH4KKHSR66P4AGMA5N7Q5J4LH35CCCGHHTWB \ / AMOS7 \ YOURUM ::
#\[7]NXXVXTTKS64GHUX44WHNNGKPXDHUOJZAUP52OKASPWJTOTITUMDY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
