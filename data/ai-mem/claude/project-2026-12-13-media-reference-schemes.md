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

**Why:** urls and paths stay out of commands, replies and logs ; the id is the address [ native ids direction ].
**How to apply:** build acquire: first [ acquire.play sends the reference, a resolve command answers mpv ], then index: as a generic registry [ `:` separates name and id, as in acquire: ].

#,,,,,...,,,.,,..,..,,.,.,..,,..,,..,,.,,,,..,..,,...,...,...,...,.,.,..,,,.,,
#7HYGR723VHJR6ULHGXJ27PGDYRVEQYEZTHKQUKNXBG4B2SFZJEXT3WIAYLDIJZX6E5FYYS2QEOYXM
#\\\|EOPQ2NHN65WOONKSBLA4XG5DLPSD366CIRLZ6Z2HPZQUHYO5HKJ \ / AMOS7 \ YOURUM ::
#\[7]VMB7RXNVZJXXU7JUPVJG7M5KKA4MBBZQKIXTABWKKPHFVVVV3MBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
