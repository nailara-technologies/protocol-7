---
name: media-reference-schemes
description: design 2026-12-13 : play by reference, never by url \ path : acquire:<key> and index:<name>:<id> \ global index:<id>, mpv resolves at load
metadata:
  type: project
---

owner direction 2026-12-13 : acquire.play should not send the page url to mpv. send a reference, mpv asks the owner to resolve it at load time.

- `acquire:<key>` : an acquired episode, acquire resolves it [ stored page_url -> yt-dlp stream ]
- `index:<name>:<id>` \ `index:<id>` : expansion after acquire : named custom indexes any script \ zenka registers, temporary ones too [ example : the videos in the rescue directory ] ; the index maps id -> path \ playable, so playing needs no path ; `index:<id>` without a name is global : searched in every registered index [ checksum ids rarely collide ], ambiguous -> the shared resolver reply naming the indexes ; the index part may also be the index's own id : `index:<index-id>:<item-id>` [ temporary \ unnamed indexes ; names lowercase words, ids uppercase base32, so the two never clash ]
- one resolver on the mpv side for every scheme, list \ play behave alike across collections

decided 2026-12-13 : resolving stays at load time through the thin p7-media lua on_load hook [ stream urls expire, queued \ snapshot entries keep the reference ] ; all resolving in perl, one scheme dispatcher [ acquire: built, index: next ] -- the hook never changes per scheme.

status 2026-12-13 late : BOTH LIVE and played end to end. acquire: [ rumble fallback rumble.com/v<id>, slugless ] , index: in the content zenka [ index-register \ -add \ -add-files \ -items \ -list \ -drop \ -resolve, chains + loop guard, ids = amos of the path ] e5c72c5415. open : indexes are in memory only [ lost on content restart ], 5 jupiter episodes without page url. after access.zenki changes : `p7c reload config` on the cube.

**Why:** urls and paths stay out of commands, replies and logs ; the id is the address [ native ids direction ].
**How to apply:** build acquire: first [ acquire.play sends the reference, a resolve command answers mpv ], then index: as a generic registry [ `:` separates name and id, as in acquire: ].

#,,,.,.,,,,..,..,,.,,,.,.,..,,,..,,..,,,,,.,,,..,,...,...,,,.,..,,.,.,,.,,,..,
#ZT2TSDHT4XLBR46UBCQKOSLXPQICS5TZZCKW6GSRTRG3Q7GPBPWSXENT22G74UMZB3YPSFPYM6TXS
#\\\|TQ34RP2L3WN3JLVIQK5ZIJQECB3E6RQNORDRIVB3EQ57BVYXSCX \ / AMOS7 \ YOURUM ::
#\[7]JGLYKIYUJRUDC3XHTNRY2N3OZC4LULMQEJLPSURMGXAKCBIPRIDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
