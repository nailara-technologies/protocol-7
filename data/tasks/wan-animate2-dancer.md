# wan 2.2 animate-2 + wan-dancer : local video models

the newest open wan weights [ checked on huggingface 2026-12-03 ] : wan
2.5 \ 2.6 \ 2.7 \ 3.0 are api only. owner : dancing psytrance elves are a
planned category.

## models [ apache-2.0 ]

- Wan-AI/Wan2.2-Animate-2-14B-Distilled-Diffusers : 45.9 GB [ transformer
  ~33 GB bf16 + umt5 text encoder ~11 GB + clip ] -- distilled : fewer steps
- Wan-AI/Wan2.2-Animate-2-14B : 82.5 GB [ bf16 + bf16 distillation ]
- Wan-AI/Wan-Dancer-14B : 85.7 GB [ global + local model 34.5 GB each,
  umt5, clip ] -- music to dance, minute-scale, hierarchical
  [ github Wan-Video/Wan-Dancer, arxiv 2607.09581, comfyui integration ]

## fit on this host

- rtx 3060 12 GB, 23 GB ram : 14B in bf16 does not fit -- needs fp8 \ gguf
  quantized transformers [ q4 ~8-9 GB ] plus cpu offload of umt5 \ clip,
  as the existing wan 2.2 setup does ; check community quants first
- disk : ext-xfs-data 57 GB free [ 93 % ] ; / is a wsl vhdx on /mnt/c -- its
  681 GB "free" is bounded by the real free space of /mnt/c. waits for the
  new ssd [ native linux move ], as LTX-2
- dancer pins old stacks [ torch 2.6 cu124, diffusers 0.34, flash_attn
  2.6.3, xfuser ] : its own venv, never the invoke one ; or the comfyui
  path if a quantized node exists
- every run takes the gpu lease like invoke-web [ a new lease owner or
  through invoke-web ] ; the memory gate applies

## order

1. animate-2 distilled : quantized, through the existing wan path
2. dancer : own venv \ comfyui, a short clip test with a psytrance track
3. both as render tree nodes ; ffmpeg zenka for the audio \ frame side

## open before download

- which quant exists [ fp8 e4m3, gguf q4 \ q5 ] and its vram at 480p
- whether invoke.ai or comfyui hosts it on this box ; the fetch-files \
  huggingface zenka downloads [ resumable ], never into ext-xfs-data

#,,,,,.,,,...,..,,...,,..,..,,,..,,.,,.,.,..,,..,,...,...,.,,,.,,,..,,..,,.,,,
#NSBZN4TEY7HOQ4ESXDJT7RJJ2DRD5347RVE7MUZ3LKMUWANCSFCOK534ECVJPQPQVPM5SCVLPXESK
#\\\|5KOUDQRFJ6JRHJZ3F47ZRCLQRJ3SMI43NEYV3YHYIBKT75ZQ2ZS \ / AMOS7 \ YOURUM ::
#\[7]X4BJY3HHYAGIJNYRRW5VC3G6FP5BLZX7GB5WP5PCCVZOHCMJXGAA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
