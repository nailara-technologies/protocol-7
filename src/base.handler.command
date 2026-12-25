## [:< ##

# name    = base.handler.command
# descr   = handling of protocol-7 syntax, calling command handlers
#
# comment = protocol-7 specific --> move to protocol.protocol-7 namespace and
#                                            replace with a generic version..,
#                                                           [ needs rewrite. ]
my $event = shift;
my $id    = $event->w->data;

##[ INIT \ VARIABLES ]########################################################

my $re = <regex.base>;    # <-- regex cache

my $session = $data{'session'}->{$id};
my $user    = <[base.session.user]>->($id);

my $input  = \$session->{'buffer'}->{'input'};
my $output = \$session->{'buffer'}->{'output'};

##[ LINK BINDING GATE ]#######################################################

## an auth-keypair session whose binding is still PENDING may send exactly ##
## one line : 'link-upgrade' [ data/md/design/AUTH-LINK-BINDING.md ].      ##
## checked on the raw line, before replies, multi-line, !TRM!, reroute or  ##
## aliases can reinterpret it. anything else : FALSE + disconnect          ##
if ( ( $session->{'link_binding'} // '' ) eq qw| pending | ) {

    return 1 if index( $input->$*, "\n" ) == -1;    ## incomplete line ##

    if ( $input->$* !~ m{\Alink-upgrade(?:[ \t]+[a-z0-9-]+)?[ \t]*\n}o ) {
        <[base.logs]>->(
            0, '[%d] link binding pending : command refused >:[', $id
        );
        $output->$* .= "FALSE link binding pending [ link-upgrade only ]\n";
        return 2;    ## <-- disconnecting ##
    }
}

## Use bytes::length() for accurate byte count on input buffer  Critical for
## SIZE mode protocol where buffer may contain UTF-8 characters
my $buffer_length = bytes::length( $input->$* );

my $cmd    = '';
my $cmd_id = 0;

<system.devmod_capture> //= FALSE;

## record traffic for searching protocol errors ##
##
if (<system.devmod_capture>) {

    <[base.log]>->( 0, 'devmod capture buffer enabled' )
        if not exists <buffer.devmod-capture>;
    <buffer.devmod-capture.max_size> //= 63 * 1024;    ## 63K buffer size ##

    <[base.buffer.add_line]>->( qw| devmod-capture |, $input->$* );
}

##[ DROP \ SIZE + CHRSIZE REPLIES ]###########################################

## Handle incomplete SIZE \ STRM \ STRM-SIZE replies [ tracked by byte count ]
if ( defined $session->{'ignore_bytes'} ) {    # ..dropped SIZE replies.,
    if ( my $ignore_bytes = $session->{'ignore_bytes'} ) {
        my $ignore_log_level = 1;
        $ignore_log_level = 2
            if exists <net.silent_ignore>->{$user}
            and <net.silent_ignore>->{$user}
            or exists $session->{'silent_ignore'}
            and $session->{'silent_ignore'};
        <[base.logs]>->(
            $ignore_log_level, '[%d] dropping %03d [ignore-]byte%s.,',
            $id, $ignore_bytes, <[base.cnt_s]>->($ignore_bytes)
        );
        if ( $buffer_length >= $ignore_bytes ) {
            my $byte_input = $input->$*;
            utf8::downgrade( $byte_input, 1 )
                if utf8::is_utf8($byte_input);
            bytes::substr( $byte_input, 0, $ignore_bytes, '' );
            $input->$* = $byte_input;
            $buffer_length = bytes::length( $input->$* );
            delete $session->{'ignore_bytes'};
        } else {
            $session->{'ignore_bytes'} -= bytes::length( $input->$* );
            $input->$* = '';        ##  truncating buffer to ''  ##
            $buffer_length = 0;
        }
    } else {
        delete $session->{'ignore_bytes'};
    }
}

## Handle incomplete CHRSIZE replies [ tracked by character count ]
if ( defined $session->{'ignore_chars'} ) {
    if ( my $ignore_chars = $session->{'ignore_chars'} ) {
        my $ignore_log_level = 1;
        $ignore_log_level = 2
            if exists <net.silent_ignore>->{$user}
            and <net.silent_ignore>->{$user}
            or exists $session->{'silent_ignore'}
            and $session->{'silent_ignore'};
        <[base.logs]>->(
            $ignore_log_level, '[%d] dropping %03d [ignore-]char%s.,',
            $id, $ignore_chars, <[base.cnt_s]>->($ignore_chars)
        );

        my $chars_available = CORE::length( $input->$* );

        if ( $chars_available >= $ignore_chars ) {
            ## Extract and remove the specified number of characters
            my $extracted       = substr $input->$*, 0, $ignore_chars;
            my $bytes_to_remove = bytes::length($extracted);
            substr $input->$*, 0, $bytes_to_remove, '';
            $buffer_length = bytes::length( $input->$* );
            delete $session->{'ignore_chars'};
        } else {
            ## Incomplete - update remaining character count and clear buffer
            $session->{'ignore_chars'} -= $chars_available;
            $input->$* = '';        ##  truncating buffer to ''  ##
            $buffer_length = 0;
        }
    } else {
        delete $session->{'ignore_chars'};
    }
}

## Handle an oversized line [ dropped up to its linefeed, across reads ] a ##
## line ending in '+' was a multi-line head : its packet follows it to the ##
## '.' line [ ignore_ml_packet below ]                                     ##
if ( $session->{'ignore_line'} ) {
    if ( $input->$* =~ s,^([^\n]*)\n,, ) {
        my $line_tail
            = ( $session->{'ignore_line_tail'} // '' ) . ${^CAPTURE}[0];
        delete $session->{'ignore_line'};
        delete $session->{'ignore_line_tail'};
        $session->{'ignore_ml_packet'} = TRUE
            if $line_tail =~ m,\+[ \t]*$,;
    } else {
        $session->{'ignore_line_tail'}
            = substr( ( $session->{'ignore_line_tail'} // '' ) . $input->$*,
            -16 );
        $input->$* = '';
    }
    $buffer_length = bytes::length( $input->$* );
}

## Handle a refused multi-line packet [ dropped up to its '.' line ]     ##
## ignore_ml_midline : the buffer was cut inside a line -- its rest goes ##
## first, a '.' only ends the packet at the start of a line              ##
## [ else a large payload's remainder would run as commands ]            ##
if ( $session->{'ignore_ml_packet'} ) {
    if ( $session->{'ignore_ml_midline'} ) {
        if ( $input->$* =~ s,^[^\n]*\n,, ) {
            delete $session->{'ignore_ml_midline'};
        } else {
            $input->$* = '';
        }
    }
    if ( not $session->{'ignore_ml_midline'} ) {
        if ( $input->$* =~ s,^(?:[^\n]*\n)*?\.\n,, ) {
            delete $session->{'ignore_ml_packet'};
        } else {    ## complete lines go, a partial last line : ##
            $input->$* =~ s,^.*\n,,s;    ## kept only while a '.' ##
            if ( length $input->$* and $input->$* ne qw| . | ) {
                $input->$* = '';         ## could still end there ##
                $session->{'ignore_ml_midline'} = TRUE;
            }
        }
    }
    $buffer_length = bytes::length( $input->$* );
}

##[ CALLER FIELD ]############################################################

## cube writes 'CALLER <cmd_id> <sid> <kind> <name>' in front of a routed   ##
## command [ cube.route.caller_line ] : the calling cube session, never     ##
## part of the args. taken only on this zenka's own link to cube            ##
## [ its parent route ], never inside cube : anywhere else the line stays a ##
## protocol error. bound to the command id that follows it                  ##
if (    index( $input->$*, qw| CALLER | ) == 0
    and ( <system.zenka.type> // '' ) ne qw| cube |
    and ref <protocol-7.network.parent_route> eq qw| ARRAY |
    and $user eq ( <protocol-7.network.parent_route>->[0] // '' )
    and $input->$* =~ s{\ACALLER[ \t]+(\d{1,15})[ \t]+(\d{1,17})[ \t]+
                        (zenka|user)[ \t]+(\S{1,96})[ \t]*\n}{}x
) {
    $session->{'caller_next'} = {
        'cmd_id' => 0 + ${^CAPTURE}[0],
        'sid'    => ${^CAPTURE}[1],
        'kind'   => ${^CAPTURE}[2],
        'name'   => ${^CAPTURE}[3],
    };
    $buffer_length = bytes::length( $input->$* );
}

##[ STOP WATCHER TO MODIFY INPUT BUFFER ##]###################################

##  stop the watcher to modify buffer without re-triggering  ##
$event->w->stop;

##[ STOP TIMER \ ONDEMAND TIMEOUT ]###########################################

# cancel ondemand timeout [ reinstalled in idle watcher ]
if ( defined <base.timer.ondemand_timeout> ) {
    <base.timer.ondemand_timeout>->cancel
        if <base.timer.ondemand_timeout>->is_active;
    delete <base.timer.ondemand_timeout>;
}

##[ SET-UP \ VARIABLES ]######################################################

my @args;
my $command_mode = 0;
my $call_args    = {};

##[ CHECK SYNTAX \ CMD-ID ]###################################################

# check cmd_id regex [ for numbers or valid length ]
if (    $input->$* =~ m|^\(([^\)]*)\)[^\n]+\n|
    and $input->$* !~ m|^\(($re->{cmd_id})\)| ) {
    my $cmd_id   = ${^CAPTURE}[0] // '';
    my $bad_line = $input->$*;
    $bad_line  =~ s|\n$||;
    $input->$* =~ s|^(\([^\)]*\)[^\n]+)\n||;
    <[base.logs]>->(
        "[%d] command id syntax not valid ['%s'] line=['%s']",
        $id, $cmd_id, $bad_line
    );
    $output->$* .= "FALSE invalid command id syntax or length\n";
    $event->w->start;    ##  restarting input buffer processing  ##
    return 0;            ## comand complete ##
}

##  calculate and store average command line length  ##

<[base.session.calc_cmd_stats]>->( $id, $input );   ## updates for protocol ##

##[ MULTI-LINE ]##############################################################

## checking for multi-line commands ###

if ( $input->$*
    =~ s,^(((\($re->{cmd_id}\)|)$re->{cmdp})\+[ \t]*\n(?:[^\n]*\n)*?\.\n),,o )
{
    ## non-greedy : ends at the first '.' line, a pipelined next packet ##
    ## stays in the buffer [ greedy took all up to the last '.' line ]  ##

    ( my $multiline_cmd, $cmd ) = ( ${^CAPTURE}[0], ${^CAPTURE}[1] );

    if ( $multiline_cmd !~ s,^(\($re->{cmd_id}\)|)$re->{cmdp}\+[ \t]*\n,,o ) {
        warn 'multiline cmd regex error';    ##  never happening  ##
        return 2;    ##  undefined state \ terminates connection  ##
    }

    # cube zenka 'select' command [ base path prefix handling ]
    $cmd = sprintf qw| %s.%s |, $session->{'base_path'}, $cmd
        if defined $session->{'base_path'};

    ## read argument header ##

    my $cmd_id = '';
    $cmd_id = ${^CAPTURE}[0] if length ${^CAPTURE}[0];
    $cmd_id = ''             if $cmd_id =~ m|^\(0+\)$|;

    my $is_header = TRUE;    ## true ##

    while ( length $multiline_cmd ) {
        my $line_feed_pos = index( $multiline_cmd, "\n", 0 );
        if ( $line_feed_pos == -1 ) {
            warn 'unterminated multiline packet';
            $line_feed_pos = length $multiline_cmd;
        }

        my $mcmd_line = substr( $multiline_cmd, 0, $line_feed_pos, '' );
        substr( $multiline_cmd, 0, 1, '' ) if length $multiline_cmd;  ## lf ##

        ##  '.' in single line terminates a packet  ##
        last if $mcmd_line eq qw| . |;

        ##  empty line ending header  ##
        if ( $is_header and $mcmd_line =~ m|^[ \t]*$| ) {
            $is_header = 0;
            next;
        }

        if ( not $is_header ) {    ## body data ##
            ## dot-stuffing removal : senders                              ##
            ## [ p7c \ p-7-r \ base.format.multiline_command ] add one '.' ##
            ## to body lines made of dots alone                            ##
            ## [ the lone '.' terminator is taken above ] -- lines like    ##
            ## '.foo' pass as typed                                        ##
            $mcmd_line =~ s|^\.(\.+)$|$1|;
            $call_args->{'data'} .= sprintf "%s\n", $mcmd_line;
            next;
        }

        ## still header processing ##

        ## < key > : < value > ##
        my $param_seperator = qw| [=:] |;    ##  '=' | ':'  ##

        if ( $mcmd_line !~ m|$param_seperator| ) {    ### protocol error ###
            ## <-- back to log level 1 << ! >> ##
            <[base.logt]>->( 2, qw| H7KA5EY |, $id );    ## syntax ##
            <[base.logt]>->( 2, qw| M2MLE6A |, $id, $mcmd_line );

            ## appended : '=' dropped replies still waiting in the output ##
            $output->$* .= <[base.sprint_t]>->( qw| OAZPKOI |, $cmd_id );

            $event->w->start;    ##  restarting input buffer processing  ##
            return 0;            ## comand complete ##
        }

        ## clean linefeed pre|postix ##
        $mcmd_line =~ s{^[ \t]+|[ \t]+$}{}g;

        ( my $key, my $val )
            = split( m|[ \t]*$param_seperator[ \t]*|, $mcmd_line, 2 );

        ##  save header parameters for ondemand zenka  ##
        $call_args->{'param'}->{$key} = $val;
        $buffer_length = bytes::length( $input->$* );
    }

    $command_mode = 2;
}

##[ RETURN \ INCOMPLETE MULTI-LINE ]##########################################

## incomplete multiple line command ##

elsif ( $buffer_length < <size.buffer.input>
    and $input->$* =~ m,^((\($re->{cmd_id}\)|)$re->{cmdp})\+[ \t]*\n,o ) {
    ## same head as the complete-packet match above : what waits here is  ##
    ## what will be taken there [ replies frame with SIZE \ STRM ] a full ##
    ## buffer can never complete : oversized branch below                 ##

    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

##[ OVERSIZED MULTI-LINE PACKET ]#############################################

## a valid '+' head whose packet fills the input buffer before its '.' line ##
## : it can never complete [ the reader pauses on a full buffer ].  the     ##
## sender gets a FALSE reply, the packet is dropped up to its '.' line      ##
## across reads [ ignore_ml_packet ] -- never parsed from the middle        ##

elsif ( $buffer_length >= <size.buffer.input>
    and $input->$* =~ m,^(\(($re->{cmd_id})\)|)($re->{cmdp})\+[ \t]*\n,o ) {

    my $err_id
        = defined ${^CAPTURE}[1] ? sprintf( '(%s)', ${^CAPTURE}[1] ) : '';
    $err_id = '' if $err_id =~ m|^\(0+\)$|;
    my $too_large_cmd = ${^CAPTURE}[2] // '';

    $input->$* =~ s,^[^\n]*\n,,;    ## the head line ##
    $session->{'ignore_ml_packet'} = TRUE;
    $input->$* =~ s,^.*\n,,s;       ## complete lines, then the partial ##
    if ( length $input->$* and $input->$* ne qw| . | ) {
        $input->$* = '';
        $session->{'ignore_ml_midline'} = TRUE;
    }

    <[base.logt]>->( 0, qw| 4U6VS3B |, $id, $too_large_cmd, $buffer_length );

    $output->$*
        .= <[base.sprint_t]>->( qw| NDAQSOR |, $err_id, <size.buffer.input> );

    $event->w->start;               ##  restarting input buffer processing  ##
    return 0;                       ## comand complete ##
}

##[ OVERSIZED LINE ]##########################################################

## a full input buffer without any linefeed : one line larger than the   ##
## buffer [ single-line command, reply or multi-line head ] that never   ##
## completes. dropped up to its linefeed across reads [ ignore_line ], a ##
## command with an id gets a FALSE reply                                 ##

elsif ( $buffer_length >= <size.buffer.input>
    and index( $input->$*, "\n" ) == -1 ) {

    my ( $err_id, $too_large_cmd ) = ( '', '' );
    if ( $input->$* =~ m,^(\(($re->{cmd_id})\)|)($re->{cmdp}),o ) {
        $err_id = sprintf( '(%s)', ${^CAPTURE}[1] )
            if defined ${^CAPTURE}[1];
        $err_id        = '' if $err_id =~ m|^\(0+\)$|;
        $too_large_cmd = ${^CAPTURE}[2] // '';
    }

    $session->{'ignore_line'}      = TRUE;
    $session->{'ignore_line_tail'} = substr( $input->$*, -16 );
    $input->$*                     = '';

    <[base.logt]>->(
        0, qw| 4U6VS3B |, $id, $too_large_cmd || '<line>',
        $buffer_length
    );

    ## replies [ upper case words ] are never answered ##
    $output->$*
        .= <[base.sprint_t]>->( qw| NDAQSOR |, $err_id, <size.buffer.input> )
        if length $too_large_cmd and $too_large_cmd ne uc $too_large_cmd;

    $event->w->start;    ##  restarting input buffer processing  ##
    return 0;            ## comand complete ##
}

##[ REFUSED MULTI-LINE HEAD ]#################################################

## a '+' head the strict matches above refuse                              ##
## [ blank after '(id)', a reply word ] : the framing is lost and its body ##
## must never run as single-line commands -- stripped up to its '.' line   ##
## when buffered, else dropped until that line arrives                     ##
## [ ignore_ml_packet, see above ]                                         ##

elsif ( $input->$* =~ m,^(\(($re->{cmd_id})\)|) *$re->{cmdrp}\+[ \t]*\n,o ) {

    my $err_id
        = defined ${^CAPTURE}[1] ? sprintf( '(%s)', ${^CAPTURE}[1] ) : '';
    $err_id = '' if $err_id =~ m|^\(0+\)$|;

    if ( $input->$* !~ s,^[^\n]*\n(?:[^\n]*\n)*?\.\n,, ) {
        $input->$* =~ s,^.*\n,,s;    ## a partial last line waits ##
        $session->{'ignore_ml_packet'} = TRUE;
    }

    <[base.logt]>->( 2, qw| KA4I2BY |, $id );    ## head not valid ##

    $output->$* .= <[base.sprint_t]>->( qw| A6ZTSCY |, $err_id );

    $event->w->start;    ##  restarting input buffer processing  ##
    return 0;            ## comand complete ##
}

##[ RETURN \ INCOMPLETE 'SIZE' REPLY ]########################################

## incomplete SIZE reply ## [LLL] switch to stream type transfer ..,

elsif ( $input->$* =~ m,^((\($re->{cmd_id}\)|) *SIZE +(0*\d+)\n),o
    and $buffer_length - bytes::length( ${^CAPTURE}[0] )
    < 0 + ${^CAPTURE}[2] ) {

    $session->{'read-mode'} = qw| bytewise |;    ##  switch for efficiency  ##
    ## bytes-to-read is what's still MISSING, not the full declared size -- ##
    ## the header's already-buffered payload bytes must be subtracted or    ##
    ## read_bytewise over-reads by that amount and desyncs the next frame   ##
    $session->{'bytes-to-read'}
        = 0 + ${^CAPTURE}[2]
        - ( $buffer_length - bytes::length( ${^CAPTURE}[0] ) );
    ##
    ##  also : linewise had a bug with incomplete replies blocking cube  ##

    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

##[ RETURN \ INCOMPLETE 'STRM-SIZE' CHUNK DATA ]##############################

## incomplete STRM-SIZE chunk data ##

elsif ( $input->$* =~ m,^((\($re->{cmd_id}\)|) *STRM-SIZE +(\d+)\n),o
    and $buffer_length - bytes::length( ${^CAPTURE}[0] )
    < 0 + ${^CAPTURE}[2] ) {

    ## chunk header present but data incomplete - switch to bytewise        ##
    ## bytes-to-read is what's still MISSING, not the full declared size -- ##
    ## the header's already-buffered payload bytes must be subtracted or    ##
    ## read_bytewise over-reads by that amount and desyncs the next frame   ##
    $session->{'read-mode'} = qw| bytewise |;
    $session->{'bytes-to-read'}
        = 0 + ${^CAPTURE}[2]
        - ( $buffer_length - bytes::length( ${^CAPTURE}[0] ) );

    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

##[ RETURN \ INCOMPLETE 'STRM' CHUNK DATA ]###################################

## incomplete STRM chunk data ##

elsif ( $input->$* =~ m,^((\($re->{cmd_id}\)|) *STRM +(\d+)\n),o
    and $buffer_length - bytes::length( ${^CAPTURE}[0] )
    < 0 + ${^CAPTURE}[2] ) {

    ## chunk header present but data incomplete - switch to bytewise        ##
    ## bytes-to-read is what's still MISSING, not the full declared size -- ##
    ## the header's already-buffered payload bytes must be subtracted or    ##
    ## read_bytewise over-reads by that amount and desyncs the next frame   ##
    $session->{'read-mode'} = qw| bytewise |;
    $session->{'bytes-to-read'}
        = 0 + ${^CAPTURE}[2]
        - ( $buffer_length - bytes::length( ${^CAPTURE}[0] ) );

    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

##[ RETURN \ INCOMPLETE 'CHRSIZE' REPLY ]#####################################

## incomplete CHRSIZE reply ##

elsif ( $input->$* =~ m,^((\($re->{cmd_id}\)|) *CHRSIZE +(0*\d+)\n),o ) {

    my $header_bytes = bytes::length( ${^CAPTURE}[0] );
    my $char_count   = 0 + ${^CAPTURE}[2];

    ## count UTF-8 characters available after header ##
    my $data_after_header = substr( $input->$*, $header_bytes );
    utf8::upgrade($data_after_header);
    my $chars_available = length($data_after_header);

    if ( $chars_available < $char_count ) {
        ## incomplete - wait for more data in linewise mode ##
        $event->w->start;
        return 1;    ## command not complete ###
    }
}

##[ PARSE \ !TRM! BACKCHANNEL ]###############################################

elsif ( $input->$*
    =~ s,^((\($re->{cmd_id}\)|) *!TRM!(?:[ \t]+([^\n]*))?)[ \t]*\n,,o ) {

    $event->w->start;

    my $cmd_id_str = ${^CAPTURE}[1] // '';
    my $reason_str = ${^CAPTURE}[2] // '';

    $cmd_id
        = $cmd_id_str =~ m|^\(($re->{cmd_id})\)$|o ? 0 + ${^CAPTURE}[0] : 0;
    $cmd                 = q|!TRM!|;
    $command_mode        = 1;
    $call_args->{'args'} = $reason_str;
}

##[ CLEAN-UP CMD LINE ]#######################################################

elsif ( $input->$* =~ s|^[ \t\n]+||sg ) {
    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

##[ SESSION BLOCKED BY STRM-SIZE STREAM ]#####################################

## stream data arrives via routing regex [ line 439 : STRM-SIZE included ] ##
## no early return here : STRM-SIZE chunks must reach route handler        ##

##[ SINGLE LINE CMD ]#########################################################

### single command line ###

elsif ( $input->$*
    =~ s,^((\($re->{cmd_id}\)|) *$re->{cmdrp}\/?)( +(.+?)|)[ \t]*\n,,o ) {

    $event->w->start;    ##  restarting input buffer processing  ##

    ( $cmd, $call_args->{'args'} ) = ( ${^CAPTURE}[0], ${^CAPTURE}[3] );

    # cube zenka 'select' command [ base path prefix handling ]
    $cmd = qw| unselect | if $cmd eq qw| .. |;    ## 'unselect'-alias '..'
    $cmd = join( qw| . |, $session->{'base_path'}, $cmd )
        if defined $session->{'base_path'}
        and $cmd !~ m,^(\($re->{cmd_id}\)|) *(unselect|basepath)$,
        and $cmd !~ s,^(\($re->{cmd_id}\) *| *)\.\.($re->{cmdrp}|),$1$2,;

    ## ^ commands prefixed with '..' mean 'parent' to 'select'ed base_path
    ## 'unselect' and '..' are synonymous, they reset the base_path to ''

    $buffer_length = bytes::length( $input->$* );
    $command_mode  = 1;
}

##[ REPLY TO PROTOCOL ERRORS ]################################################

## protocol error ##

elsif ( $input->$* =~ s,^((\($re->{cmd_id}\)|) *[^\n]+)\n,,o ) {
    my ( $cmd_id_str, $cmd_string ) = ( ${^CAPTURE}[1], ${^CAPTURE}[0] );

    <[base.logt]>->( qw| AXLDCOY |, $id, $cmd_string );  # protocol mismatch #

    $output->$* .= <[base.sprint_t]>->( qw| YYOPDKA |, $cmd_id_str );

    $event->w->start;    ##  restarting input buffer processing  ##
    return 0;            ## comand complete ##
}

##[ RETURN \ EMPTY COMMAND LINE ]#############################################

# empty command line

elsif ( $buffer_length == 0 ) {
    $event->w->start;    ##  restarting input buffer processing  ##
    return 0;            ## command complete ##
}

##[ RETURN \ COMMAND NOT COMPLETE ]###########################################

# incomplete command line

else {
    $event->w->start;    ##  restarting input buffer processing  ##
    return 1;            ## command not complete ###
}

# not going to modify buffer again

$event->w->start;        ##  restarting input buffer processing  ##

##[ PROCESS COMMAND \ EXTRACT ID ]############################################

# extract command id

if ( $cmd =~ s|^\(($re->{cmd_id})\) *||o ) { $cmd_id = ${^CAPTURE}[0] }

$call_args->{'command_id'} = $cmd_id;
$call_args->{'session_id'} = $id;

## the caller field cube sent for exactly this command id ##
if ( defined $session->{'caller_next'} ) {
    my $caller = delete $session->{'caller_next'};
    $call_args->{'cube_caller'} = $caller
        if ref $caller eq qw| HASH |
        and $caller->{'cmd_id'} == $cmd_id;
}

##[ ONDEMAND \ LAST ACTIVITY ]################################################

## record last real activity for the ondemand idle timeout ; 'heart' probes ##
## are excluded so the idle timer can still expire while v7 heartbeat       ##
## monitoring stays enabled [ re-arm uses the remaining time since this     ##
## timestamp .., base.event.callback.io-idle-restart ]                      ##
<base.ondemand.last_activity> = <[base.ntime]>
    if defined <system.ondemand_timeout>
    and $cmd ne qw| heart |;

##[ REROUTE ]#################################################################

# 'reroute' replacement regex

if ( defined <cube.reroute> ) {
    if (    defined <cube.reroute.pattern.match>
        and defined <cube.reroute.pattern.replace>
        and uc($cmd) ne $cmd ) {
        my $rre_pattern_match   = <cube.reroute.pattern.match>;
        my $rre_pattern_replace = <cube.reroute.pattern.replace>;
        my $rre_pattern_usr
            = defined <cube.reroute.pattern.usr>
            ? <cube.reroute.pattern.usr>
            : '';

        my $rre_m = qr|$rre_pattern_match|;
        my $rre_u = qr|$rre_pattern_usr|;
        $cmd =~ s|$rre_m|$rre_pattern_replace| if $user =~ $rre_pattern_usr;
    }
    $cmd = <cube.reroute.command>->{$cmd}
        if defined <cube.reroute.command>
        and exists <cube.reroute.command>->{$cmd};
}

##[ COMMAND ALIASES ]#########################################################

# alias check and replacement

my $alias_to;

##[ ALIASES \ GLOBAL ]########################################################

# global alias
$alias_to = $data{'alias'}{$cmd}
    if exists $data{'alias'} and exists $data{'alias'}{$cmd};

##[ ALIASES \ USERNAME ]######################################################

# per user alias
$alias_to = $data{'user'}{$user}{'alias'}{$cmd}
    if exists $data{'user'}{$user}{'alias'}
    and exists $data{'user'}{$user}{'alias'}{$cmd};
my $cmd_orig  = $cmd;
my $args_orig = $call_args->{'args'};

##[ PROCESS \ ALIASES ]#######################################################

if ( defined $alias_to and length $alias_to ) {
    $call_args->{'cmd'}{'unalias'} = $cmd;
    $cmd = $alias_to;

    ## SOURCE_KIND : the caller's authentication kind, read only from this  ##
    ## session's own auth state                                             ##
    ## [ zenka method -> kind:zenka, any other method -> kind:user ]. a     ##
    ## caller-sent leading kind: word is dropped so the receiver never sees ##
    ## one the cube did not put there                                       ##
    my $source_kind
        = ( $session->{'auth'}{'method'} // '' ) eq qw| zenka |
        ? qw| kind:zenka |
        : qw| kind:user |;
    $call_args->{'args'} =~ s{\A(?:kind:\S*(?:\s+|\z))+}{}
        if $alias_to =~ m|SOURCE_ZENKA|
        and defined $call_args->{'args'};

    my $args_map = {
        qw|  SOURCE_SID  | => $id,
        qw| SOURCE_KIND  | => $source_kind,
        qw| SOURCE_ZENKA | =>
            $user,    ## hostname prefix is log-only, never on wire ##
    };
    map { $cmd =~ s|$ARG|$args_map->{$ARG}|g } keys $args_map->%*;

    if ( $cmd =~ s|^([^ ]+) +([^\n]+)$|$1| ) {
        if ( defined $call_args->{'args'} ) {
            $call_args->{'args'} = join ' ', ${^CAPTURE}[1],
                $call_args->{'args'};
        } else {
            $call_args->{'args'} = ${^CAPTURE}[1];
        }
    }
}

##[ LINK BINDING GATE \ RESOLVED COMMAND ]####################################

## reroute \ aliases must not turn a binding-pending 'link-upgrade' into ##
## anything else                                                         ##
if ( ( $session->{'link_binding'} // '' ) eq qw| pending |
    and $cmd ne qw| link-upgrade | ) {
    <[base.logs]>->(
        0, '[%d] link binding pending : resolved command refused >:[', $id
    );
    $output->$* .= "FALSE link binding pending [ link-upgrade only ]\n";
    return 2;    ## <-- disconnecting ##
}

##[ PREPARE REPLY \ HAS REPLY ID ]############################################

my $cmd_id_str = '';
if ( $cmd_id > 0 ) { $cmd_id_str = sprintf '(%d)', $cmd_id }

##[ COMMAND REPLIES ]#########################################################

my ( $_m1, $_m2 );

# used for access checking [ relevant with <sid>.<cmd> ]
##
my $cmd_usr_str = $cmd;

$cmd_usr_str = sprintf qw| %s%s |, $data{'session'}{$_m1}{'user'}, $_m2
    if $cmd =~ m|^($re->{sid_str})(\..+)$|
    and $_m1 = ${^CAPTURE}[0]
    and $_m2 = ${^CAPTURE}[1]
    and exists $data{'session'}{$_m1}
    and $data{'session'}{$_m1}{'user'} =~ $re->{'usr'};

##[ COMMAND REPLY \ !TRM! BACKCHANNEL ]#######################################

if ( $cmd eq q|!TRM!| ) {

    my $reason = $call_args->{'args'} // '';

    ##  no cmd_id : implicit lookup unless disabled  ##
    if ( $cmd_id == 0 ) {
        my $implicit = $session->{'stream_term_implicit'} // TRUE;
        my $streams  = $session->{'streams'}              // {};
        my @active = grep { $ARG > 0 and ref $streams->{$ARG} eq qw| HASH | }
            keys %{$streams};
        if ( $implicit and @active ) {
            ## sort by opened_at : highest timestamp = most recently opened ##
            ## -- STRM/STRM-SIZE streams opened via process_reply's own     ##
            ## open-handling [ as opposed to base.stream.open ] stamp       ##
            ## 'started_at' instead of 'opened_at', so a comparison reading ##
            ## only 'opened_at' hits undef <=> undef for any session whose  ##
            ## active streams are all that kind -- fall back to             ##
            ## 'started_at' before defaulting to 0                          ##
            my $newest = (
                sort {
                    ( $streams->{$b}{'opened_at'}
                            // $streams->{$b}{'started_at'} // 0 )
                        <=> ( $streams->{$a}{'opened_at'}
                            // $streams->{$a}{'started_at'} // 0 )
                } @active
            )[0];
            $cmd_id = $newest;
            <[base.logs]>->(
                1,
                '[%d] !TRM! no cmd_id : implicitly '
                    . 'targeting cmd_id=%d [ most recent ]',
                $id,
                $cmd_id
            );
        } else {
            <[base.logs]>->( 1, '[%d] !TRM! ignored : no cmd_id', $id );
            $event->w->start;
            return 0;
        }
    }

    ##  routed case : active route exists → translate and cancel at source  ##
    if (   defined $session->{'route'}->{$cmd_id}
        && defined $data{'route'}->{ $session->{'route'}->{$cmd_id} } ) {

        my $route      = $data{'route'}->{ $session->{'route'}->{$cmd_id} };
        my $src_sid    = $route->{'source'}->{'sid'};
        my $src_cmd_id = $route->{'source'}->{'cmd_id'};

        if (   defined $src_sid
            && exists $data{'session'}{$src_sid}
            && $src_cmd_id > 0 ) {

            $data{'session'}{$src_sid}{'stream_cancelled'}{$src_cmd_id}
                = TRUE;

            <[base.logs]>->(
                1,
                '[%d] !TRM! cmd_id:%d -> src_sid:%d src_cmd_id:%d%s',
                $id,
                $cmd_id,
                $src_sid,
                $src_cmd_id,
                length( $reason // '' ) ? sprintf( ' [ %s ]', $reason ) : ''
            );
        }

        ##  forward !TRM! to the producing side [ target of the route ]  ##
        my $tgt_sid    = $route->{'target'}->{'sid'};
        my $tgt_cmd_id = $route->{'target'}->{'cmd_id'} // 0;
        if (    $tgt_cmd_id > 0
            and defined $tgt_sid
            and exists $data{'session'}{$tgt_sid} ) {
            $data{'session'}{$tgt_sid}{'buffer'}{'output'}
                .= sprintf "(%d)!TRM!\n", $tgt_cmd_id;
            <[base.logs]>->(
                2,   '[%d] !TRM! forwarded to target sid=%d cmd_id=%d',
                $id, $tgt_sid, $tgt_cmd_id
            );
        }

        ## the cancel ends this stream route : free the source and target   ##
        ## session route entries and the global route entry exactly once,   ##
        ## like the reply paths in base.handler.command.process_reply do    ##
        ## [ todo 7N3 ] ; the producer was notified above, late frames land ##
        ## on the unknown-route path and are dropped                        ##
        my $trm_route_id = $session->{'route'}->{$cmd_id};
        delete $data{'session'}{$src_sid}{'route'}{$src_cmd_id}
            if defined $src_sid
            and defined $src_cmd_id
            and ref $data{'session'}{$src_sid}{'route'} eq qw| HASH |;
        delete $data{'session'}{$tgt_sid}{'route'}{$tgt_cmd_id}
            if defined $tgt_sid
            and $tgt_cmd_id > 0
            and ref $data{'session'}{$tgt_sid}{'route'} eq qw| HASH |;
        delete $data{'route'}->{$trm_route_id} if defined $trm_route_id;
        delete $session->{'route'}->{$cmd_id};
        for my $route_sid ( $src_sid, $tgt_sid ) {   ## drop emptied hashes ##
            delete $data{'session'}{$route_sid}{'route'}
                if defined $route_sid
                and ref $data{'session'}{$route_sid}{'route'} eq qw| HASH |
                and not keys $data{'session'}{$route_sid}{'route'}->%*;
        }
        delete $session->{'route'}
            if ref $session->{'route'} eq qw| HASH |
            and not keys $session->{'route'}->%*;

        ## release target side stream state [ mirrors cancel_route ] : a ##
        ## producer that honors !TRM! is push-gated and emits no close   ##
        ## frame, so the cube-side stream entry would otherwise never be ##
        ## removed                                                       ##
        if (    defined $tgt_sid
            and $tgt_cmd_id > 0
            and exists $data{'session'}{$tgt_sid}
            and ref $data{'session'}{$tgt_sid}{'streams'} eq qw| HASH |
            and ref $data{'session'}{$tgt_sid}{'streams'}{$tgt_cmd_id} eq
            qw| HASH | ) {
            my $tgt_stream
                = $data{'session'}{$tgt_sid}{'streams'}{$tgt_cmd_id};
            for my $timer_key (qw| idle_timeout absolute_timeout |) {
                $tgt_stream->{'timer'}{$timer_key}->cancel
                    if defined $tgt_stream->{'timer'}{$timer_key}
                    and not $tgt_stream->{'timer'}{$timer_key}->is_cancelled;
            }
            delete $data{'session'}{$tgt_sid}{'blocked_by_stream'}
                if ( $data{'session'}{$tgt_sid}{'blocked_by_stream'} // -1 )
                == $tgt_cmd_id;
            delete $data{'session'}{$tgt_sid}{'streams'}{$tgt_cmd_id};
        }

        ## bound the sticky cancel table on the source session [ todo 7N3 ] ##
        ## : evict entries with neither route nor stream state left once    ##
        ## the table passes its limit ; a late push for such a cmd_id lands ##
        ## on the unknown-route path and re-arms the flag                   ##
        if (    defined $src_sid
            and exists $data{'session'}{$src_sid}
            and ref $data{'session'}{$src_sid}{'stream_cancelled'} eq
            qw| HASH |
            and keys $data{'session'}{$src_sid}{'stream_cancelled'}->%*
            > ( <limit.stream_cancelled> // 1024 ) ) {
            my $sc_r = $data{'session'}{$src_sid}{'route'}   // {};
            my $sc_s = $data{'session'}{$src_sid}{'streams'} // {};
            for my $sc_cid (
                keys $data{'session'}{$src_sid}{'stream_cancelled'}->%* ) {
                next
                    if exists $sc_r->{$sc_cid}
                    or exists $sc_s->{$sc_cid};
                delete $data{'session'}{$src_sid}{'stream_cancelled'}
                    {$sc_cid};
            }
        }

        ##  local producer : active stream registered for this cmd_id  ##
    } elsif ( ref $session->{'streams'} eq qw| HASH |
        && ref $session->{'streams'}->{$cmd_id} eq qw| HASH |
        && $session->{'streams'}->{$cmd_id}->{'producer'} ) {

        $session->{'stream_cancelled'}->{$cmd_id} = TRUE;

        <[base.logs]>->(
            1,   '[%d] !TRM! cmd_id=%d local [ %s ]',
            $id, $cmd_id, $reason
        );

        ## bound the sticky cancel table [ todo 7N3 ] : the flag gates push ##
        ## and close for this cmd_id, so it is kept while stream state      ##
        ## exists ; entries with neither route nor stream state left are    ##
        ## evicted once the table passes its limit -- the session-close     ##
        ## path removes the rest with the session                           ##
        if (keys $session->{'stream_cancelled'}->%*
            > ( <limit.stream_cancelled> // 1024 ) ) {
            my $sc_r = $session->{'route'}   // {};
            my $sc_s = $session->{'streams'} // {};
            for my $sc_cid ( keys $session->{'stream_cancelled'}->%* ) {
                next
                    if exists $sc_r->{$sc_cid}
                    or exists $sc_s->{$sc_cid};
                delete $session->{'stream_cancelled'}->{$sc_cid};
            }
        }

    } else {

        ##  no active stream for this cmd_id : log and drop  ##
        <[base.logs]>->(
            1,   '[%d] !TRM! ignored : no active stream [ cmd_id %d ]',
            $id, $cmd_id
        );
    }

    $event->w->start;
    return 0;    ##  command complete  ##
}

##[ COMMAND REPLY \ MATCH TYPE ]##############################################

my $refusal_type;    ##  tracking types of access denial for logging  ##

if (   $cmd =~ m,^(TRUE|FALSE|WAIT|SIZE|CHRSIZE|STRM|STRM-SIZE|GET|TERM)$,
    or $cmd eq uc $cmd ) {

    return <[base.handler.command.process_reply]>->(
        {   'event'         => $event,
            'session'       => $session,
            'id'            => $id,
            'user'          => $user,
            'cmd'           => $cmd,
            'cmd_id'        => $cmd_id,
            'cmd_id_str'    => $cmd_id_str,
            'call_args'     => $call_args,
            'input'         => $input,
            'output'        => $output,
            'buffer_length' => $buffer_length,
        }
    );

} elsif ( <[base.has_access]>->( $user, $cmd_usr_str ) ) {

    ### local command ###

    if ( $cmd =~ $re->{'cmd'}
        or defined <base.cmd>->{$cmd} ) {

        if ( defined <base.cmd>->{$cmd} ) {
            if ( defined $code{ <base.cmd>->{$cmd} } ) {

##[ LOCAL COMMAND \ PREPARING DEFERRED ]######################################

                ## prepare reply id [ used in 'deferred' mode ] ##

                <base.cmd_reply> //= {};
                my $reply_id
                    = <[base.gen_id]>->( <base.cmd_reply>, undef, undef, 0 );

                ## reply id table exhausted or invalid parameters : log ##
                ## once at level 0 and answer FALSE instead of using an ##
                ## undefined reply id [ todo 7N3 ]                      ##
                if ( not defined $reply_id ) {
                    <[base.logs]>->(
                        0,   '[%d] gen_id returned no reply id [ cmd : %s ]',
                        $id, $cmd
                    );
                    $output->$* .= sprintf
                        "%sFALSE command reply id generation failed\n",
                        $cmd_id_str;
                    $event->w->start;
                    return 0;    ## comand complete ##
                }

                <base.cmd_reply>->{$reply_id} = {
                    'cmd'        => $cmd,
                    'cmd_id'     => $cmd_id,
                    'output_fh'  => $output,
                    'session_id' => $id
                };
                $call_args->{'reply_id'} = $reply_id;

##[ LOCAL COMMAND \ CALLING HANDLER ]#########################################

                ## calling command handler ##
                my $reply;
                {
                    my $caller = <[base.caller]>->(-1)
                        and $reply
                        = eval { $code{ <base.cmd>->{$cmd} }->($call_args) };

                    $EVAL_ERROR
                        = sprintf "command '%s' did not return hash ref [%s]",
                        $cmd, $reply // qw| undef |
                        if not length $EVAL_ERROR
                        and ( not defined $reply
                        or ref($reply) ne qw| HASH | );

                    $EVAL_ERROR = "expected 'mode' and 'data' reply keys"
                        if not length $EVAL_ERROR
                        and ( not defined $reply->{'mode'}
                        or $reply->{'mode'} ne qw| deferred |
                        and not exists $reply->{'data'} );

                    if ($EVAL_ERROR) {

                        ( my $err_str, my $extracted_callerstr )
                            = <[base.format_error]>->( $EVAL_ERROR, -1 );

                        $caller = $extracted_callerstr
                            if defined $extracted_callerstr
                            and ( not defined $caller
                            or $extracted_callerstr ne $caller );

                        $caller = defined $caller ? " $caller" : '';
                        my $log_error = TRUE;
                        ##  alternative handler for filename:line ?  ##
                        my $warn_handlers = <base.warn-match-handler> // {};
                        if ( defined $warn_handlers->{$caller} ) {
                            my $cb_name = $warn_handlers->{$caller};
                            $log_error
                                = $code{$cb_name}
                                ->( $err_str, $caller, $call_args )
                                if defined $code{$cb_name};
                        }
                        ##
                        if ($log_error) {
                            <[base.logs]>->(
                                0,   '[%d] <<< %s >>>%s',
                                $id, $err_str, $caller
                            );
                            my $params = $call_args->{'args'} // '';

                            ## a base32 prompt is tens of kilobytes : the ##
                            ## whole of it filled the console             ##
                            ## [ 2026-10-23 ]                             ##
                            $params
                                = <[base.parser.center_ellipse_string]>->(
                                $params, 96
                                ) if length $params > 96;
                            my $msg = sprintf '[%d]  \\\\\\ <%s>', $id, $cmd;
                            $msg .= sprintf " [ '%s' ]", $params
                                if length $params;
                            <[base.log]>->( 0, $msg );
                        }

                        $reply->{'mode'} = qw| false |;
                        $reply->{'data'} = 'error during command invocation '
                            . '[ details are logged ]';
                    }
                }

##[ LOCAL CMD \ DEFERRED ]####################################################

                if ( $reply->{'mode'} eq qw| deferred | ) {
                    <[base.logs]>->(    ### deferred reply., ###
                        2, 'setting up reply for id %d', $reply_id
                    );

                    # [LLL] set up reply timeout .,

                    ##  restarting input buffer processing  ##
                    $event->w->start;
                    return 0;    ## comand complete ##
                }
                delete <base.cmd_reply>->{$reply_id};

##[ LOCAL CMD \ REPLY ERROR CHECK ]###########################################

                ##  REPLACING RENAMED REPLY TYPE  ##
                $reply->{'mode'} = qw| size |
                    if ref $reply eq qw| HASH |
                    and $reply->{'mode'} eq qw| data |;
                ###

                ## reply error check ##

                if ( ref $reply ne qw| HASH | ) {    # <-- catches undef
                    $reply           = {};
                    $reply->{'mode'} = qw| false |;
                    $reply->{'data'} = 'error during command invocation '
                        . '[ details are logged ]';
                    <[base.logs]>->(
                        0,   "[%d] cmd ['%s'] <-- [ hashref expected ]",
                        $id, $cmd
                    );
                } elsif (
                    (   $reply->{'mode'} ne qw| size | ## <-- new type name ##
                        and $reply->{'mode'} ne qw| data |  ## <-- old type ##
                    )
                    and (  not defined $reply->{'data'}
                        or not length $reply->{'data'} )
                ) {
                    ( undef, my $file, my $line ) = ( caller(0) );
                    my $source_str
                        = $file eq qw| base.handler.input |
                        ? "'$cmd'"
                        : "$file:$line";
                    <[base.logs]>->(
                        0,   "[%d] empty %s-reply attempted [%s]",
                        $id, uc( $$reply{'mode'} ), $source_str
                    );
                    $$reply{'mode'} = qw| false |;
                    $$reply{'data'} = 'error during command invocation '
                        . '[ details are logged ]';
                }

##[ LOCAL CMD \ CHECKING ANSWER MODE ]########################################

                ## check answer mode ##
                if ( $reply->{'mode'} =~ m,^(TRUE|FALSE|WAIT)$,io ) {

                    <[base.stream.emit]>->(
                        {   'sid'        => $id,
                            'cmd_id'     => $cmd_id,
                            'mode'       => uc( $reply->{'mode'} ),
                            'data'       => \$reply->{'data'},
                            'cmd_id_str' => $cmd_id_str,
                        }
                    );

                } elsif ( uc( $reply->{'mode'} ) eq qw| STRM | ) {

                    ## STRM mode : explicit streaming, chunked delivery ##

                    my $data_to_send = $reply->{'data'};
                    my $chunk_data   = $data_to_send;
                    utf8::encode($chunk_data) if utf8::is_utf8($chunk_data);
                    my $total_bytes = bytes::length($chunk_data);
                    my $chunk_size  = <protocol.strm.packet_size> // 8192;
                    my $chunk_count = 0;

                    <[base.logs]>->(
                        2,
                        '[%d] STRM open : total=%d bytes [ chunk_size=%d ]',
                        $id, $total_bytes, $chunk_size
                    );

                    my $h = <[base.stream.open]>->(
                        {   'sid'        => $id,
                            'cmd_id'     => $cmd_id,
                            'type'       => qw| STRM |,
                            'total'      => $total_bytes,
                            'cmd_id_str' => $cmd_id_str,
                        }
                    );

                    if ( defined $h ) {

                        my $offset = 0;
                        while ( $offset < $total_bytes ) {
                            my $chunk_len = $chunk_size;
                            $chunk_len = $total_bytes - $offset
                                if $offset + $chunk_len > $total_bytes;

                            my $chunk = substr $chunk_data, $offset,
                                $chunk_len;
                            my $n = <[base.stream.push]>->( $h, \$chunk );
                            last if not $n;    ## cancelled / gone ##
                            $offset += $chunk_len;
                            $chunk_count++;
                        }

                        <[base.stream.close]>->($h);

                        <[base.logs]>->(
                            2,
                            "[%d] STRM streaming complete: "
                                . "%d bytes in %d chunks",
                            $id,
                            $total_bytes,
                            $chunk_count
                        );
                    }

                } elsif ( uc( $reply->{'mode'} ) eq qw| SIZE | ) {

                    ## SIZE mode : reports BYTE count ##

                    my $data_to_send = $reply->{'data'};
                    my $session_mode = $session->{'size_mode'} // qw| SIZE |;
                    my $count        = bytes::length($data_to_send);

                    ## ensure byte-oriented chunking for UTF-8 content ##
                    my $chunk_data = $data_to_send;
                    utf8::encode($chunk_data);

                    ## use STRM-SIZE fragmentation for large replies sent  ##
                    ## through cube relay [ not for cube's own responses ] ##

                    my $buf_limit = <size.buffer.input>;
                    if ( $count > $buf_limit
                        and <system.zenka.type> ne qw| cube | ) {

                        my $chunk_size = <protocol.strm_size.packet_size>
                            // 8192;

                        my $h = <[base.stream.open]>->(
                            {   'sid'        => $id,
                                'cmd_id'     => $cmd_id,
                                'type'       => qw| STRM-SIZE |,
                                'total'      => $count,
                                'cmd_id_str' => $cmd_id_str,
                            }
                        );

                        if ( defined $h ) {

                            my $offset = 0;
                            while ( $offset < $count ) {
                                my $chunk_len = $chunk_size;
                                $chunk_len = $count - $offset
                                    if $offset + $chunk_len > $count;

                                my $chunk = substr $chunk_data, $offset,
                                    $chunk_len;
                                my $n = <[base.stream.push]>->( $h, \$chunk );
                                last if not $n;
                                $offset += $chunk_len;
                            }

                            <[base.stream.close]>->($h);

                            <[base.logs]>->(
                                2, '[%d] STRM-SIZE sent : %d bytes in chunks',
                                $id, $count
                            );
                        }

                    } elsif ( $session_mode eq qw| CHRSIZE | ) {

                        <[base.stream.emit]>->(
                            {   'sid'        => $id,
                                'cmd_id'     => $cmd_id,
                                'mode'       => qw| CHRSIZE |,
                                'data'       => \$data_to_send,
                                'cmd_id_str' => $cmd_id_str,
                            }
                        );

                    } else {

                        <[base.stream.emit]>->(
                            {   'sid'        => $id,
                                'cmd_id'     => $cmd_id,
                                'mode'       => qw| SIZE |,
                                'data'       => \$data_to_send,
                                'cmd_id_str' => $cmd_id_str,
                            }
                        );
                    }

                } elsif ( uc( $reply->{'mode'} ) eq qw| CHRSIZE | ) {

                    ## CHRSIZE mode : reports CHARACTER count [ UTF-8 ] ##

                    my $data_to_send = $reply->{'data'};
                    my $session_mode = $session->{'size_mode'} // qw| SIZE |;

                    <[base.stream.emit]>->(
                        {   'sid'    => $id,
                            'cmd_id' => $cmd_id,
                            'mode'   => $session_mode eq qw| SIZE |
                            ? qw| SIZE |
                            : qw| CHRSIZE |,
                            'data'       => \$data_to_send,
                            'cmd_id_str' => $cmd_id_str,
                        }
                    );

                } elsif ( uc( $reply->{'mode'} ) eq qw| TERM | ) {
                    <[base.session.shutdown]>->( $id, $reply->{'data'} );
                }
                return 0;    ## comand complete ##

##[ LOCAL COMMAND \ HANDLER NOT DEFINED ######################################

            } else {
                <[base.logs]>->(
                    "[%d] command '%s' configured but not defined",
                    $id, $cmd
                );
            }

##[ LOCAL COMMAND \ UNKNOWN COMMAND ]#########################################

        } else {    ## command does not exist ##
            ## [ HOOK POINT: unknown-command ]
            ## hook can intercept unknown commands user tried to execute
            if (
                <[base.handler.hooks.has_hooks]>->( $id, 'unknown-command' ) )
            {
                my $hook_result = <[base.handler.hooks]>->(
                    qw| unknown-command |,
                    {   'sid'       => $id,
                        'cmd'       => $cmd,
                        'call_args' => $call_args,
                        'context'   => 'local'
                    }
                );
                ## if hook returns TRUE, it handled the message,
                goto UNKNOWN_CMD_HANDLED    ## skip normal processing
                    if defined $hook_result and $hook_result == TRUE;
            }

            ## only send error response if hook didn't handle it
            my @command_hints;
            my %hint_seen;
            my $zenka_name = <system.zenka.name>;

            for my $hint ( split m| +\\ +|,
                <base.command-hints>->{$cmd} // '' ) {
                $hint =~ s|%zenka%|$zenka_name|g;
                my ($hint_cmd)     = split m| |, $hint, 2;
                my $local_hint_cmd = $hint_cmd;
                $local_hint_cmd =~ s|^\Q$zenka_name\E\.||;
                next
                    if $hint_cmd eq $local_hint_cmd
                    and not defined <base.cmd>->{$hint_cmd};
                next
                    if $hint_cmd ne $local_hint_cmd
                    and not defined <base.cmd>->{$local_hint_cmd};
                next if not <[base.has_access]>->( $user, $hint_cmd );
                next if $hint_seen{$hint}++;
                push @command_hints, $hint;
            }

            my @near_commands;
            for my $known_cmd ( keys <base.cmd>->%* ) {
                next if not <[base.has_access]>->( $user, $known_cmd );
                next if abs( length($known_cmd) - length($cmd) ) > 2;

                my @previous = 0 .. length $known_cmd;
                for my $cmd_pos ( 1 .. length $cmd ) {
                    my @current = ($cmd_pos);
                    for my $known_pos ( 1 .. length $known_cmd ) {
                        my $cost
                            = substr( $cmd, $cmd_pos - 1, 1 ) eq
                            substr( $known_cmd, $known_pos - 1, 1 ) ? 0 : 1;
                        my $distance = $previous[$known_pos] + 1;
                        $distance = $current[ $known_pos - 1 ] + 1
                            if $current[ $known_pos - 1 ] + 1 < $distance;
                        $distance = $previous[ $known_pos - 1 ] + $cost
                            if $previous[ $known_pos - 1 ] + $cost
                            < $distance;
                        push @current, $distance;
                    }
                    @previous = @current;
                }
                push @near_commands, [ $previous[-1], $known_cmd ]
                    if $previous[-1] > 0 and $previous[-1] <= 2;
            }
            for my $near_command (
                sort { $a->[0] <=> $b->[0] or $a->[1] cmp $b->[1] }
                @near_commands ) {
                my $hint = $near_command->[1];
                next if $hint_seen{$hint}++;
                push @command_hints, $hint;
                last if @command_hints >= 5;
            }

            if (@command_hints) {
                $output->$* .= sprintf "%sFALSE command does not "
                    . "exist [ %s ] : try %s\n",
                    $cmd_id_str, $cmd, join( qq| \\ |, @command_hints );
            } else {
                $output->$*
                    .= <[base.sprint_t]>->( qw| VPB3EKI |, $cmd_id_str );
            }
            <[base.logt]>->( qw| 4W6K5SY |, $id, $cmd );
        }

    UNKNOWN_CMD_HANDLED:

        return 0;    ## comand complete ##
    } else {    ##  not a local command  ##

        my $route_ret = <[base.handler.command.route_to_target]>->(
            {   'event'        => $event,
                'session'      => $session,
                'id'           => $id,
                'user'         => $user,
                'cmd'          => $cmd,
                'cmd_id'       => $cmd_id,
                'cmd_id_str'   => $cmd_id_str,
                'cmd_usr_str'  => $cmd_usr_str,
                'call_args'    => $call_args,
                'args_orig'    => $args_orig,
                'command_mode' => $command_mode,
                'output'       => $output,
            }
        );
        return $route_ret if defined $route_ret;
    }

##[ PROCESS \ COMMAND UNKNOWN ]###############################################

    ## [ HOOK POINT: unknown-command-global ]
    ## Hook can intercept commands that don't exist or user lacks access
    if ( <[base.handler.hooks.has_hooks]>->( $id, 'unknown-command-global' ) )
    {
        my $hook_result = <[base.handler.hooks]>->(
            qw| unknown-command-global |,
            {   'sid'       => $id,
                'cmd'       => $cmd,
                'call_args' => $call_args,
                'user'      => $user
            }
        );
        ## If hook returns TRUE, it handled the message,  skip normal
        ## processing
        goto UNKNOWN_CMD_GLOBAL_HANDLED
            if defined $hook_result and $hook_result == TRUE;
    }

    ## Only send error response if hook didn't handle it
    $output->$* .= <[base.sprint_t]>->( qw| VPB3EKI |, $cmd_id_str );
    <[base.logt]>->( qw| V4DWTWA |, $id, $user, $cmd );

UNKNOWN_CMD_GLOBAL_HANDLED:

} else {    ## insufficient access permissions ##

    ##  contextual reply for '.cmd.' in routed command names  ##
    if ( index( $cmd, qw| .cmd. | ) >= 0
        and not defined <base.cmd>->{$cmd} ) {

        if ( exists <diag.cmd_anomalies>->{$cmd} ) {
            my $reason = <diag.cmd_anomalies>->{$cmd};
            $output->$* .= <[base.sprint_t]>->(
                qw| LISBBDY |, $cmd_id_str, $cmd, $reason
            );
        } else {
            ## '.cmd.' is the module file form : the command is the part    ##
            ## after it, called on a zenka [ <zenka>.<command> ]. the word  ##
            ## before it is the module namespace [ devmod, base ] : a zenka ##
            ## only when one has that name, else the command is this        ##
            ## zenka's own                                                  ##
            my ( $route, $namespace, $command )
                = $cmd =~ m{^(?:(.+)\.)?([^.]+)\.cmd\.(.+)$};
            $command =~ s|\.cmd\.|.|g;
            my $zenka
                = defined $route ? $route
                : ( $namespace =~ m|^[0-9A-Za-z][\w\-]*$|
                    and -d <system.conf_path> . qq|/zenki/$namespace| )
                ? $namespace
                : <system.zenka.name>;
            $output->$* .= <[base.sprint_t]>->(
                qw| JHTBRRQ |, $cmd_id_str, qq|$zenka.$command|
            );
        }

    } else {

        $output->$*
            .= <[base.sprint_t]>->( qw| AUJWOPY |, $cmd_id_str, $cmd );
    }

    <[base.logt]>->( 0, qw| VSY5TBA |, $id, $user, $cmd ); ##  no perm. .., ##
    <[base.logs]>->(
        2,   '[%d] :. refusal type : %s .:',
        $id, $refusal_type // qw| has_access |
    );
    undef $refusal_type;

    return 0;    ## comand complete ##
}

##[ RETURN : PROCESSING COMPLETE ]############################################

return 0;        ## comand complete ##

#,,..,.,,,...,,,,,..,,..,,.,,,.,.,..,,,..,...,..,,...,...,...,,,,,,,.,,,,,,,.,
#KCN3KW6J6RXD6N35PP7Z56U7QST2XXC33ZUZEZPBVQCF4S6AHPFIQ6PBYFT3UI3TDFEILOB5AJDNE
#\\\|2STGZZH34V22D6XH4LWBYAJID3PPECPZMQGXVZYNQPCAYOLY3HZ \ / AMOS7 \ YOURUM ::
#\[7]XJFVSU2KVODA4G4MGX2TTA3WL5X4AWIL3ZLJJ5NV6WLDFIAZYWDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
