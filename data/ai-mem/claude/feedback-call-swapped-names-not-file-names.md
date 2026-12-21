---
name: call-swapped-names-not-file-names
description: modules that base.swap_subs themselves [ base.chk-sum.{jha,amos,bmw,bmw384,elf,profile}.* -> chk-sum.* ] must be CALLED by the target name -- <[base.chk-sum.bmw...]> is the most common cause of undefined subroutine errors
metadata:
  type: feedback
---

2026-10-11 : kimi's nameserv.zone.checksum called `<[base.chk-sum.bmw.512.B32]>` [ the file name ] ; the module renames itself to chk-sum.bmw.* in base.chk-sum.bmw.pre_init, so after load the base. name is gone -> 'undefined value as subroutine reference' on every fresh start. I first "fixed" it by adding chk-sum to modules.load [ wrong, not needed ]. the user : omitting the base. prefix is the correct form, and the redundant prefix is the most common reason for undefined subroutine errors. same session fixed 8 more such calls in 7 files.

**Why:** file names keep `base.` so the modules load early with base in every zenka ; the swap moves them. calls by file name only work by accident [ before the swap, or via a deferred-stub alias ].

**How to apply:** before calling a `base.*` module, check whether its family swaps [ `grep -rn swap_subs src/*init_code src/*pre_init` ] and call the target name : `<[chk-sum.bmw.ctx]>`, `<[chk-sum.elf]>`. NOT swapped, stay `base.` : base.chk-sum.reference, base.chk-sum.from_substr. `subroutines.load-early` lists FILE names [ base.chk-sum.* is right there ]. tell kimi this in every dispatch touching checksums. an 'undefined value as subroutine reference' -> check for a swapped-prefix call first. SINCE 2026-10-11 `bin/format-code -c` flags these [ 'swapped name [ line N ] : <[old]> -> <[new]>' ; pairs from AMOS7::Protocol::P7Syntax p7_syntax__swap_pairs, shared with bin/dev/dep-graph ] -- the first full scan found 10 such calls in 9 files. related : [[use-format-code-not-perl-c]].

2026-11-23 : same family beyond checksums -- base.base32.encode is swapped to `<[base32.encode]>` [ owner fixed it in net piece 3 ]. any `base.<family>.*` call : check the swap first, format-code -c names it.

2026-12-20 : a swapped sub is NOT renewed by `reload source` : it compiles the new `v7-zenki.zenka.*`, but callers keep the old `zenka.*` until the pre_init swap runs again. it reports success, the old code stays active [ looked like a failed fix on azurum ]. after a change in src/v7-zenki.zenka.* : `p7c v7-zenki.reload source`, then `p7c v7-zenki.reload init` [ ran clean on two hosts, zenki kept running ], and check the effect, not the reload message.

#,,,,,,.,,..,,,,.,..,,.,.,.,,,,,,,,,,,,,.,.,.,..,,...,..,,,,.,,,.,,,,,.,.,,.,,
#ZGQ6G5BCB6UZFCUKCV2K64CID6ZZSSZHYOPGEBHY2JJ7GUBXU3K6RKXO6ULATAF5QZLLPI5VAK2J2
#\\\|YJUD26THTPOLRDEQI4WZII5IJO4LO7I5V75425J2O2QQYFI4R23 \ / AMOS7 \ YOURUM ::
#\[7]2SKRNGCBPCBW53AJP55PXDWB7IF2JCXT2ZL2OLTNCRGGWT626ICI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
