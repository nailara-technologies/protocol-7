# web ui rolling sessions

owner decision : 2026-12-04.

## built

- ui sessions use a 93600-second [ 26-hour ] rolling lease. renewal rotates
  the token and starts the next lease ; no absolute maximum applies by
  default.
- `idle_timeout_seconds` and `max_age_seconds` are optional. zero, a
  negative value, or an absent key disables the bound ; a positive value
  enables it. lease ttl and overlap remain bounded.
- `max_expires_at_epoch = 0` means no absolute expiry. renewal and cookie
  max-age then follow the lease expiry.
- rotation leaves the previous session's successor hash, user and rotation
  time in its record. expired records are the tombstones and use the existing
  `prune_after_epochs` retention.
- the old token still works during overlap. presenting it after overlap
  revokes every active successor, returns 401 with `session_reused`, and logs
  the user and peer through `base.logs`. this applies to login, status,
  activity, bearer and renewal verification responses.
- the jobsite countdown appears only in the lease's last 15 minutes. token
  reuse opens the auth overlay with
  `sitzung widerrufen : token doppelt verwendet`.
- `bin/dev/tests/web-ui-rolling-session-test.pl` covers rolling renewal,
  overlap, chain revocation, persistent and pruned tombstones, lease expiry,
  and both optional bounds. the older ui-session test now expects chain
  revocation after overlap.

## open

- no general security-notify path is loaded in the web or httpd zenki. the
  existing `plugin.web.jobs.events.notify` only signals job changes, so no
  additional notification is raised ; the reuse alert is logged.
- deployment still needs the usual module reload or zenka restart. existing
  browsers renew into the rolling lease on their next renewal.

#,,..,,..,,.,,.,.,...,.,,,,..,,,,,.,,,..,,,.,,..,,...,...,,,,,...,...,.,.,,,,,
#DDY4UCULKCAZ34C7FV7FQ6LXTPGKDH3O7XQNAKXFYU2XXPWTVQVVM6EQYF2TNHOHYH3NLS6FG5UPW
#\\\|3NSRNHBEOQ77M7M6KJIEFPSOY4GKGK74DLEJRXZH6UIXJQU5DVT \ / AMOS7 \ YOURUM ::
#\[7]V2RXDMRSFLTGLVHZD2Z56RDFH7PX32RENEPKDOI5INRW25JPEADA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
