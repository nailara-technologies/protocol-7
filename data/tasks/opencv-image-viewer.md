# viewer zenka : generic image viewer with attachable sessions

status : IDEA 2026-12-02 -- owner : generic, attachable, fast and native ; nothing built.
opencv is the first client, more zenki will attach [ invoke-web renders, vision-batch,
image-quality, character ring ]

## shape [ proposed ]

- own zenka `viewer` [ on-demand ], owns the native window [ gtk3 + cairo, as
  protocol-7-gtk3 ] -- clients never draw, they describe
- a client zenka ATTACHES a session : `viewer.attach <session-name>` -> session id
  - the session holds : an item list [ image path + its overlay ], the current index,
    a sort field, the client route for actions
  - overlay = native entries : rect x y w h, label, score, colour class ; free fields
    [ metrics, tags ] shown as a side panel
- client -> viewer : `viewer.session.set-items`, `.show <index>`, `.sort <field>`,
  `.overlay <index>` [ update one item ]
- viewer -> client : user actions routed back to the owning zenka by the session's
  route [ `opencv.viewer.action <session> <item> tag-set <tag-id>` ] -- the client
  decides what an action means, the viewer stays generic
- several sessions at once, one window per session or tabs [ open ]
- a session ends on detach, on client disconnect, or idle timeout via base.interval.next

## open

- window per session vs one window with tabs
- remote viewing later : the same session commands over a web surface [ httpd ]
- dark violet \ blue theme by default [ screen brightness ]

#,,,.,.,.,.,.,.,,,,,,,.,,,.,.,,..,,,,,,..,,..,..,,...,..,,...,,,,,,..,,,,,.,.,
#ESD2WA6TPQUXX6CV3LT5LXFSKCGTG3UCLQPKYACKAGTHUTPDJNPBOBONIENDICOGSUNJ2FMXUYOCS
#\\\|HWBIAFEWPGZ4C4MQH653RUFOPTGNGUC7BZP5EOBUSXX72EGZ3JU \ / AMOS7 \ YOURUM ::
#\[7]4RMXM25CGCUESMB5SZFH7I3IISVZHZ72VIPQM3IX4BTRL54TK4AA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
