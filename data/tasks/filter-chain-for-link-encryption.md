# filter chain : the compiled call chain, used for the link encryption

the modules `filter.*` are from the prototype of 2012, built, tested and idle
since then for want of a use case. basic on purpose, refining it is welcome
[ user, 2027-01-01 ]. the link encryption needs just that : a fixed order per
connection, put together once, one call for each packet

  . first check whether the chain can take over from the two wrong wrappers,
    `base.handler.read.encryption-wrapper` and `.write.encryption-wrapper`
  . options are put into the compiled code as text now. pass them as values,
    nothing from outside may become code
  . both directions from one list, the way back is the reverse order with the
    inverse of each step, never kept by hand
  . a step that fails ends the packet and the connection, it never hands the
    data on as it was
  . measure the gain against plain calls in a loop before keeping the compiler

second use case [ user ] : audio effects, LADSPA or similar plugins in a row.
the chain then works on blocks of sound in real time, a step has a state of its
own and may add delay. a good first customer, a mistake there is only heard

#,,,,,,,.,.,,,,,.,..,,.,,,.,.,.,,,.,,,.,.,,.,,..,,...,...,,.,,.,,,..,,,..,...,
#NZATFVQPBAKPDZDKU4FYFWFWQ54HJDF47CJNT6IGJHKNREBLCPXAPZ5CU5KDRRUEVO23BDUGD2NBI
#\\\|54PFUWKIHYBQ23HHM6BUUMOXFT3KKM7Y7B5R7JDNZ6HIE3V5Q5N \ / AMOS7 \ YOURUM ::
#\[7]WMEZRJMXG32O3GE2QWAAOQV3WZV3XAVB5EZ7Z472VPHGCXIN56BI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
