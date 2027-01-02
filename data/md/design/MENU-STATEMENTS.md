# menus signed by the zenka that made them

[ Taeki 2027-01-02 ] a menu is signed by the zenka that generated it, so the route it
appeared over becomes irrelevant. design only, nothing of it is built.

## today

the menu trusts the route : `menu-update-notify <provider>` names a zenka, the menu
fetches `<provider>.get-provider-data` over the cube. the name comes from the caller,
the access list decides who may call. over a second cube, a mirror or a relay that
no longer says who made the entries.

## what is signed

a statement as in SIGNED-STATEMENTS.md, one label more, no new format. bound in it :

- the entries : key, label, type, command, arguments
- who made it : zenka, AMOS user, host key
- when, and until when. a newer one replaces the older, the older never comes back
- for whom it is meant : one host, a group, all

the signer is the key of the zenka, vouched for by its host, and the host by the root
[ ZENKA-IDENTITY-COMPONENT.md layers 1 + 2 ]. so a menu needs no list of its own of
trusted providers, it follows the same chain as the hosts.

## a signature says who, never what is allowed

- a click runs with the rights of the one who clicks, checked where the command
  arrives. a signed entry brings no right along
- an entry leads only to commands of the zenka that signed it. an entry for another
  zenka is shown as such, or comes from that one
- a program for the shell is never taken from a menu of another host, signed or not
- the label is the word of the signer : what is shown beside it, host and zenka, comes
  from the verified signature and not from the text

## the click as the way back

the click answers with the id of the statement and the key of the entry, not with a
command line. the zenka looks up what it offered : nothing on the way can change the
command, and an entry that is no longer valid is refused there. where it matters, the
click is signed too, by the session key of the user, or with a touch of the token.

## the same for questions

a pending question is a menu with an answer. `answer-to` then needs no check of its
form : the answer goes to the signer. and the question of `authorization` can appear on
any desktop of the user, not only on the host that has it.

## order

1. id + entry key instead of a command line, still unsigned, inside one cube
2. a key per zenka. today all zenki of a host share the user `protocol-7` : whoever
   can read one key file can read all. so the key is made by v7-zenki at the start,
   handed over like the cube key, in memory only, and vouched for until the restart
3. the statement, verified in the menu. unsigned entries stay possible inside the own
   cube and look different
4. menus over links

#,,.,,.,.,,..,,..,.,,,,..,,..,,,.,.,.,,..,...,..,,...,...,.,.,,.,,..,,.,.,,,,,
#NS2BV44APYOHJRVD5DMZB2T5G7VP37Y4ARL7ISZ3LFOYEXSSUKUQTWRYO4Y7TI3NVV3F7XUFNIED6
#\\\|FIWTW6MBSBMHPNQ2N5Z33VJZWHF3ZITQO7LWOV4L2BQM6X7CJEZ \ / AMOS7 \ YOURUM ::
#\[7]Z4GZEXJ3HS2574U7BZMOEJQKU565TXHB4M22ZX5JU3BPT3KN5OCA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
