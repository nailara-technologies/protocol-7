---
name: suspend-cycle-work-check
description: hybrid sleep mode : suspend cycles with a wake alarm, ask for work, sleep again ; for hosts without wake on lan
metadata:
  type: project
---

Taeki 2026-12-20 : suspend cycles as a hybrid mode where wake on lan is not available :
wake by the rtc alarm, check whether there is work for this host, otherwise sleep again.

**Why:** a host stays cool and silent but remains part of the network, it answers later.

**How to apply:** builds on v7-zenki.host-suspend-cycle [ first live run 2026-12-20 :
reachable 13 s after the alarm, no zenka restarted ]. my proposals, not decided :
screen stays off and session locked on an alarm wake ; ask one always-on host ; announce
'asleep until x' so jobs wait and no alarm is raised ; delay through base.interval.next,
a known deadline sets the alarm ; user activity ends the mode ; longer cycles on battery,
no work when hot ; no network = sleep again after a short wait.
Taeki, same day : also for a solar powered host which is a comms hub at the same time.
proposals : store and forward, not live ; hosts announce their next awake window and
meet in it [ shared timetable on ntime ] ; cycle length follows battery and sun ; for
always reachable : a tiny listening board holds messages and wakes the larger host.
a test case for the planned link zenka.
Taeki, same day : the hubs could talk to lora devices. fits as the always listening
part : wake calls, short messages, sensor values, the timetable ; bulk data waits for the
shared awake window. limits : ~250 byte packets, 0.3 - 5 kbit\s, 1 % airtime on most eu
868 MHz channels. so binary messages, signature only at first contact, then a short
check code with a counter \ ntime against replayed wake calls. the link zenka must
accept slow, tiny, temporarily one-way routes.
Taeki : the lora device can also trigger wake on lan. ways : usb keyboard emulation [ one
laptop ], ethernet module sending the magic packet [ several hosts ] ; it checks sender and
counter before waking. alarm cycles remain the safety net.
open before any of it : is the screen locked at once on wake. see [[main-standby-disk-alternation]]

#,,.,,.,,,,..,,,.,,.,,.,.,,.,,.,,,..,,,,.,,.,,..,,...,...,..,,.,.,,,,,.,,,..,,
#W622QPAUR3GEK4CGPDF6JBQJQNKJBM5CNKSN6ITRD6J6L66H4LLFPL2HFFT5XJJFVUDUVXZJMM7A2
#\\\|KFEICLZXP5CO5PEVMNQAHUDTE5TMCEFZOO6YYCIAJOPH3IQ33T2 \ / AMOS7 \ YOURUM ::
#\[7]35HDDD5BDLGQW6GYGK6R4M5YG6NXS55LRZSVEYGHYBKYU674R6CA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
